//! Brings the app behind an activity to the front. Hyprland does it for any
//! window. Players and installed apps without one are asked to show themselves.

use crate::desk;
use crate::sources::apps::{entries, entry, stem};
use crate::sources::{calls, media};
use std::process::{Command, Stdio};
use std::sync::mpsc::{channel, Sender};
use std::sync::OnceLock;
use std::time::Duration;

/// Parts of the system where something can be done about what is shown.
#[derive(Clone, Copy)]
pub enum Place {
    Power,
    Bluetooth,
    Tasks,
    Shortcuts,
    Island,
}

/// Runs a program to its end, on a thread of its own.
fn start(program: &str, args: &[&str]) {
    let (program, args) = (program.to_string(), args.iter().map(|a| a.to_string()).collect::<Vec<_>>());
    std::thread::spawn(move || run(&program, &args));
}

fn run(program: &str, args: &[String]) -> bool {
    let child = Command::new(program).args(args).stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null()).spawn();
    child.and_then(|mut c| c.wait()).is_ok_and(|s| s.success())
}

pub fn settings(place: Place) {
    match place {
        Place::Power => start("hyprazur", &["settings", "power"]),
        Place::Bluetooth => start("hyprazur", &["settings", "bluetooth"]),
        Place::Shortcuts => start("hyprazur", &["settings", "shortcuts"]),
        Place::Island => start("hyprazur", &["settings", "island"]),
        Place::Tasks => start("hyprazur", &["term", "btop"]),
    }
}

/// Opens the calendar of the bar, or closes it.
pub fn calendar() {
    start("hyprazur", &["island", "calendar"]);
}

/// Tells HyprAzur that a feature its bar has too is on the island now, or not
/// any more, so it is never in both or in neither.
pub fn share(feature: &'static str, here: bool) {
    // One after the other, or of two quick clicks the first could win.
    static WORK: OnceLock<Sender<(&'static str, bool)>> = OnceLock::new();
    let send = WORK.get_or_init(|| {
        let (send, receive) = channel();
        std::thread::spawn(move || {
            while let Ok(first) = receive.recv() {
                // The island saves its own settings first, which this makes HyprAzur change.
                std::thread::sleep(Duration::from_millis(400));
                for (feature, here) in newest(std::iter::once(first).chain(receive.try_iter())) {
                    let place = if here { "island" } else { "bar" };
                    run("hyprazur", &["settings".into(), "set".into(), format!("bar.shared.{feature}"), place.into()]);
                }
            }
        });
        send
    });
    let _ = send.send((feature, here));
}

/// The last word on each feature.
fn newest(all: impl Iterator<Item = (&'static str, bool)>) -> Vec<(&'static str, bool)> {
    let mut last: Vec<(&str, bool)> = vec![];
    for (feature, here) in all {
        last.retain(|l| l.0 != feature);
        last.push((feature, here));
    }
    last
}

/// Opens an address in the browser.
pub fn web(address: &str) {
    start("xdg-open", &[address]);
}

/// `id` is a player, an installed app or a program file.
pub fn focus(id: &str) {
    let id = id.to_string();
    // Asking other programs can take a while.
    std::thread::spawn(move || {
        let path = id.starts_with('/').then_some(id.as_str());
        let name = path.map_or_else(|| id.clone(), stem);
        // A player may only be able to say that it is ready, not come forward.
        let pids = media::pid(&id).map_or_else(|| {
            calls::running().into_iter().filter(|r| stem(&r.1) == name.to_lowercase()).map(|r| r.0).collect()
        }, |pid| vec![pid]);
        if desk::raise(&pids) || media::raise(&id) {
            return;
        }
        // Starting an app that runs already brings it up. This keeps it in a
        // unit of its own, so it stays when the island leaves.
        if let Some(app) = entry(entries(), &name, path) {
            let id = app.id.trim_end_matches(".desktop");
            let _ = run("app2unit", &[format!("{id}.desktop")]) || run("gtk-launch", &[id.to_string()]);
        }
    });
}

/// Brings up the first window owned by one of `pids`, in order.
pub fn focus_process(pids: &[u32]) {
    let pids = pids.to_vec();
    std::thread::spawn(move || desk::raise(&pids));
}

/// True when the window in front belongs to one of `pids`.
pub fn in_front(pids: &[u32]) -> bool {
    desk::in_front(pids)
}

#[cfg(test)]
mod tests {
    #[test]
    fn only_the_last_click_counts() {
        let clicks = [("media", false), ("clock", true), ("media", true), ("media", false)];
        assert_eq!(super::newest(clicks.into_iter()), [("clock", true), ("media", false)]);
        assert!(super::newest(std::iter::empty()).is_empty());
    }
}
