//! What Hyprland tells about monitors and windows, over its own sockets.

use crate::sources::{post, Desktop, Event};
use crate::window::{meets, RECT};
use serde_json::Value;
use std::io::{BufRead, BufReader, Read, Write};
use std::os::unix::net::UnixStream;
use std::path::PathBuf;
use std::sync::{Condvar, Mutex};
use std::time::Duration;

#[derive(Clone, Debug, PartialEq)]
pub struct Monitor {
    pub name: String,
    /// Its corner among all monitors, and its size, both without scale.
    pub at: (i32, i32),
    pub size: (f32, f32),
    pub scale: f32,
    /// Pictures a second.
    pub rate: f32,
}

impl Default for Monitor {
    fn default() -> Self {
        Self { name: String::new(), at: (0, 0), size: (1920.0, 1080.0), scale: 1.0, rate: 60.0 }
    }
}

/// A window that can be seen now.
#[derive(Clone, Debug, PartialEq)]
struct Seen {
    pid: u32,
    area: RECT,
    full: bool,
    /// Floats, so the user can move it without Hyprland telling.
    loose: bool,
}

#[derive(Default)]
struct Desk {
    monitors: Vec<Monitor>,
    /// Workspaces that are on one of them now.
    open: Vec<i64>,
    /// Name of the one in use.
    focused: String,
    /// The one used last lies last.
    seen: Vec<Seen>,
    /// Process and address of every window there is, the one used last first.
    all: Vec<(u32, String)>,
    /// Process of the window with the keyboard.
    front: Option<u32>,
    /// Monitors with HyprAzur's bar along the top: how far below their edge it
    /// is, and its height.
    barred: Vec<(String, i32, i32)>,
}

static DESK: Mutex<Option<Desk>> = Mutex::new(None);
/// Held while asking, so an older answer never replaces a newer one.
static ASKING: Mutex<()> = Mutex::new(());
/// Whether windows are looked at again and again.
static TRAILING: (Mutex<bool>, Condvar) = (Mutex::new(false), Condvar::new());

fn socket(name: &str) -> Option<PathBuf> {
    let (run, own) = (std::env::var_os("XDG_RUNTIME_DIR")?, std::env::var_os("HYPRLAND_INSTANCE_SIGNATURE")?);
    Some(PathBuf::from(run).join("hypr").join(own).join(name))
}

/// Sends one command to Hyprland, and returns its answer.
pub fn ask(what: &str) -> Option<String> {
    let mut line = UnixStream::connect(socket(".socket.sock")?).ok()?;
    let _ = line.set_read_timeout(Some(Duration::from_secs(2)));
    line.write_all(what.as_bytes()).ok()?;
    let mut said = String::new();
    line.read_to_string(&mut said).ok()?;
    Some(said)
}

fn json(what: &str) -> Option<Value> {
    serde_json::from_str(&ask(&format!("j/{what}"))?).ok()
}

fn number(v: &Value) -> i32 {
    v.as_f64().unwrap_or(0.0) as i32
}

fn monitor_of(m: &Value) -> Option<Monitor> {
    let scale = m["scale"].as_f64().filter(|s| *s > 0.0)? as f32;
    let (w, h) = (m["width"].as_f64()? as f32 / scale, m["height"].as_f64()? as f32 / scale);
    // Odd ones are turned on their side.
    let size = if m["transform"].as_i64().unwrap_or(0) % 2 == 1 { (h, w) } else { (w, h) };
    Some(Monitor {
        name: m["name"].as_str()?.into(),
        at: (number(&m["x"]), number(&m["y"])),
        size, scale,
        rate: m["refreshRate"].as_f64().unwrap_or(60.0) as f32,
    })
}

/// Workspaces that are on a monitor now, the special ones among them.
fn open_ones(monitors: &Value) -> Vec<i64> {
    let ids = monitors.as_array().into_iter().flatten().flat_map(|m| {
        let special = m["specialWorkspace"]["id"].as_i64().filter(|_| m["specialWorkspace"]["name"] != "");
        [m["activeWorkspace"]["id"].as_i64(), special]
    });
    ids.flatten().collect()
}

/// Layer of the bar, and what Hyprland tells when it comes or goes.
const BAR: &str = "hyprazur-bar";

/// Monitors that have the bar along their top, by what is on each layer.
fn barred(layers: &Value, monitors: &[Monitor]) -> Vec<(String, i32, i32)> {
    let find = |m: &Monitor| {
        let levels = layers[&m.name]["levels"].as_object()?;
        let bar = levels.values().flat_map(|all| all.as_array().into_iter().flatten()).find(|l| l["namespace"] == BAR)?;
        let (top, high) = (number(&bar["y"]) - m.at.1, number(&bar["h"]));
        (number(&bar["w"]) > high && (top as f32) < m.size.1 / 2.0).then(|| (m.name.clone(), top, high))
    };
    monitors.iter().filter_map(find).collect()
}

fn read(monitors: &Value, clients: &Value, front: &Value, layers: &Value) -> Desk {
    let all_monitors = || monitors.as_array().into_iter().flatten().filter(|m| m["disabled"] != true);
    let open = open_ones(monitors);
    let (seen, all) = windows(clients, &open);
    let on: Vec<Monitor> = all_monitors().filter_map(monitor_of).collect();
    Desk {
        barred: barred(layers, &on),
        monitors: on,
        open,
        focused: all_monitors().find(|m| m["focused"] == true).and_then(|m| m["name"].as_str()).unwrap_or_default().into(),
        seen, all,
        front: front["pid"].as_u64().map(|p| p as u32),
    }
}

/// Those that can be seen, and process and address of all of them.
fn windows(clients: &Value, open: &[i64]) -> (Vec<Seen>, Vec<(u32, String)>) {
    let mut clients: Vec<&Value> = clients.as_array().into_iter().flatten().filter(|c| c["mapped"] != false).collect();
    clients.sort_by_key(|c| c["focusHistoryID"].as_i64().filter(|n| *n >= 0).unwrap_or(i64::MAX));
    let pid = |c: &Value| c["pid"].as_u64().map(|p| p as u32);
    let seen = clients.iter().rev().filter(|c| {
        c["hidden"] != true && (c["pinned"] == true || c["workspace"]["id"].as_i64().is_some_and(|w| open.contains(&w)))
    });
    let seen = seen.filter_map(|c| {
        let (left, top) = (number(&c["at"][0]), number(&c["at"][1]));
        Some(Seen {
            pid: pid(c)?,
            area: RECT { left, top, right: left + number(&c["size"][0]), bottom: top + number(&c["size"][1]) },
            // 1 is maximized, which leaves the bar alone.
            full: c["fullscreen"].as_i64().unwrap_or(0) & 2 != 0,
            loose: c["floating"] == true,
        })
    }).collect();
    (seen, clients.iter().filter_map(|c| Some((pid(c)?, c["address"].as_str()?.to_string()))).collect())
}

/// Asks for everything again. False when Hyprland does not answer.
pub fn refresh() -> bool {
    let _turn = ASKING.lock().unwrap();
    let (Some(monitors), Some(clients)) = (json("monitors"), json("clients")) else { return false };
    let front = json("activewindow").unwrap_or_default();
    let layers = json("layers").unwrap_or_default();
    *DESK.lock().unwrap() = Some(read(&monitors, &clients, &front, &layers));
    true
}

/// Asks only where the windows are.
fn follow_windows() {
    let _turn = ASKING.lock().unwrap();
    let Some(clients) = json("clients") else { return };
    if let Some(desk) = DESK.lock().unwrap().as_mut() {
        (desk.seen, desk.all) = windows(&clients, &desk.open);
    }
}

/// Looks at the windows a few times a second from now on, or no longer. While
/// one is dragged or resized, Hyprland tells nothing.
pub fn trail(on: bool) {
    let (now, wake) = &TRAILING;
    let mut now = now.lock().unwrap();
    if *now != on {
        *now = on;
        wake.notify_one();
    }
}

fn with<R>(f: impl FnOnce(&Desk) -> R) -> Option<R> {
    DESK.lock().unwrap().as_ref().map(f)
}

/// Events that say nothing about where windows are.
const IDLE: [&str; 9] = [
    "windowtitle", "windowtitlev2", "activelayout", "openlayer", "closelayer", "submap", "screencast", "screencastv2", "urgent",
];

/// Follows the desktop from now on.
pub fn start() {
    std::thread::spawn(|| loop {
        let (on, wake) = &TRAILING;
        drop(wake.wait_while(on.lock().unwrap(), |on| !*on).unwrap());
        follow_windows();
        std::thread::sleep(Duration::from_millis(250));
    });
    std::thread::spawn(|| {
        let Some(path) = socket(".socket2.sock") else { return };
        while let Ok(line) = UnixStream::connect(&path) {
            if refresh() {
                post(Event::Desktop(Desktop::Windows));
            }
            follow(line);
            // It answers again after a moment, or the session has ended.
            std::thread::sleep(Duration::from_secs(1));
        }
    });
}

fn follow(line: UnixStream) {
    let mut lines = BufReader::new(line);
    let mut text = String::new();
    loop {
        text.clear();
        if !matches!(lines.read_line(&mut text), Ok(n) if n > 0) {
            return;
        }
        let idle = |(name, of): (&str, &str)| IDLE.contains(&name) && of.trim() != BAR;
        if text.split_once(">>").is_none_or(idle) {
            continue;
        }
        // The bar moves only after these, once Hyprland has made room or has none left.
        if text.starts_with("configreloaded") || text.trim_end().ends_with(BAR) {
            soon();
        }
        // One step of the user is several events, so wait for the rest of them.
        std::thread::sleep(Duration::from_millis(20));
        lines.consume(lines.buffer().iter().rposition(|b| *b == b'\n').map_or(0, |n| n + 1));
        if refresh() {
            post(Event::Desktop(Desktop::Windows));
        }
    }
}

/// The monitor called `name`, or if there is none, the one in use.
pub fn monitor(name: &str) -> Monitor {
    let found = with(|d| {
        let by = |n: &str| d.monitors.iter().find(|m| !n.is_empty() && m.name == n);
        by(name).or_else(|| by(&d.focused)).or(d.monitors.first()).cloned()
    });
    found.flatten().unwrap_or_default()
}

/// Every monitor there is.
pub fn monitors() -> Vec<Monitor> {
    with(|d| d.monitors.clone()).unwrap_or_default()
}

/// Name of the monitor in use.
pub fn focused() -> String {
    with(|d| d.focused.clone()).unwrap_or_default()
}

/// Where the bar is on the monitor called `name`, from its top edge, and how high.
/// It can be switched off, kept to some monitors, moved down by something else at
/// the edge, or gone for a moment while the shell starts again.
pub fn bar(name: &str) -> Option<(f32, f32)> {
    with(|d| d.barred.iter().find(|m| m.0 == name).map(|m| (m.1 as f32, m.2 as f32))).flatten()
}

/// Looks again in a moment: the shell is about to change too, and Hyprland tells
/// nothing when a layer only moves.
pub fn soon() {
    std::thread::spawn(|| {
        std::thread::sleep(Duration::from_millis(700));
        if refresh() {
            post(Event::Desktop(Desktop::Windows));
        }
    });
}

/// No monitor is connected, or none is on.
pub fn none() -> bool {
    with(|d| d.monitors.is_empty()).unwrap_or(true)
}

/// The largest scale of any monitor, if there is one.
pub fn scale() -> Option<f32> {
    with(|d| d.monitors.iter().map(|m| m.scale).fold(0.0, f32::max)).filter(|s| *s > 0.0)
}

/// True while the window of another program covers part of `area`.
pub fn covered(area: &RECT) -> bool {
    let mine = std::process::id();
    with(|d| d.seen.iter().any(|w| w.pid != mine && meets(&w.area, area))).unwrap_or(false)
}

/// True while a window of another program floats somewhere in `area`.
pub fn loose(area: &RECT) -> bool {
    let mine = std::process::id();
    with(|d| d.seen.iter().any(|w| w.loose && w.pid != mine && meets(&w.area, area))).unwrap_or(false)
}

/// True while what is in front at `area` fills the screen.
pub fn full(area: &RECT) -> bool {
    with(|d| d.seen.iter().rev().find(|w| meets(&w.area, area)).is_some_and(|w| w.full)).unwrap_or(false)
}

/// True when the window with the keyboard belongs to one of `pids`.
pub fn in_front(pids: &[u32]) -> bool {
    with(|d| d.front.is_some_and(|p| pids.contains(&p))).unwrap_or(false)
}

/// Brings up a window of the first of `pids` that has one. False if none has.
pub fn raise(pids: &[u32]) -> bool {
    let found = with(|d| pids.iter().find_map(|p| d.all.iter().find(|w| w.0 == *p)).map(|w| w.1.clone())).flatten();
    found.is_some_and(|address| {
        ask(&format!("dispatch hl.dsp.focus({{ window = \"address:{address}\" }})")).is_some_and(|said| said.trim() == "ok")
    })
}

/// An option of Hyprland that is on or off.
pub fn option(name: &str) -> Option<bool> {
    let said = json(&format!("getoption {name}"))?;
    said["bool"].as_bool().or_else(|| said["int"].as_i64().map(|v| v != 0))
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn client(pid: u32, at: [i32; 2], size: [i32; 2], order: i32, more: Value) -> Value {
        let mut c = json!({
            "pid": pid, "address": format!("0x{pid}"), "at": at, "size": size, "focusHistoryID": order, "mapped": true,
            "hidden": false, "pinned": false, "fullscreen": 0, "workspace": { "id": 1 },
        });
        c.as_object_mut().unwrap().extend(more.as_object().unwrap().clone());
        c
    }

    #[test]
    fn hyprlands_answers_are_understood() {
        let monitors = json!([
            { "name": "DP-1", "x": 0, "y": 0, "width": 3440, "height": 1440, "scale": 1.0, "refreshRate": 180.0, "transform": 0,
              "focused": false, "activeWorkspace": { "id": 1 }, "specialWorkspace": { "id": 0, "name": "" } },
            { "name": "DP-3", "x": 3440, "y": 0, "width": 2560, "height": 1440, "scale": 2.0, "refreshRate": 60.0, "transform": 1,
              "focused": true, "activeWorkspace": { "id": 2 }, "specialWorkspace": { "id": -98, "name": "special:dropdown" } },
        ]);
        let film = json!({ "fullscreen": 2 });
        let clients = json!([
            client(7, [14, 62], [3412, 1364], 0, json!({})),
            client(8, [0, 0], [3440, 1440], 1, film),
            client(9, [0, 0], [3440, 1440], 2, json!({ "workspace": { "id": 5 } })),
            client(10, [3500, 0], [100, 100], 3, json!({ "workspace": { "id": -98 }, "floating": true })),
        ]);
        // The bar is along the top of one, and down the side of the other.
        let layers = json!({
            "DP-1": { "levels": { "2": [{ "namespace": "hyprazur-bar", "x": 12, "y": 12, "w": 3416, "h": 36 }], "3": [] } },
            "DP-3": { "levels": { "2": [{ "namespace": "hyprazur-bar", "x": 0, "y": 0, "w": 36, "h": 1280 }] } },
        });
        let d = read(&monitors, &clients, &json!({ "pid": 7 }), &layers);
        assert_eq!(d.barred, [("DP-1".to_string(), 12, 36)]);
        assert_eq!((d.focused.as_str(), d.front, d.monitors.len()), ("DP-3", Some(7), 2));
        // On its side, and half the size at twice the scale.
        assert_eq!((d.monitors[1].at, d.monitors[1].size), ((3440, 0), (720.0, 1280.0)));
        // The last one used lies on top, and what is on no monitor is not seen.
        assert_eq!(d.seen.iter().map(|w| (w.pid, w.full)).collect::<Vec<_>>(), [(10, false), (8, true), (7, false)]);
        assert_eq!(d.all.len(), 4);

        *DESK.lock().unwrap() = Some(d);
        let island = RECT { left: 1300, top: 12, right: 2100, bottom: 48 };
        // The film lies under a window that leaves the bar free.
        assert!(covered(&island) && full(&island));
        assert!(in_front(&[3, 7]) && !in_front(&[8]));
        assert_eq!((monitor("").name, monitor("DP-1").name, monitor("gone").name), ("DP-3".into(), "DP-1".into(), "DP-3".into()));
        assert_eq!(scale(), Some(2.0));
        // Only the monitor with the floating one has to be watched.
        assert!(!loose(&RECT { left: 0, top: 0, right: 3440, bottom: 1440 }));
        assert!(loose(&RECT { left: 3440, top: 0, right: 4160, bottom: 1280 }));
        // With no monitor on, nothing is known about the scale.
        *DESK.lock().unwrap() = Some(read(&json!([]), &json!([]), &json!({}), &json!({})));
        assert_eq!((none(), scale()), (true, None));
        *DESK.lock().unwrap() = None;
        assert!(none() && !covered(&island) && !full(&island));
    }
}
