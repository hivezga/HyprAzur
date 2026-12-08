//! Small helpers for bin/hyprazur that need more than a line of shell.

use crate::{sys, Res};
use regex::Regex;
use serde_json::Value;
use std::collections::HashMap;
use std::fs;
use std::io::Read;
use std::process::ExitCode;
use std::sync::LazyLock;

const USAGE: &str = "\
Usage: tools keys                 `hyprctl binds -j` on stdin -> \"KEYS<TAB>description\" lines
       tools lockout              `faillock --user $USER` on stdin -> a message while locked out
       tools mute-window <pid>    `pactl -f json list sink-inputs` on stdin -> mutes or unmutes
                                  that window's sound; prints muted, unmuted or none
       tools boot-entry <word>    `efibootmgr` on stdin -> \"<number> <next|->\" for the firmware boot
                                  entry with that word in its name (next: it boots on the next restart)";

use crate::sys::re;

static WORKSPACE: LazyLock<Regex> = LazyLock::new(|| re(r"^(.*workspace) ([0-9]+)$"));
static FAILLOCK_CONF: LazyLock<Regex> = LazyLock::new(|| re(r"^\s*(deny|unlock_time|fail_interval)\s*=\s*([0-9]+)"));
static BOOT_ENTRY: LazyLock<Regex> = LazyLock::new(|| re(r"^Boot([0-9A-Fa-f]{4})\* ([^\t]*)"));
static BOOT_NEXT: LazyLock<Regex> = LazyLock::new(|| re(r"^BootNext: ([0-9A-Fa-f]{4})"));
static FAILED_LOGIN: LazyLock<Regex> =
    LazyLock::new(|| re(r"^([0-9]{4})-([0-9]{2})-([0-9]{2}) ([0-9]{2}):([0-9]{2}):([0-9]{2})\s.*\sV\s*$"));

fn stdin() -> Res<String> {
    let mut text = String::new();
    std::io::stdin().read_to_string(&mut text).map_err(|e| format!("can't read the input: {e}"))?;
    Ok(text)
}

fn stdin_json() -> Res<Vec<Value>> {
    match serde_json::from_str(&stdin()?) {
        Ok(Value::Array(items)) => Ok(items),
        Ok(_) => Err("expected a JSON list".into()),
        Err(e) => Err(format!("not JSON: {e}")),
    }
}

// ------------------------------------------------------------------ keys --

/// Every binding that has a description, as "KEYS<TAB>description".
/// Hyprland reports keycode binds (code:N) with an empty key, so those keys are inferred
/// from their descriptions, and per-workspace binds are collapsed.
fn keys(binds: &[Value]) -> Vec<String> {
    const MODS: [(u64, &str); 4] = [(64, "SUPER"), (4, "CTRL"), (8, "ALT"), (1, "SHIFT")];
    let name = |key: &str| -> String {
        match key {
            "mouse:272" => "LMB",
            "mouse:273" => "RMB",
            "mouse_down" | "mouse_up" => "Scroll",
            "grave" => "`",
            "comma" => ",",
            "BACKSPACE" => "Backspace",
            "RETURN" => "Return",
            "SPACE" => "Space",
            "ESCAPE" => "Esc",
            "TAB" => "Tab",
            "PRINT" => "Print",
            other => other,
        }
        .to_string()
    };
    let mut rows: Vec<(String, String)> = Vec::new();
    // (modifiers, "Switch to workspace") -> the highest workspace number, in first-seen order.
    let mut workspaces: Vec<((Vec<&'static str>, String), u64)> = Vec::new();
    for b in binds {
        let desc = b["description"].as_str().unwrap_or("");
        if desc.is_empty() {
            continue;
        }
        let mask = b["modmask"].as_u64().unwrap_or(0);
        let combo: Vec<&'static str> = MODS.iter().filter(|(bit, _)| mask & bit != 0).map(|(_, n)| *n).collect();
        let mut key = b["key"].as_str().unwrap_or("").to_string();
        if key.is_empty() {
            if let Some(m) = WORKSPACE.captures(desc.trim_end_matches('\n')) {
                let group = (combo, m[1].to_string());
                let number = m[2].parse().unwrap_or(0);
                match workspaces.iter_mut().find(|(g, _)| *g == group) {
                    Some((_, highest)) => *highest = number.max(*highest),
                    None => workspaces.push((group, number)),
                }
                continue;
            }
            key = if desc.starts_with("Shrink") { "-" } else if desc.starts_with("Grow") { "=" } else { "?" }.into();
        }
        let key = name(&key);
        let mut parts: Vec<&str> = combo;
        parts.push(&key);
        let row = (parts.join(" + "), desc.to_string());
        if !rows.contains(&row) {
            rows.push(row);
        }
    }
    for ((mut combo, prefix), highest) in workspaces {
        combo.push("1…0");
        rows.push((combo.join(" + "), format!("{prefix} 1–{highest}")));
    }
    rows.into_iter().map(|(combo, desc)| format!("{combo}\t{desc}")).collect()
}

// --------------------------------------------------------------- lockout --

/// What pam_faillock is set to (/etc/security/faillock.conf).
#[derive(Debug, PartialEq)]
struct Faillock {
    /// Failed logins that lock the account (0: never).
    deny: u64,
    /// Seconds the account stays locked (0: until an admin unlocks it).
    unlock_time: u64,
    /// Failures count together when they happen within this many seconds.
    fail_interval: u64,
}

fn faillock_conf(text: &str) -> Faillock {
    let mut conf = Faillock { deny: 3, unlock_time: 600, fail_interval: 900 };
    for line in text.lines() {
        let Some(m) = FAILLOCK_CONF.captures(line) else { continue };
        let Ok(value) = m[2].parse() else { continue };
        match &m[1] {
            "deny" => conf.deny = value,
            "unlock_time" => conf.unlock_time = value,
            _ => conf.fail_interval = value,
        }
    }
    conf
}

/// Seconds since 1970 for a date and time on this computer's clock (its time zone).
fn local_time(m: &regex::Captures) -> Option<f64> {
    let n = |i: usize| m[i].parse::<i32>().ok();
    let (month, day, hour, minute, second) = (n(2)?, n(3)?, n(4)?, n(5)?, n(6)?);
    if !(1..=12).contains(&month) || !(1..=31).contains(&day) || hour > 23 || minute > 59 || second > 61 {
        return None;
    }
    // SAFETY: an all-zero `tm` is a valid value, and mktime only reads and normalizes it.
    let seconds = unsafe {
        let mut tm: libc::tm = std::mem::zeroed();
        tm.tm_year = n(1)? - 1900;
        tm.tm_mon = month - 1;
        tm.tm_mday = day;
        tm.tm_hour = hour;
        tm.tm_min = minute;
        tm.tm_sec = second;
        tm.tm_isdst = -1; // let the system decide whether summer time applies
        libc::mktime(&mut tm)
    };
    (seconds != -1).then_some(seconds as f64)
}

/// A message while pam_faillock has the account locked, else nothing. Shown on the lock
/// screens so a lockout never looks like a wrong password.
fn lockout(conf: &Faillock, faillock_output: &str, now: f64) -> Option<String> {
    let fails: Vec<f64> = faillock_output
        .lines()
        .filter_map(|line| local_time(&FAILED_LOGIN.captures(line)?))
        .filter(|t| now - t <= conf.fail_interval as f64)
        .collect();
    if conf.deny == 0 || (fails.len() as u64) < conf.deny || conf.unlock_time == 0 {
        return None;
    }
    let last = fails.iter().copied().fold(f64::MIN, f64::max);
    let left = last + conf.unlock_time as f64 - now;
    if left <= 0.0 {
        return None;
    }
    let total = left as u64 + 1;
    let (mins, secs) = (total / 60, total % 60);
    let wait = if mins > 0 { format!("{mins} min {secs:02} s") } else { format!("{secs} s") };
    Some(format!("Too many failed attempts: locked for {wait}. Your password will work after that."))
}

/// The active firmware boot entry with `word` as a word of its name ("CachyOS EAC" for
/// "eac"), and whether the firmware boots it on the next restart (BootNext).
fn boot_entry(efibootmgr_output: &str, word: &str) -> Option<(String, bool)> {
    let number = efibootmgr_output.lines().find_map(|line| {
        let entry = BOOT_ENTRY.captures(line)?;
        let named = entry[2].split(|c: char| !c.is_alphanumeric()).any(|w| w.eq_ignore_ascii_case(word));
        named.then(|| entry[1].to_uppercase())
    })?;
    let next = efibootmgr_output.lines().find_map(|line| BOOT_NEXT.captures(line)).is_some_and(|m| m[1].eq_ignore_ascii_case(&number));
    Some((number, next))
}

fn now() -> f64 {
    // (Tests point this at a moment of their own.)
    if let Some(fixed) = std::env::var("HYPRAZUR_NOW").ok().and_then(|t| t.parse().ok()) {
        return fixed;
    }
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0.0, |d| d.as_secs_f64())
}

// ----------------------------------------------------------- mute-window --

/// Every process's parent, from /proc.
fn parents() -> HashMap<u64, u64> {
    let mut map = HashMap::new();
    for entry in fs::read_dir("/proc").into_iter().flatten().flatten() {
        let Some(pid) = entry.file_name().to_str().and_then(|n| n.parse::<u64>().ok()) else { continue };
        let Ok(stat) = fs::read(entry.path().join("stat")) else { continue };
        let stat = String::from_utf8_lossy(&stat);
        // "pid (name) state ppid ...": the name may contain spaces and brackets.
        let parent = stat.rsplit_once(')').and_then(|(_, rest)| rest.split_whitespace().nth(1)?.parse().ok());
        if let Some(parent) = parent {
            map.insert(pid, parent);
        }
    }
    map
}

/// The sound streams that belong to `root` or one of its children (browsers play audio
/// from a child process), as (stream index, is it muted).
fn window_streams(streams: &[Value], root: u64, parents: &HashMap<u64, u64>) -> Vec<(u64, bool)> {
    let mine = |mut pid: u64| {
        // A process tree is never this deep; the limit only guards against a loop.
        for _ in 0..4096 {
            if pid == 0 || pid == 1 {
                return false;
            }
            if pid == root {
                return true;
            }
            pid = parents.get(&pid).copied().unwrap_or(0);
        }
        false
    };
    let pid = |s: &Value| match &s["properties"]["application.process.id"] {
        Value::String(text) => text.trim().parse().unwrap_or(0),
        other => other.as_u64().unwrap_or(0),
    };
    streams
        .iter()
        .filter(|s| mine(pid(s)))
        .filter_map(|s| Some((s["index"].as_u64()?, s["mute"].as_bool().unwrap_or(false))))
        .collect()
}

fn mute_window(root: u64) -> Res<&'static str> {
    let streams = window_streams(&stdin_json()?, root, &parents());
    if streams.is_empty() {
        return Ok("none");
    }
    let mute = streams.iter().any(|(_, muted)| !muted);
    for (index, _) in &streams {
        let _ = sys::exec("pactl", &["set-sink-input-mute", &index.to_string(), if mute { "1" } else { "0" }], &[], 5);
    }
    Ok(if mute { "muted" } else { "unmuted" })
}

// ------------------------------------------------------------------ main --

fn command(args: &[String]) -> Res<Option<Vec<String>>> {
    Ok(Some(match (args.first().map(String::as_str), args.len()) {
        (Some("keys"), _) => keys(&stdin_json()?),
        (Some("lockout"), _) => {
            let file = std::env::var("HYPRAZUR_FAILLOCK_CONF").ok().filter(|f| !f.is_empty());
            let conf = faillock_conf(&fs::read_to_string(file.as_deref().unwrap_or("/etc/security/faillock.conf")).unwrap_or_default());
            lockout(&conf, &stdin()?, now()).into_iter().collect()
        }
        (Some("mute-window"), 2) => {
            let root = args[1].parse().map_err(|_| format!("not a process id: {}", args[1]))?;
            vec![mute_window(root)?.to_string()]
        }
        (Some("boot-entry"), 2) => boot_entry(&stdin()?, &args[1])
            .map(|(number, next)| format!("{number} {}", if next { "next" } else { "-" }))
            .into_iter()
            .collect(),
        _ => return Ok(None),
    }))
}

pub fn main(args: &[String]) -> ExitCode {
    match command(args) {
        Ok(Some(lines)) => {
            for line in lines {
                println!("{line}");
            }
            ExitCode::SUCCESS
        }
        Ok(None) => {
            eprintln!("{USAGE}");
            ExitCode::from(2)
        }
        Err(message) => {
            eprintln!("hyprazur: {message}");
            ExitCode::FAILURE
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn keys_are_named_and_workspaces_collapsed() {
        let binds = json!([
            {"modmask": 64, "key": "RETURN", "description": "Terminal"},
            {"modmask": 64, "key": "RETURN", "description": "Terminal"},
            {"modmask": 65, "key": "Q", "description": "Close window"},
            {"modmask": 64, "key": "", "description": "Switch to workspace 1"},
            {"modmask": 64, "key": "", "description": "Switch to workspace 10"},
            {"modmask": 65, "key": "", "description": "Move window to workspace 3"},
            {"modmask": 76, "key": "", "description": "Shrink window"},
            {"modmask": 0, "key": "PRINT", "description": "Screenshot"},
            {"modmask": 64, "key": "X", "description": ""},
        ]);
        assert_eq!(
            keys(binds.as_array().unwrap()),
            [
                "SUPER + Return\tTerminal",
                "SUPER + SHIFT + Q\tClose window",
                "SUPER + CTRL + ALT + -\tShrink window",
                "Print\tScreenshot",
                "SUPER + 1…0\tSwitch to workspace 1–10",
                "SUPER + SHIFT + 1…0\tMove window to workspace 1–3",
            ]
        );
    }

    #[test]
    fn faillock_settings_are_read() {
        let conf = faillock_conf("# deny = 9\ndeny = 5\n  unlock_time=120\nfail_interval = 60 # a minute\nother = 1\n");
        assert_eq!(conf, Faillock { deny: 5, unlock_time: 120, fail_interval: 60 });
        assert_eq!(faillock_conf(""), Faillock { deny: 3, unlock_time: 600, fail_interval: 900 });
    }

    #[test]
    fn the_boot_entry_is_found_by_a_word_of_its_name() {
        let text = "BootCurrent: 0001\nTimeout: 1 seconds\nBootOrder: 0001,0011,0000\n\
                    Boot0000* CachyOS EAC\tHD(1,GPT,ab)/\\EFI\\eac\\systemd-bootx64.efi\n\
                    Boot0001* Limine\tHD(1,GPT,ab)/\\EFI\\limine\\limine_x64.efi\n\
                    Boot0002  Old EAC\tHD(1,GPT,ab)\nBoot0011* UEFI OS\tHD(1,GPT,ab)\n";
        assert_eq!(boot_entry(text, "eac"), Some(("0000".into(), false)));
        assert_eq!(boot_entry(text, "limine"), Some(("0001".into(), false)));
        assert_eq!(boot_entry(text, "os"), Some(("0011".into(), false))); // a word, not part of "CachyOS"
        assert_eq!(boot_entry(text, "windows"), None);
        assert_eq!(boot_entry(&format!("BootNext: 0000\n{text}"), "eac"), Some(("0000".into(), true)));
        assert_eq!(boot_entry(&format!("BootNext: 0001\n{text}"), "eac"), Some(("0000".into(), false)));
        assert_eq!(boot_entry(&text.replace("Boot0000* ", "Boot0000  "), "eac"), None); // inactive
    }

    #[test]
    fn lockout_message() {
        let conf = Faillock { deny: 3, unlock_time: 600, fail_interval: 900 };
        let line = |m: &regex::Captures| local_time(m).unwrap();
        let text = "ada:\nWhen                Type  Source                                           Valid\n\
                    2026-12-04 10:00:00 TTY   /dev/tty2                                            V\n\
                    2026-12-04 10:00:05 TTY   /dev/tty2                                            V\n\
                    2026-12-04 10:00:10 TTY   /dev/tty2                                            V\n\
                    2026-12-04 09:00:00 TTY   /dev/tty2                                            I\n";
        let last = line(&FAILED_LOGIN.captures("2026-12-04 10:00:10 TTY /dev/tty2 V").unwrap());
        assert_eq!(
            lockout(&conf, text, last + 20.0).unwrap(),
            "Too many failed attempts: locked for 9 min 41 s. Your password will work after that."
        );
        assert_eq!(
            lockout(&conf, text, last + 560.5).unwrap(),
            "Too many failed attempts: locked for 40 s. Your password will work after that."
        );
        assert_eq!(lockout(&conf, text, last + 600.0), None); // over
        assert_eq!(lockout(&conf, text, last + 2000.0), None); // old failures don't count
        let two = text.replacen("10:00:05 TTY   /dev/tty2                                            V", "10:00:05 TTY   /dev/tty2                                            I", 1);
        assert_eq!(lockout(&conf, &two, last + 20.0), None); // two failures: not locked
        assert_eq!(lockout(&Faillock { deny: 0, ..conf }, text, last + 20.0), None);
    }

    #[test]
    fn a_window_owns_its_childrens_sound() {
        let parents = HashMap::from([(100, 1), (200, 100), (300, 200), (400, 1)]);
        let streams = json!([
            {"index": 5, "mute": false, "properties": {"application.process.id": "300"}},
            {"index": 6, "mute": true, "properties": {"application.process.id": 100}},
            {"index": 7, "mute": false, "properties": {"application.process.id": "400"}},
            {"index": 8, "mute": false, "properties": {}},
        ]);
        assert_eq!(window_streams(streams.as_array().unwrap(), 100, &parents), [(5, false), (6, true)]);
        assert_eq!(window_streams(streams.as_array().unwrap(), 999, &parents), []);
    }
}
