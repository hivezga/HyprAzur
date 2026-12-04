//! Where HyprAzur keeps things. The same places the Python backend used, from the same variables.
#![allow(dead_code)] // used as modules are ported

use std::env;
use std::path::PathBuf;

/// The user's home directory ($HOME).
pub fn home() -> PathBuf {
    PathBuf::from(env::var_os("HOME").unwrap_or_default())
}

/// A file or folder of the system ("/var/log/pacman.log") that is only read. Tests point
/// $HYPRAZUR_SYSROOT at a folder that stands in for "/".
pub fn system(path: &str) -> PathBuf {
    match env::var_os("HYPRAZUR_SYSROOT") {
        Some(root) if !root.is_empty() => PathBuf::from(root).join(path.trim_start_matches('/')),
        _ => PathBuf::from(path),
    }
}

/// HyprAzur's own files: $HYPRAZUR_PATH, or ~/.local/share/hyprazur.
pub fn hyprazur() -> PathBuf {
    match env::var_os("HYPRAZUR_PATH") {
        Some(path) if !path.is_empty() => PathBuf::from(path),
        _ => home().join(".local/share/hyprazur"),
    }
}

/// What the user changed: ~/.config/hyprazur.
pub fn config() -> PathBuf {
    home().join(".config/hyprazur")
}

/// What HyprAzur generates: ~/.local/state/hyprazur.
pub fn state() -> PathBuf {
    home().join(".local/state/hyprazur")
}

/// Files generated from System Settings: ~/.local/state/hyprazur/settings.
pub fn settings_out() -> PathBuf {
    state().join("settings")
}

/// The file System Settings writes: ~/.config/hyprazur/settings.json.
pub fn settings_file() -> PathBuf {
    config().join("settings.json")
}

/// Every known setting: default/settings/schema.json.
pub fn schema_file() -> PathBuf {
    hyprazur().join("default/settings/schema.json")
}
