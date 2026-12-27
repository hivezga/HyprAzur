//! Nothing is installed from here: the island comes with HyprAzur, and what
//! Skylight's own releases have would replace this version of it.

use super::Version;
use std::io::{Error, Result};
use std::path::{Path, PathBuf};

pub const SETUP: &str = "";

pub fn installed() -> bool {
    false
}

pub fn folder() -> PathBuf {
    crate::boot::folder("XDG_CACHE_HOME", ".cache").join("Skylight/update")
}

pub fn sum(_: &Path) -> Result<String> {
    Err(Error::other("updates come with HyprAzur"))
}

pub fn run(_: &Path, _: Version) -> Result<()> {
    Err(Error::other("updates come with HyprAzur"))
}
