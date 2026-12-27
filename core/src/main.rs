//! HyprAzur's backend: settings, themes, hardware profile, web apps and the system look.
//!
//! Usage: hyprazur-core <module> <args...>
//!
//! bin/hyprazur and the shell call it and read the JSON it prints. It replaced a set of
//! Python scripts and still prints exactly what they did (see py.rs), because the shell and
//! people's settings files were written against that output. tests/golden/ and
//! tests/scenarios/ hold that output as snapshots.
//!
//! Exit codes: 0 done, 1 refused or failed (JSON on stdout says why), 2 wrong usage,
//! 3 no such module.

mod apply;
mod generate;
mod hardware;
mod island;
mod pages;
mod paths;
mod compat;
mod settings;
mod sys;
mod system;
mod theme;
mod tools;
mod webapps;

use std::process::ExitCode;

/// A ported module: takes the arguments after its name.
type Module = fn(&[String]) -> ExitCode;

/// What went wrong, in words for the person at the terminal.
pub type Res<T> = Result<T, String>;

fn module(name: &str) -> Option<Module> {
    match name {
        "hardware" => Some(hardware::main),
        "system" => Some(system::main),
        "theme" => Some(theme::main),
        "tools" => Some(tools::main),
        "settings" => Some(settings::main),
        "webapps" => Some(webapps::main),
        _ => None,
    }
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let Some(name) = args.first() else {
        eprintln!("usage: hyprazur-core <theme|hardware|tools|...> <args...>");
        return ExitCode::from(2);
    };
    match module(name) {
        Some(run) => run(&args[1..]),
        None => {
            eprintln!("hyprazur-core: no module named {name}");
            ExitCode::from(3)
        }
    }
}

/// VERSION (what `hyprazur --version` and About show), core/Cargo.toml and the CHANGELOG must
/// name the same version.
#[cfg(test)]
mod version {
    #[test]
    fn version_cargo_and_changelog_agree() {
        let repo = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("..");
        let version = std::fs::read_to_string(repo.join("VERSION")).unwrap().trim().to_string();
        assert_eq!(version, env!("CARGO_PKG_VERSION"), "VERSION and core/Cargo.toml differ");
        let changelog = std::fs::read_to_string(repo.join("CHANGELOG.md")).unwrap();
        assert!(changelog.contains(&format!("\n## [{version}] - ")), "CHANGELOG.md has no section for {version}");
        assert!(changelog.contains(&format!("\n[{version}]: ")), "CHANGELOG.md has no link for {version}");
    }
}
