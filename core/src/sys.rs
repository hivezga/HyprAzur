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
    write_atomic(path, text.as_bytes())?;
    Ok(true)
}

/// A regular expression written into the code (so it can't fail at run time).
pub fn re(pattern: &str) -> regex::Regex {
    regex::Regex::new(pattern).expect("built-in pattern")
}

/// A path as text, for messages and for programs that take paths as arguments.
pub fn text(path: &Path) -> String {
    path.to_string_lossy().into_owned()
}

/// A name no other run (or earlier call in this one) uses: pid, time and a counter.
fn unique(prefix: &str) -> String {
    use std::sync::atomic::{AtomicU32, Ordering};
    static COUNT: AtomicU32 = AtomicU32::new(0);
    let nanos = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.subsec_nanos()).unwrap_or(0);
    format!("{prefix}-{}-{nanos}-{}", std::process::id(), COUNT.fetch_add(1, Ordering::Relaxed))
}

/// A new private (0700) folder in the temporary folder. The caller removes it.
pub fn temp_dir(prefix: &str) -> Res<PathBuf> {
    use std::os::unix::fs::DirBuilderExt;
    let dir = std::env::temp_dir().join(unique(prefix));
    fs::DirBuilder::new().mode(0o700).create(&dir).map_err(|e| format!("{}: {e}", dir.display()))?;
    Ok(dir)
}

/// Replace a file in one step: write a temporary file beside it, flush it to disk, then
/// rename it over the old one. An interruption (power, a full disk) leaves the old file,
/// never half of the new one. An existing file's permissions are kept.
pub fn write_atomic(path: &Path, content: &[u8]) -> Res<()> {
    use std::io::Write;
    let fail = |e: std::io::Error| format!("{}: {e}", path.display());
    let parent = path.parent().filter(|p| !p.as_os_str().is_empty()).unwrap_or(Path::new("."));
    fs::create_dir_all(parent).map_err(fail)?;
    let name = path.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
    let tmp = parent.join(format!(".{}.tmp", unique(&name)));
    let written = (|| {
        let mut file = fs::File::create(&tmp)?;
        file.write_all(content)?;
        if let Ok(meta) = fs::metadata(path) {
            file.set_permissions(meta.permissions())?;
        }
        file.sync_all()?;
        fs::rename(&tmp, path)
    })();
    if let Err(e) = written {
        let _ = fs::remove_file(&tmp);
        return Err(fail(e));
    }
    // The rename itself reaches the disk with the folder (best effort: not every filesystem allows it).
    if let Ok(dir) = fs::File::open(parent) {
        let _ = dir.sync_all();
    }
    Ok(())
}

/// Local time now, broken down.
pub fn local_time() -> libc::tm {
    // SAFETY: time() with a null pointer only returns the time; localtime_r fills the `tm` we own.
    unsafe {
        let now = libc::time(std::ptr::null_mut());
        let mut tm: libc::tm = std::mem::zeroed();
        libc::localtime_r(&now, &mut tm);
        tm
    }
}

/// Hand a user's picture to ImageMagick safely. ImageMagick reads meaning into a file name
/// ("label:x", "msl:x", "a%d.png", "x[2]", a leading "-"), so `draw` gets a link with a plain
/// name ("picture.png") in a private folder instead of the path itself.
pub fn with_plain_name<T>(src: &Path, draw: impl FnOnce(&Path) -> Res<T>) -> Res<T> {
    let real = fs::canonicalize(src).map_err(|e| format!("{}: {e}", src.display()))?;
    let tmp = temp_dir("hyprazur-picture")?;
    let kind: String = real.extension().and_then(|e| e.to_str()).unwrap_or("").chars().filter(char::is_ascii_alphanumeric).collect();
    let link = tmp.join(if kind.is_empty() { "picture".to_string() } else { format!("picture.{kind}") });
    let drawn = std::os::unix::fs::symlink(&real, &link).map_err(|e| format!("{}: {e}", link.display())).and_then(|()| draw(&link));
    let _ = fs::remove_dir_all(&tmp);
    drawn
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::fs::PermissionsExt;

    #[test]
    fn files_are_replaced_whole_and_keep_their_permissions() {
        let dir = temp_dir("hyprazur-core-test").unwrap();
        let file = dir.join("limine.conf");
        write_atomic(&file, b"old\n").unwrap();
        fs::set_permissions(&file, fs::Permissions::from_mode(0o600)).unwrap();
        write_atomic(&file, b"new\n").unwrap();
        assert_eq!(fs::read_to_string(&file).unwrap(), "new\n");
        assert_eq!(fs::metadata(&file).unwrap().permissions().mode() & 0o777, 0o600);
        // Nothing is left beside it.
        assert_eq!(fs::read_dir(&dir).unwrap().count(), 1);
        assert!(!write_if_changed(&file, "new\n").unwrap());
        assert!(write_if_changed(&dir.join("sub/new.txt"), "x").unwrap());
        fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn pictures_reach_imagemagick_under_a_plain_name() {
        let dir = temp_dir("hyprazur-core-test").unwrap();
        let odd = dir.join("label:x[2]%d.JPG");
        fs::write(&odd, "picture").unwrap();
        let seen = with_plain_name(&odd, |p| Ok((text(p), fs::read_to_string(p).unwrap()))).unwrap();
        assert!(seen.0.ends_with("/picture.JPG"), "{}", seen.0);
        assert_eq!(seen.1, "picture");
        // The link and its folder are gone afterwards.
        assert!(!Path::new(&seen.0).exists());
        assert!(with_plain_name(&dir.join("missing.png"), |_| Ok(())).is_err());
        fs::remove_dir_all(&dir).unwrap();
    }
}
