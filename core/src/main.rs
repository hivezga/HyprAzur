//! HyprAzur's backend, one module at a time replacing lib/*.py.
//!
//! Usage: hyprazur-core <module> <args...>
//!
//! Each module takes the same arguments and prints the same JSON as the Python file it
//! replaces (`hyprazur-core theme colors <dir>` is `lib/theme.py colors <dir>`), so
//! bin/hyprazur and the shell don't change. tests/golden/run.sh checks that:
//!   HYPRAZUR_BACKEND=rust tests/golden/run.sh
//!
//! Exit codes: 0 done, 1 refused or failed (JSON on stdout says why where the Python did),
//! 2 wrong usage, 3 this module isn't ported yet (the caller falls back to Python).

mod apply;
mod generate;
mod hardware;
mod pages;
mod paths;
mod py;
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
        // Partly ported: it answers 3 itself for the commands lib/settings.py still has.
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
        // Silent: bin/hyprazur sees the 3 and runs lib/<module>.py instead. That also
        // covers a binary older than the checkout being asked for a module it lacks.
        None => ExitCode::from(3),
    }
}
