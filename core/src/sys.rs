//! Small helpers for files and programs, shared by the modules.

use crate::Res;
use std::fs;
use std::io::Read;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::{mpsc, Arc, Mutex};
use std::time::{Duration, Instant};

/// The full path of a program on $PATH.
pub fn which(program: &str) -> Option<PathBuf> {
    use std::os::unix::fs::PermissionsExt;
    let runnable = |p: &Path| p.metadata().is_ok_and(|m| m.is_file() && m.permissions().mode() & 0o111 != 0);
    // A path ("/usr/bin/brave") is checked as it is, not looked up.
    if program.contains('/') {
        return Some(PathBuf::from(program)).filter(|p| runnable(p));
    }
    std::env::split_paths(&std::env::var_os("PATH")?)
        .map(|dir| dir.join(program))
        .find(|p| runnable(p))
}

/// How long a finished program's output is still read for. A program that left something
/// running in the background (which keeps its output open) doesn't hold us up past this.
const DRAIN: Duration = Duration::from_millis(500);

/// Reads a pipe on its own thread; `take` gives what arrived, waiting at most `DRAIN` for the end.
struct Reader {
    bytes: Arc<Mutex<Vec<u8>>>,
    ended: mpsc::Receiver<()>,
}

impl Reader {
    fn start(mut pipe: impl Read + Send + 'static) -> Reader {
        let bytes = Arc::new(Mutex::new(Vec::new()));
        let (done, ended) = mpsc::channel();
        let sink = Arc::clone(&bytes);
        std::thread::spawn(move || {
            let mut chunk = [0u8; 8192];
            while let Ok(n @ 1..) = pipe.read(&mut chunk) {
                sink.lock().unwrap_or_else(|e| e.into_inner()).extend_from_slice(&chunk[..n]);
            }
            let _ = done.send(());
        });
        Reader { bytes, ended }
    }

    fn take(self) -> String {
        let _ = self.ended.recv_timeout(DRAIN);
        let bytes = std::mem::take(&mut *self.bytes.lock().unwrap_or_else(|e| e.into_inner()));
        String::from_utf8_lossy(&bytes).into_owned()
    }
}

/// Why a program gave no result.
enum Failed {
    Start(std::io::Error),
    Slow,
}

/// Start a program, wait at most `seconds` for it, and keep what it printed.
fn finish(command: &mut Command, errors: bool, seconds: u64) -> Result<Done, Failed> {
    let mut child = command
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(if errors { Stdio::piped() } else { Stdio::null() })
        .spawn()
        .map_err(Failed::Start)?;
    let out = child.stdout.take().map(Reader::start);
    let err = child.stderr.take().map(Reader::start);
    let deadline = Instant::now() + Duration::from_secs(seconds);
    let status = loop {
        match child.try_wait() {
            Ok(Some(status)) => break status,
            Ok(None) if Instant::now() < deadline => std::thread::sleep(Duration::from_millis(15)),
            _ => {
                let _ = child.kill();
                let _ = child.wait();
                return Err(Failed::Slow);
            }
        }
    };
    let text = |reader: Option<Reader>| reader.map(Reader::take).unwrap_or_default();
    Ok(Done { ok: status.success(), code: status.code(), out: text(out), err: text(err) })
}

/// Run a program and return what it printed. Stopped (an error) after `seconds`.
pub fn run(program: &str, args: &[String], seconds: u64) -> Res<String> {
    match finish(Command::new(program).args(args), false, seconds) {
        Ok(done) => Ok(done.out),
        Err(Failed::Start(e)) => Err(format!("{program}: {e}")),
        Err(Failed::Slow) => Err(format!("{program} took longer than {seconds} seconds")),
    }
}

/// Like `run`, but only what a program printed when it also succeeded.
pub fn run_ok(program: &str, args: &[String], seconds: u64) -> Option<String> {
    finish(Command::new(program).args(args), false, seconds).ok().filter(|done| done.ok).map(|done| done.out)
}

/// How a program ended: whether it succeeded, and what it printed.
pub struct Done {
    pub ok: bool,
    /// Its exit code (None when a signal ended it).
    pub code: Option<i32>,
    pub out: String,
    pub err: String,
}

/// Run a program with extra environment variables and keep both of its outputs.
/// None when it can't be started or takes longer than `seconds`.
pub fn exec(program: &str, args: &[&str], env: &[(&str, &str)], seconds: u64) -> Option<Done> {
    finish(Command::new(program).args(args).envs(env.iter().copied()), true, seconds).ok()
}

/// The first `limit` bytes of a file as text ("" when it can't be read).
pub fn read_start(path: &Path, limit: u64) -> String {
    let mut bytes = Vec::new();
    if let Ok(file) = fs::File::open(path) {
        let _ = file.take(limit).read_to_end(&mut bytes);
    }
    String::from_utf8_lossy(&bytes).into_owned()
}

/// Write a file through a temporary one beside it, only if its content differs.
/// Returns whether it was written.
pub fn write_if_changed(path: &Path, text: &str) -> Res<bool> {
    if fs::read_to_string(path).is_ok_and(|current| current == text) {
        return Ok(false);
    }
    let fail = |e: std::io::Error| format!("{}: {e}", path.display());
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent).map_err(fail)?;
    }
    let mut tmp = path.as_os_str().to_owned();
    tmp.push(".tmp");
    fs::write(&tmp, text).map_err(fail)?;
    fs::rename(&tmp, path).map_err(fail)?;
    Ok(true)
}
