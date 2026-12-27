//! What the Settings window's pages show and do beyond plain settings: keyboard layouts,
//! Hyprland's options, default apps, software and updates, games, your account, About.

use crate::generate::round_to;
use crate::settings::{effective_flat, flatten, hypr_options, load_schema, load_user};
use crate::sys::{self, Done};
use crate::{apply, paths, compat, Res};
use regex::Regex;
use serde_json::{json, Map, Value};
use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::ffi::CStr;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::LazyLock;

use crate::sys::re;

static STUB_FIELD: LazyLock<Regex> = LazyLock::new(|| re(r"(?m)^---@field \['([a-z0-9_.]+)'\] ([^\n]+)$"));
static GIO_APP: LazyLock<Regex> = LazyLock::new(|| re(r"^\s+([\w.+-]+\.desktop)$"));
static DESKTOP_ID: LazyLock<Regex> = LazyLock::new(|| re(r"^[\w.+-]+\.desktop$"));
static UPDATE: LazyLock<Regex> = LazyLock::new(|| re(r"^(\S+)\s+(\S+)\s+->\s+(\S+)"));
static PACKAGE: LazyLock<Regex> = LazyLock::new(|| re(r"^[\w.+@-]+$"));
static WORD: LazyLock<Regex> = LazyLock::new(|| re(r"^[\w.+-]+$"));
static SEARCH_HIT: LazyLock<Regex> = LazyLock::new(|| re(r"^(\S+)/(\S+) (\S+)(.*)$"));
static QT_UPGRADE: LazyLock<Regex> =
    LazyLock::new(|| re(r"^\[([^\]]+)\] \[ALPM\] (?:upgraded|installed) qt6-base \((?:(\d+\.\d+)\S* -> )?(\d+\.\d+)"));
static STEAM_TOOLS: LazyLock<Regex> = LazyLock::new(|| re(r"(?i)^(Proton|Steam Linux Runtime|Steamworks Common|SteamVR|Steam Audio)"));
static SKIP_EXE: LazyLock<Regex> = LazyLock::new(|| {
    re(r"(?i)(unins|setup|install|launcher|crash|report|redist|vc_?redist|dxsetup|helper|updater|update|editor|switcher|browser|error|agent|bootstrap|cefprocess|uploader|benchmark)")
});
static LUTRIS_EXE: LazyLock<Regex> = LazyLock::new(|| re(r"(?m)^\s*exe:\s*(.+)$"));
static SDDM_USER: LazyLock<Regex> = LazyLock::new(|| re(r"(?m)^\s*User\s*=\s*(\S+)"));

// ---------------------------------------------------------------- helpers --

/// Run a program in English: what pacman and the others print is read here, and their field
/// names are translated otherwise.
fn run(command: &[&str], seconds: u64) -> Option<Done> {
    let (program, args) = command.split_first()?;
    sys::exec(program, args, &[("LC_ALL", "C.UTF-8"), ("LANGUAGE", "")], seconds)
}

/// The AUR helper that is installed (paru or yay: both take the same options).
fn aur_helper() -> Option<&'static str> {
    ["paru", "yay"].into_iter().find(|helper| sys::which(helper).is_some())
}

/// What a program printed, when it could be run at all.
fn printed(command: &[&str], seconds: u64) -> String {
    run(command, seconds).map(|d| d.out).unwrap_or_default()
}

/// The first line a program printed, when it succeeded ("" otherwise).
fn first_line(command: &[&str]) -> String {
    let out = run(command, 5).filter(|d| d.ok).map(|d| d.out).unwrap_or_default();
    out.trim().lines().next().unwrap_or("").trim().to_string()
}

/// A file as text, odd bytes replaced. None when it can't be read.
fn read(path: &Path) -> Option<String> {
    fs::read(path).ok().map(|bytes| String::from_utf8_lossy(&bytes).into_owned())
}

use crate::sys::text as shown;

fn text<'a>(value: &'a Value, key: &str) -> &'a str {
    value.get(key).and_then(Value::as_str).unwrap_or("")
}

/// The entries of a folder (nothing when it can't be read), in the order the system lists them.
fn entries(folder: &Path) -> Vec<PathBuf> {
    fs::read_dir(folder).into_iter().flatten().flatten().map(|e| e.path()).collect()
}

fn file_name(path: &Path) -> String {
    path.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default()
}

/// Does `name` match a pattern where `*` stands for any run of characters?
fn wildcard(pattern: &str, name: &str) -> bool {
    let mut parts = pattern.split('*');
    let first = parts.next().unwrap_or("");
    let Some(mut rest) = name.strip_prefix(first) else { return false };
    let Some(last) = parts.next_back() else { return rest.is_empty() };
    for middle in parts {
        match rest.find(middle) {
            Some(at) => rest = &rest[at + middle.len()..],
            None => return false,
        }
    }
    rest.ends_with(last)
}

/// Paths under `base` matching `a/b*/c` (each part a name, `*` for any run of characters).
fn glob(base: &Path, pattern: &str) -> Vec<PathBuf> {
    let mut found = vec![base.to_path_buf()];
    for part in pattern.split('/') {
        let step = |dir: &PathBuf| -> Vec<PathBuf> {
            if part.contains('*') {
                entries(dir).into_iter().filter(|p| wildcard(part, &file_name(p))).collect()
            } else {
                Some(dir.join(part)).filter(|p| p.exists()).into_iter().collect()
            }
        };
        found = found.iter().flat_map(step).collect();
    }
    found
}

fn sorted(mut paths: Vec<PathBuf>) -> Vec<PathBuf> {
    paths.sort();
    paths
}

/// `Key : value` lines of one `pacman -Qi` / `-Si` block.
fn pacman_fields(block: &str) -> HashMap<String, String> {
    let pairs = block.lines().filter_map(|line| line.split_once(':')).filter(|(_, value)| !value.is_empty());
    pairs.map(|(key, value)| (key.trim().to_string(), value.trim().to_string())).collect()
}

/// The last `count` lines of a log.
fn tail(log: &str, count: usize) -> impl Iterator<Item = &str> {
    let lines: Vec<&str> = log.lines().collect();
    let skip = lines.len().saturating_sub(count);
    lines.into_iter().skip(skip)
}

// --------------------------------------------------------------- keyboard --

/// Layouts (with variants) and options from the xkb rules, for the Keyboard page.
fn xkb_lists() -> Value {
    xkb_parse(&read(Path::new("/usr/share/X11/xkb/rules/evdev.lst")).unwrap_or_default())
}

fn xkb_parse(rules: &str) -> Value {
    let mut section = "";
    let mut layouts: Vec<(String, String, Vec<Value>)> = Vec::new();
    let mut options = Vec::new();
    for line in rules.lines() {
        if let Some(name) = line.strip_prefix("! ") {
            section = name.trim();
            continue;
        }
        let Some((name, desc)) = line.trim().split_once(char::is_whitespace) else { continue };
        let desc = desc.trim_start();
        if desc.is_empty() {
            continue;
        }
        match section {
            "layout" => match layouts.iter_mut().find(|l| l.0 == name) {
                Some(known) => *known = (name.into(), desc.into(), Vec::new()),
                None => layouts.push((name.into(), desc.into(), Vec::new())),
            },
            "variant" => {
                let (parent, label) = desc.split_once(": ").unwrap_or((desc, ""));
                if let Some(layout) = layouts.iter_mut().find(|l| l.0 == parent) {
                    layout.2.push(json!({"name": name, "desc": if label.is_empty() { desc } else { label }}));
                }
            }
            "option" if name.contains(':') => options.push(json!({"name": name, "desc": desc})),
            _ => {}
        }
    }
    layouts.sort_by_key(|l| l.1.to_lowercase());
    let layouts: Vec<Value> = layouts.into_iter().map(|(name, desc, variants)| json!({"name": name, "desc": desc, "variants": variants})).collect();
    json!({"layouts": layouts, "options": options})
}

// ---------------------------------------------------------------- Hyprland --

/// Every option the Lua config accepts (from Hyprland's stubs), with description, range,
/// choices and live value, for the Advanced page. Names use the Lua spelling (misc.vrr).
fn hypr_option_list() -> Value {
    let Ok(stubs) = fs::read_to_string("/usr/share/hypr/stubs/hl.meta.lua") else { return json!([]) };
    let descriptions: Vec<Value> = serde_json::from_str(&printed(&["hyprctl", "descriptions", "-j"], 30)).unwrap_or_default();
    json!(hypr_option_rows(&stubs, &descriptions, hypr_options))
}

fn hypr_option_rows(stubs: &str, descriptions: &[Value], live: impl Fn(&[String]) -> Map<String, Value>) -> Vec<Value> {
    let norm = |name: &str| name.replace([':', '.', '-'], "_");
    let types: BTreeMap<&str, &str> = STUB_FIELD.captures_iter(stubs).map(|m| (m.get(1).map_or("", |g| g.as_str()), m.get(2).map_or("", |g| g.as_str()))).collect();
    // One description without a name and none of them are used, as before.
    let named: Option<HashMap<String, &Value>> = descriptions.iter().map(|d| Some((norm(d.get("name")?.as_str()?), d))).collect();
    let named = named.unwrap_or_default();
    let names: Vec<String> = types.keys().map(|n| n.to_string()).collect();
    let live = live(&names);
    let mut out = Vec::new();
    for (name, lua_type) in types {
        let kind = if lua_type.contains("boolean") && !lua_type.contains("integer") {
            "bool"
        } else if lua_type.starts_with("integer") {
            "int"
        } else if lua_type.starts_with("number") {
            "float"
        } else if lua_type == "string" {
            "string"
        } else {
            continue; // gradients, gaps per side, vectors: leave those to config files
        };
        let d = named.get(&norm(name)).copied().unwrap_or(&Value::Null);
        let field = |key: &str| d.get(key).cloned().unwrap_or(Value::Null);
        let choices: Vec<Value> = d.get("map").and_then(Value::as_array).into_iter().flatten().filter_map(|m| m.as_object()?.iter().next()).map(|(label, value)| json!({"label": label, "value": value})).collect();
        out.push(json!({
            "name": name, "description": d.get("description").cloned().unwrap_or(json!("")), "type": kind, "default": field("default"),
            "min": field("min"), "max": field("max"), "map": choices, "value": live.get(name).cloned().unwrap_or(Value::Null),
        }));
    }
    out
}

/// The monitors and workspace rules Hyprland reports, as the displays.* settings.
fn layout_settings(monitors: &[Value], rules: &[Value]) -> Res<Map<String, Value>> {
    let mut layout = Vec::new();
    for m in monitors {
        let need = |key: &str| m.get(key).map(compat::str).ok_or_else(|| format!("a monitor has no {key}"));
        let refresh = m.get("refreshRate").and_then(Value::as_f64).ok_or("a monitor has no refreshRate")?;
        let scale = match m.get("scale") {
            Some(Value::Number(n)) if n.is_f64() => json!(round_to(n.as_f64().unwrap_or(1.0), 2)),
            Some(other) => other.clone(),
            None => json!(1),
        };
        layout.push(json!({
            "name": m.get("name").ok_or("a monitor has no name")?, "description": m.get("description").cloned().unwrap_or(json!("")),
            "mode": format!("{}x{}@{}", need("width")?, need("height")?, compat::g(round_to(refresh, 2))),
            "position": format!("{}x{}", need("x")?, need("y")?), "scale": scale,
            "transform": m.get("transform").cloned().unwrap_or(json!(0)), "enabled": !m.get("disabled").is_some_and(compat::truthy),
            "bitdepth": if m.get("currentFormat").map(compat::str).unwrap_or_default().contains("2101010") { 10 } else { 8 },
            "hdr": matches!(text(m, "colorManagementPreset"), "hdr" | "hdredid"),
        }));
    }
    let numbered = |r: &&Value| {
        let workspace = r.get("workspaceString").map(compat::str).unwrap_or_default();
        r.get("monitor").is_some_and(compat::truthy) && !workspace.is_empty() && workspace.chars().all(|c| c.is_ascii_digit())
    };
    let flag = |r: &Value, key: &str| r.get(key).is_some_and(compat::truthy);
    let workspaces: Vec<Value> = rules
        .iter()
        .filter(numbered)
        .map(|r| json!({"workspace": r["workspaceString"], "monitor": r["monitor"], "default": flag(r, "default"), "persistent": flag(r, "persistent")}))
        .collect();
    Ok(Map::from_iter([("displays.managed".to_string(), json!(true)), ("displays.monitors".to_string(), json!(layout)), ("displays.workspaces".to_string(), json!(workspaces))]))
}

/// Take over the current monitor layout and workspace rules ("Manage displays in Settings").
fn displays_import() -> Res<Value> {
    let ask = |what: &[&str]| -> Option<Vec<Value>> { serde_json::from_str(&run(what, 30)?.out).ok() };
    let (Some(monitors), Some(rules)) = (ask(&["hyprctl", "monitors", "all", "-j"]), ask(&["hyprctl", "workspacerules", "-j"])) else {
        return Ok(json!({"ok": false, "errors": ["couldn't read the current layout: Hyprland didn't answer"]}));
    };
    apply::patch_without_undo(&layout_settings(&monitors, &rules)?)
}

// ------------------------------------------------------------ default apps --

const ROLES: [(&str, &[&str]); 8] = [
    ("browser", &["x-scheme-handler/http", "x-scheme-handler/https", "text/html"]),
    ("files", &["inode/directory"]),
    ("text", &["text/plain"]),
    ("image", &["image/png", "image/jpeg", "image/webp", "image/gif", "image/bmp", "image/tiff", "image/avif", "image/jxl", "image/svg+xml"]),
    ("video", &["video/mp4", "video/x-matroska", "video/webm", "video/quicktime", "video/x-msvideo"]),
    ("audio", &["audio/mpeg", "audio/flac", "audio/ogg", "audio/x-wav"]),
    ("pdf", &["application/pdf"]),
    ("mail", &["x-scheme-handler/mailto"]),
];

/// An app's name from its desktop entry (its id without ".desktop" when there is none).
fn desktop_name(desktop_id: &str) -> String {
    let home = paths::home();
    let folders = [
        home.join(".local/share/applications"),
        paths::system("/usr/share/applications"),
        paths::system("/var/lib/flatpak/exports/share/applications"),
        home.join(".local/share/flatpak/exports/share/applications"),
    ];
    let entries = folders.iter().map(|folder| folder.join(desktop_id)).filter(|path| path.is_file()).filter_map(|path| read(&path));
    let name = entries.filter_map(|entry| entry.lines().find_map(|line| line.strip_prefix("Name=").map(|n| n.trim().to_string()))).next();
    name.unwrap_or_else(|| desktop_id.strip_suffix(".desktop").unwrap_or(desktop_id).to_string())
}

/// For each role: the current default and the apps that can open it (Default Apps page).
fn default_apps() -> Value {
    let mut out = Map::new();
    for (role, types) in ROLES {
        let (mime, current) = if role == "browser" {
            ("x-scheme-handler/https", first_line(&["xdg-settings", "get", "default-web-browser"]))
        } else {
            (types[0], first_line(&["xdg-mime", "query", "default", types[0]]))
        };
        let mut apps: Vec<String> = Vec::new();
        for line in printed(&["gio", "mime", mime], 30).lines() {
            if let Some(app) = GIO_APP.captures(line).map(|m| m[1].to_string()).filter(|app| !apps.contains(app)) {
                apps.push(app);
            }
        }
        if !current.is_empty() && !apps.contains(&current) {
            apps.insert(0, current.clone());
        }
        let apps: Vec<Value> = apps.iter().map(|id| json!({"id": id, "name": desktop_name(id)})).collect();
        out.insert(role.into(), json!({"default": current, "apps": apps}));
    }
    Value::Object(out)
}

fn set_default_app(role: &str, desktop_id: &str) -> Value {
    let Some((_, types)) = ROLES.iter().find(|(name, _)| *name == role).filter(|_| DESKTOP_ID.is_match(desktop_id)) else {
        return json!({"ok": false, "errors": ["unknown role or app"]});
    };
    if role == "browser" {
        run(&["xdg-settings", "set", "default-web-browser", desktop_id], 30);
    }
    run(&[&["xdg-mime", "default", desktop_id], *types].concat(), 30);
    json!({"ok": true})
}

/// Supported terminals that are installed (Default Apps page).
fn terminals() -> Res<Value> {
    let schema = load_schema()?;
    let options = schema.get("apps.terminal").and_then(|spec| spec.get("options")).and_then(Value::as_array).cloned().unwrap_or_default();
    Ok(options.into_iter().filter(|t| t.as_str().is_some_and(|t| sys::which(t).is_some())).collect())
}

// ---------------------------------------------------------------- software --

/// Package sets and their install state, last upgrade, pending migrations (Software page).
fn software() -> Value {
    let installed: BTreeSet<String> = printed(&["pacman", "-Qq"], 30).split_whitespace().map(String::from).collect();
    let mut sets = Map::new();
    let lists = sorted(entries(&paths::hyprazur().join("packages")).into_iter().filter(|p| p.extension().is_some_and(|e| e == "txt")).collect());
    for path in lists {
        let list = fs::read_to_string(&path).unwrap_or_default();
        let names: Vec<&str> = list.lines().map(|line| line.split('#').next().unwrap_or("").trim()).filter(|n| !n.is_empty()).collect();
        let missing: Vec<&str> = names.iter().copied().filter(|n| !installed.contains(*n)).collect();
        let set = path.file_stem().map(|s| s.to_string_lossy().into_owned()).unwrap_or_default();
        sets.insert(set, json!({"total": names.len(), "missing": missing, "packages": names}));
    }
    let log = read(&paths::system("/var/log/pacman.log")).unwrap_or_default();
    let upgrade = tail(&log, 20000).filter(|line| line.contains("starting full system upgrade")).last();
    let last: String = upgrade.map(|line| line.chars().skip(1).take(16).collect::<String>().replace('T', " ")).unwrap_or_default();
    let cli = shown(&paths::home().join(".local/bin/hyprazur"));
    let pending = printed(&[&cli, "migrate", "--list"], 30);
    let migrations: Vec<&str> = pending.lines().filter(|l| !l.trim().is_empty()).collect();
    json!({"sets": sets, "lastUpgrade": last, "migrations": migrations})
}

/// `name old -> new` lines (checkupdates, paru -Qua) -> [{name, old, new, source}].
fn parse_update_lines(listing: &str, source: &str) -> Vec<Value> {
    let found = listing.lines().filter_map(|line| UPDATE.captures(line.trim()));
    found.map(|m| json!({"name": m[1], "old": m[2], "new": m[3], "source": source})).collect()
}

/// Available updates (checkupdates uses a private database copy; no root, no lock).
fn updates() -> Value {
    let repo = run(&["checkupdates"], 90);
    let aur = aur_helper().and_then(|helper| run(&[helper, "-Qua"], 90));
    // checkupdates: 0 = updates listed, 2 = none, anything else = it couldn't check (offline, mirror down).
    let error = match &repo {
        None => "checkupdates is missing".to_string(),
        Some(done) if matches!(done.code, Some(0 | 2)) => String::new(),
        Some(done) => {
            let said = if done.err.is_empty() { &done.out } else { &done.err };
            said.trim().lines().next_back().unwrap_or("checkupdates failed").to_string()
        }
    };
    let mut repo_list = repo.filter(|d| d.ok).map(|d| parse_update_lines(&d.out, "repo")).unwrap_or_default();
    let aur_list = aur.filter(|d| d.ok).map(|d| parse_update_lines(&d.out, "aur")).unwrap_or_default();
    // Which repository each official update comes from (core, extra, cachyos-v3, ...).
    if !repo_list.is_empty() {
        let mut ask = vec!["pacman", "-Sp", "--print-format", "%r %n"];
        ask.extend(repo_list.iter().map(|u| text(u, "name")));
        let listing = run(&ask, 30).filter(|d| d.ok).map(|d| d.out).unwrap_or_default();
        let repos: HashMap<&str, &str> = listing.lines().filter_map(|l| l.split_once(' ')).map(|(repo, name)| (name, repo)).collect();
        let names: Vec<String> = repo_list.iter().map(|u| text(u, "name").to_string()).collect();
        for (update, name) in repo_list.iter_mut().zip(&names) {
            update["repo"] = json!(repos.get(name.as_str()).copied().unwrap_or(""));
        }
    }
    let items: Vec<Value> = repo_list.iter().chain(&aur_list).cloned().collect();
    let names: Vec<&str> = items.iter().map(|u| text(u, "name")).take(200).collect();
    json!({
        "repo": repo_list.len(), "aur": aur_list.len(), "packages": names, "items": items.iter().take(500).collect::<Vec<_>>(),
        "error": error.replace("==> ERROR: ", ""),
    })
}

/// {name: {description, installed version}} for the Software page's package lists.
fn package_info(names: &[String]) -> Value {
    let names: Vec<&str> = names.iter().map(String::as_str).filter(|n| PACKAGE.is_match(n)).collect();
    let mut out = Map::new();
    if names.is_empty() {
        return Value::Object(out);
    }
    let mut add = |listing: &str, installed: bool| {
        for fields in listing.split("\n\n").map(pacman_fields) {
            let field = |key: &str| fields.get(key).cloned().unwrap_or_default();
            if !field("Name").is_empty() {
                out.insert(field("Name"), json!({"description": field("Description"), "version": if installed { field("Version") } else { String::new() }}));
            }
        }
    };
    add(&printed(&[&["pacman", "-Qi"], names.as_slice()].concat(), 30), true);
    let missing: Vec<&str> = names.iter().copied().filter(|n| !out.contains_key(*n)).collect();
    if !missing.is_empty() {
        let mut add = |listing: &str| {
            for fields in listing.split("\n\n").map(pacman_fields) {
                let field = |key: &str| fields.get(key).cloned().unwrap_or_default();
                if !field("Name").is_empty() {
                    out.insert(field("Name"), json!({"description": field("Description"), "version": ""}));
                }
            }
        };
        add(&printed(&[&["pacman", "-Si"], missing.as_slice()].concat(), 30));
    }
    Value::Object(out)
}

/// Repo and AUR packages matching all the words (Software page).
fn pkg_search(words: &[String]) -> Value {
    if words.is_empty() || !words.iter().all(|w| WORD.is_match(w)) {
        return json!([]);
    }
    let words: Vec<&str> = words.iter().map(String::as_str).collect();
    let mut out = Vec::new();
    for command in [Some(["pacman", "-Ss"]), aur_helper().map(|helper| [helper, "-Ssa"])].into_iter().flatten() {
        let listing = printed(&[&command[..], &words].concat(), 30);
        let lines: Vec<&str> = listing.lines().collect();
        for (i, line) in lines.iter().enumerate() {
            let Some(m) = SEARCH_HIT.captures(line) else { continue };
            let description = lines.get(i + 1).filter(|next| next.starts_with(' ')).map(|next| next.trim()).unwrap_or("");
            out.push(json!({"repo": m[1], "name": m[2], "version": m[3], "description": description, "installed": m[4].to_lowercase().contains("installed")}));
        }
    }
    let (exact, rest): (Vec<Value>, Vec<Value>) = out.into_iter().partition(|p| text(p, "name") == words[0]);
    exact.into_iter().chain(rest).take(60).collect()
}

/// "2026-11-25T10:20:30..." as seconds since 1970, read as local time.
fn local_seconds(stamp: &str) -> Option<i64> {
    let stamp: String = stamp.chars().take(19).collect();
    let (date, time) = stamp.split_once('T')?;
    let numbers = |part: &str, by: char| part.split(by).map(|n| n.parse::<i32>().ok()).collect::<Option<Vec<i32>>>();
    let (date, time) = (numbers(date, '-')?, numbers(time, ':')?);
    if date.len() != 3 || time.len() != 3 || !(1..=12).contains(&date[1]) || !(1..=31).contains(&date[2]) || time[0] > 23 || time[1] > 59 || time[2] > 61 {
        return None;
    }
    // SAFETY: an all-zero `tm` is a valid value, and mktime only reads and normalizes it.
    let seconds = unsafe {
        let mut tm: libc::tm = std::mem::zeroed();
        (tm.tm_year, tm.tm_mon, tm.tm_mday) = (date[0] - 1900, date[1] - 1, date[2]);
        (tm.tm_hour, tm.tm_min, tm.tm_sec) = (time[0], time[1], time[2]);
        tm.tm_isdst = -1; // let the system decide whether summer time applies
        libc::mktime(&mut tm)
    };
    (seconds != -1).then_some(seconds as i64)
}

/// When qt6-base last changed its minor version, and to which: (timestamp, "6.12").
fn qt_minor_upgrade(log: &str) -> Option<(String, String)> {
    let upgrades = tail(log, 50000).filter_map(|line| QT_UPGRADE.captures(line));
    let minor = upgrades.filter(|m| m.get(2).map(|g| g.as_str()) != Some(&m[3]));
    minor.last().map(|m| (m[1].to_string(), m[3].to_string()))
}

/// Qt-built packages that need a rebuild after a Qt minor upgrade (qt6-base 6.11 -> 6.12).
/// Quickshell and AUR Qt plugins (hyprqt6engine) use Qt's private API: until they're rebuilt
/// against the new Qt they can crash, and hyprqt6engine is loaded into every Qt app.
fn qt_check() -> Value {
    let compatible = !run(&["qs", "--private-check-compat"], 10).is_some_and(|d| d.code == Some(1));
    let mut out = json!({"quickshell": compatible, "rebuild": [], "qt": ""});
    let Some((since, qt)) = read(&paths::system("/var/log/pacman.log")).and_then(|log| qt_minor_upgrade(&log)) else { return out };
    out["qt"] = json!(qt);
    let Some(upgraded) = local_seconds(&since) else { return out };
    let foreign = printed(&["pacman", "-Qm"], 20);
    let names: Vec<&str> = foreign.lines().filter_map(|l| l.split_whitespace().next()).collect();
    if names.is_empty() {
        return out;
    }
    let mut rebuild = Vec::new();
    for fields in printed(&[&["pacman", "-Qi"], names.as_slice()].concat(), 30).split("\n\n").map(pacman_fields) {
        let field = |key: &str| fields.get(key).map(String::as_str).unwrap_or("");
        let needs_qt = field("Depends On").split_whitespace().any(|d| d.split('>').next().and_then(|d| d.split('=').next()) == Some("qt6-base"));
        if !needs_qt || field("Name").is_empty() {
            continue;
        }
        let built = run(&["date", "-d", field("Build Date"), "+%s"], 5).filter(|d| d.ok).and_then(|d| if d.out.trim().is_empty() { Some(0) } else { d.out.trim().parse::<i64>().ok() });
        if built.is_some_and(|built| built < upgraded) {
            rebuild.push(field("Name").to_string());
        }
    }
    out["rebuild"] = json!(rebuild);
    out
}

// ------------------------------------------------------------------- about --

fn uname() -> (String, String) {
    // SAFETY: uname fills the struct we own; its fields are NUL-terminated strings.
    unsafe {
        let mut names: libc::utsname = std::mem::zeroed();
        if libc::uname(&mut names) != 0 {
            return (String::new(), String::new());
        }
        let field = |chars: &[libc::c_char]| CStr::from_ptr(chars.as_ptr()).to_string_lossy().into_owned();
        (field(&names.release), field(&names.nodename))
    }
}

fn uptime(seconds: f64) -> String {
    let minutes = (seconds / 60.0).floor() as i64;
    let (hours, minutes) = (minutes / 60, minutes % 60);
    if hours >= 24 {
        format!("{}d {}h {minutes}m", hours / 24, hours % 24)
    } else {
        format!("{hours}h {minutes}m")
    }
}

/// Versions and hardware for the About page.
fn about() -> Value {
    let installed = paths::hyprazur();
    let root = fs::canonicalize(&installed).unwrap_or_else(|_| installed.clone());
    let git = |args: &[&str]| if root.join(".git").exists() { first_line(&[&["git", "-C", &shown(&root)], args].concat()) } else { String::new() };
    // The version is VERSION's; the build says which commit: from git in a checkout, else from
    // the BUILD file install.sh writes. Only v* tags count (core-* are backend downloads).
    let read = |name: &str| fs::read_to_string(root.join(name)).map(|t| t.trim().to_string()).unwrap_or_default();
    let version = read("VERSION");
    let build = Some(git(&["describe", "--tags", "--match", "v[0-9]*", "--always", "--dirty"])).filter(|b| !b.is_empty()).unwrap_or_else(|| read("BUILD"));
    let hyprctl = |args: &[&str]| -> Option<Value> { serde_json::from_str(&run(&[&["hyprctl"], args].concat(), 30)?.out).ok() };
    let (kernel, host) = uname();
    let os_release = fs::read_to_string("/etc/os-release").unwrap_or_default();
    let pretty = os_release.lines().filter_map(|l| l.split_once('=')).rfind(|(key, _)| *key == "PRETTY_NAME");
    let cpuinfo = fs::read_to_string("/proc/cpuinfo").unwrap_or_default();
    let model = cpuinfo.lines().find(|l| l.starts_with("model name")).and_then(|l| l.split_once(':')).map(|(_, model)| model.trim());
    // SAFETY: sysconf only reads a system value.
    let threads = unsafe { libc::sysconf(libc::_SC_NPROCESSORS_ONLN) };
    let meminfo = fs::read_to_string("/proc/meminfo").unwrap_or_default();
    let memory = meminfo.lines().find(|l| l.starts_with("MemTotal")).and_then(|l| l.split_whitespace().nth(1)?.parse::<f64>().ok());
    let nvidia = if sys::which("nvidia-smi").is_some() { first_line(&["nvidia-smi", "--query-gpu=name,driver_version", "--format=csv,noheader"]) } else { String::new() };
    let gpu = match nvidia.split_once(',') {
        _ if nvidia.is_empty() => {
            let cards = printed(&["lspci"], 30);
            let card = cards.lines().find(|l| l.contains(" VGA ") || l.contains("3D controller"));
            card.and_then(|l| l.split_once(": ")).map(|(_, name)| name.to_string()).unwrap_or_default()
        }
        Some((name, driver)) => format!("{} (driver {})", name.trim(), driver.trim()),
        None => format!("{} (driver )", nvidia.trim()),
    };
    let display = |m: &Value| Some(format!("{} {}\u{d7}{}@{}Hz", m.get("name")?.as_str()?, compat::str(m.get("width")?), compat::str(m.get("height")?), compat::round(m.get("refreshRate")?.as_f64()?) as i64));
    let displays = hyprctl(&["monitors", "-j"]).and_then(|mons| mons.as_array()?.iter().map(display).collect::<Option<Vec<String>>>());
    let up = fs::read_to_string("/proc/uptime").ok().and_then(|text| text.split_whitespace().next()?.parse::<f64>().ok());
    json!({
        "mode": if installed.is_symlink() { format!("development (linked to {})", shown(&root).replacen(&shown(&paths::home()), "~", 1)) } else { "installed copy".to_string() },
        "version": if version.is_empty() { "unknown".to_string() } else { version },
        "build": build,
        "updated": git(&["log", "-1", "--format=%cs"]),
        "hyprland": hyprctl(&["version", "-j"]).and_then(|v| v.get("tag").cloned()).unwrap_or(json!("")),
        "quickshell": first_line(&["qs", "--version"]).replace("Quickshell ", "").split(" (").next().unwrap_or(""),
        "kernel": kernel,
        "host": host,
        "os": pretty.map(|(_, name)| name.trim_matches('"')).unwrap_or("Linux"),
        "cpu": model.map(|model| format!("{model} ({threads} threads)")).unwrap_or_default(),
        "memory": memory.map(|kb| format!("{:.0} GB", kb / 1024.0 / 1024.0)).unwrap_or_default(),
        "gpu": gpu,
        "displays": displays.map(|d| d.join(", ")).unwrap_or_default(),
        "uptime": up.map(uptime).unwrap_or_default(),
        "theme": fs::read_to_string(paths::state().join("current/theme.name")).map(|t| t.trim().to_string()).unwrap_or_default(),
    })
}

/// Merge an old ~/.config/hyprazur/shell.json (pre-Settings) into settings.json.
fn import_legacy() -> Res<Value> {
    let legacy = paths::config().join("shell.json");
    if !legacy.exists() {
        return Ok(json!({"ok": true, "changed": []}));
    }
    let stored = fs::read_to_string(&legacy).map_err(|e| format!("{}: {e}", legacy.display()))?;
    let Ok(Value::Object(old)) = serde_json::from_str(if stored.is_empty() { "{}" } else { &stored }) else {
        return Ok(json!({"ok": false, "errors": ["shell.json is not valid JSON; left it alone"]}));
    };
    let schema = load_schema()?;
    let mut old = flatten(&old, &schema, "");
    if let Some(terminal) = old.shift_remove("launcher.terminal") {
        old.insert("apps.terminal".into(), terminal);
    }
    old.retain(|key, _| schema.contains_key(key));
    let result = apply::patch(&old)?;
    if result["ok"] == true {
        fs::rename(&legacy, legacy.with_file_name("shell.json.migrated")).map_err(|e| format!("{}: {e}", legacy.display()))?;
    }
    Ok(result)
}

// ------------------------------------------------------------------- games --

/// Blizzard games inside a Battle.net Wine prefix: folder -> (name, exe pattern inside the folder).
const BLIZZARD: [(&str, &[(&str, &str)]); 12] = [
    ("World of Warcraft", &[("World of Warcraft", "_retail_/Wow.exe"), ("WoW Classic", "_classic_/WowClassic.exe"), ("WoW Classic Era", "_classic_era_/WowClassic.exe")]),
    ("StarCraft II", &[("StarCraft II", "Versions/Base*/SC2_x64.exe")]),
    ("StarCraft", &[("StarCraft: Remastered", "x86_64/StarCraft.exe")]),
    ("Overwatch", &[("Overwatch 2", "_retail_/Overwatch.exe")]),
    ("Diablo IV", &[("Diablo IV", "Diablo IV.exe")]),
    ("Diablo III", &[("Diablo III", "x64/Diablo III64.exe")]),
    ("Diablo II Resurrected", &[("Diablo II: Resurrected", "D2R.exe")]),
    ("Diablo Immortal", &[("Diablo Immortal", "DiabloImmortal.exe")]),
    ("Hearthstone", &[("Hearthstone", "Hearthstone.exe")]),
    ("Heroes of the Storm", &[("Heroes of the Storm", "Versions/Base*/HeroesOfTheStorm_x64.exe")]),
    ("Warcraft III", &[("Warcraft III: Reforged", "_retail_/x86_64/Warcraft III.exe")]),
    ("Call of Duty", &[("Call of Duty", "cod.exe")]),
];
const WINE_FOLDERS: [&str; 11] = [
    "Common Files", "Internet Explorer", "Windows Media Player", "Windows NT", "Windows Mail", "Windows Photo Viewer", "Windows Sidebar",
    "Windows Defender", "Steam", "Battle.net", "Microsoft.NET",
];

/// A path as typed in settings: `~` is your home, doubled and trailing slashes go.
fn typed_path(typed: &str) -> PathBuf {
    let home = shown(&paths::home());
    let expanded = match typed.strip_prefix('~') {
        Some("") => home,
        Some(rest) if rest.starts_with('/') => home.trim_end_matches('/').to_string() + rest,
        _ => typed.to_string(),
    };
    let parts: Vec<&str> = expanded.split('/').filter(|part| !part.is_empty() && *part != ".").collect();
    let root = if expanded.starts_with('/') { "/" } else { "" };
    let path = root.to_string() + &parts.join("/");
    PathBuf::from(if path.is_empty() { ".".to_string() } else { path })
}

/// Escape regex metacharacters only (RE2, which Hyprland uses, rejects escaped spaces).
fn regex_escape(name: &str) -> String {
    let mut out = String::new();
    for c in name.chars() {
        if ".^$*+?()[]{}|\\".contains(c) {
            out.push('\\');
        }
        out.push(c);
    }
    out
}

/// Window class of a game run by Wine: its exe name (Wine may change the case).
fn exe_class(exe: &str) -> String {
    let name = exe.trim_end_matches('/').rsplit('/').next().unwrap_or("");
    format!("(?i:{})", regex_escape(name))
}

/// The values of a key in Steam's .vdf / .acf text.
fn vdf_values(vdf: &str, key: &str) -> Vec<String> {
    let pattern = re(&format!(r#""{}"\s+"((?:[^"\\]|\\.)*)""#, regex::escape(key)));
    pattern.captures_iter(vdf).map(|m| m[1].to_string()).collect()
}

fn steam_roots() -> [PathBuf; 3] {
    let home = paths::home();
    [home.join(".local/share/Steam"), home.join(".steam/steam"), home.join(".var/app/com.valvesoftware.Steam/.local/share/Steam")]
}

fn steam_libraries(extra: &[PathBuf]) -> Vec<PathBuf> {
    let mut libraries = Vec::new();
    for root in steam_roots() {
        let vdf = root.join("steamapps/libraryfolders.vdf");
        if vdf.is_file() {
            libraries.extend(vdf_values(&read(&vdf).unwrap_or_default(), "path").iter().map(|p| typed_path(&p.replace("\\\\", "\\"))));
        }
    }
    libraries.extend(extra.iter().filter(|p| p.join("steamapps").is_dir()).cloned());
    let mut out = Vec::new();
    for real in libraries.iter().filter_map(|library| fs::canonicalize(library).ok()) {
        if !out.contains(&real) && real.join("steamapps").is_dir() {
            out.push(real);
        }
    }
    out
}

fn steam_art(appid: &str) -> String {
    for root in steam_roots() {
        let cache = root.join("appcache/librarycache").join(appid);
        if !cache.is_dir() {
            continue;
        }
        for name in ["header.jpg", "library_header.jpg", "library_600x900.jpg"] {
            let hits = if cache.join(name).is_file() { vec![cache.join(name)] } else { sorted(glob(&cache, &format!("*/{name}"))) };
            if let Some(hit) = hits.first() {
                return shown(hit);
            }
        }
    }
    String::new()
}

fn game(id_name: &str, name: &str, source: &str, folder: &Path) -> Value {
    json!({"id": format!("exe:{}", id_name.to_lowercase()), "name": name, "source": source, "class": exe_class(id_name), "path": shown(folder), "image": ""})
}

/// One game per subfolder: a known Blizzard title, or the folder's main .exe.
fn folder_games(folder: &Path, source: &str, wine: bool) -> Vec<Value> {
    let squeezed = |name: &str| name.to_lowercase().replace(' ', "");
    let mut out = Vec::new();
    for dir in sorted(entries(folder).into_iter().filter(|p| p.is_dir()).collect()) {
        let name = file_name(&dir);
        if let Some((_, titles)) = BLIZZARD.iter().find(|(folder, _)| *folder == name) {
            for (title, pattern) in *titles {
                if let Some(exe) = sorted(glob(&dir, pattern)).last() {
                    out.push(game(&file_name(exe), title, source, &dir));
                }
            }
            continue;
        }
        if wine && WINE_FOLDERS.contains(&name.as_str()) {
            continue;
        }
        // The main program: named like the folder if one is, else the biggest.
        let mut main: Option<((bool, u64), PathBuf)> = None;
        for exe in ["*.exe", "*/*.exe", "*/*/*.exe"].iter().flat_map(|depth| glob(&dir, depth)).filter(|e| !SKIP_EXE.is_match(&file_name(e))) {
            let stem = exe.file_stem().map(|s| s.to_string_lossy().into_owned()).unwrap_or_default();
            let rank = (squeezed(&name).contains(&squeezed(&stem)), exe.metadata().map(|m| m.len()).unwrap_or(0));
            if main.as_ref().is_none_or(|(best, _)| rank > *best) {
                main = Some((rank, exe));
            }
        }
        if let Some((_, exe)) = main {
            out.push(game(&file_name(&exe), &name, source, &dir));
        }
    }
    out
}

/// Known (Blizzard) and other games installed in a Wine prefix's Program Files.
fn wine_games(prefix: &Path, source: &str) -> Vec<Value> {
    let folders = ["drive_c/Program Files (x86)", "drive_c/Program Files"].map(|f| prefix.join(f));
    folders.iter().filter(|f| f.is_dir()).flat_map(|f| folder_games(f, source, true)).collect()
}

/// A Steam library's games (appid, name, install folder), its runtimes and Proton left out.
fn steam_games(library: &Path) -> Vec<(String, String, String)> {
    let mut out = Vec::new();
    for manifest in sorted(entries(&library.join("steamapps")).into_iter().filter(|p| wildcard("appmanifest_*.acf", &file_name(p))).collect()) {
        let acf = read(&manifest).unwrap_or_default();
        let first = |key: &str| vdf_values(&acf, key).into_iter().next().unwrap_or_default();
        let (appid, name, folder) = (first("appid"), first("name"), first("installdir"));
        if !appid.is_empty() && !name.is_empty() && !STEAM_TOOLS.is_match(&name) {
            out.push((appid, name, folder));
        }
    }
    out
}

/// Libraries added in System Settings > Gaming.
fn extra_libraries(eff: &Map<String, Value>) -> Vec<PathBuf> {
    eff.get("gaming.libraries").and_then(Value::as_array).into_iter().flatten().filter_map(Value::as_str).map(typed_path).collect()
}

/// Installed games for System Settings > Gaming: Steam, Lutris, and folders you added.
fn games() -> Res<Value> {
    let schema = load_schema()?;
    let eff = effective_flat(&flatten(&load_user()?, &schema, ""), &schema);
    let extra = extra_libraries(&eff);
    let home = paths::home();
    let (mut found, mut sources) = (Vec::new(), Vec::new());

    let libraries = steam_libraries(&extra);
    for library in &libraries {
        let mut count = 0;
        for (appid, name, folder) in steam_games(library) {
            let common = library.join("steamapps/common");
            let path = if folder.is_empty() { common } else { common.join(typed_path(&folder)) };
            found.push(json!({
                "id": format!("steam:{appid}"), "name": name, "source": "Steam", "class": format!("steam_app_{appid}"), "appid": appid,
                "path": shown(&path), "image": steam_art(&appid),
            }));
            count += 1;
        }
        sources.push(json!({"kind": "steam", "path": shown(library), "games": count}));
    }

    let lutris = home.join(".local/share/lutris");
    if lutris.join("pga.db").is_file() && sys::which("sqlite3").is_some() {
        let database = format!("file:{}?mode=ro", shown(&lutris.join("pga.db")));
        let listing = printed(&["sqlite3", "-json", &database, "select name, slug, runner, directory, configpath from games where installed = 1"], 30);
        let rows: Vec<Value> = serde_json::from_str(listing.trim()).unwrap_or_default();
        for row in &rows {
            let field = |key: &str| row.get(key).map(compat::str).unwrap_or_else(|| "None".into());
            let set = |key: &str| row.get(key).filter(|v| compat::truthy(v));
            let config = lutris.join("games").join(format!("{}.yml", field("configpath")));
            let exe = if config.is_file() { LUTRIS_EXE.captures(&read(&config).unwrap_or_default()).map(|m| m[1].trim().trim_matches(['\'', '"']).to_string()) } else { None };
            let exe = exe.unwrap_or_default();
            let art = [lutris.join("coverart"), lutris.join("banners")].map(|folder| folder.join(format!("{}.jpg", field("slug"))));
            let image = art.iter().find(|a| a.is_file()).map(|a| shown(a)).unwrap_or_default();
            let name = set("name").or(row.get("slug")).cloned().unwrap_or(Value::Null);
            let directory = set("directory").cloned().unwrap_or(json!(""));
            found.push(json!({
                "id": format!("lutris:{}", field("slug")), "name": name, "source": "Lutris",
                "class": if exe.is_empty() { String::new() } else { exe_class(&exe) }, "path": directory, "image": image,
            }));
            if row.get("runner") == Some(&json!("wine")) && compat::truthy(&directory) {
                let source = format!("Lutris \u{b7} {}", set("name").map(compat::str).unwrap_or_default());
                found.extend(wine_games(&typed_path(&compat::str(&directory)), &source));
            }
            sources.push(json!({"kind": "lutris", "path": directory, "games": 1}));
        }
    }

    for folder in &extra {
        if libraries.contains(folder) || folder.join("steamapps").is_dir() {
            continue;
        }
        let items = if folder.join("drive_c").is_dir() { wine_games(folder, "Folder") } else { folder_games(folder, "Folder", false) };
        sources.push(json!({"kind": "folder", "path": shown(folder), "games": items.len(), "missing": !folder.is_dir()}));
        found.extend(items);
    }

    // Window classes you corrected by hand win over the guess.
    let fixes = eff.get("gaming.classes").and_then(Value::as_object).cloned().unwrap_or_default();
    let mut seen = BTreeSet::new();
    let mut unique = Vec::new();
    for mut entry in found {
        let id = compat::str(&entry["id"]);
        if let Some(fix) = fixes.get(&id).filter(|v| compat::truthy(v)) {
            entry["guess"] = entry["class"].take();
            entry["class"] = fix.clone();
        }
        if seen.insert(id) {
            unique.push(entry);
        }
    }
    unique.sort_by_key(|g| compat::str(&g["name"]).to_lowercase());
    Ok(json!({"games": unique, "sources": sources}))
}

// ----------------------------------------------------------------- account --

struct User {
    name: String,
    uid: u32,
    gecos: String,
    home: String,
    shell: String,
    groups: BTreeSet<String>,
}

/// Who is running this, from the system's user database.
fn user() -> Res<User> {
    // SAFETY: the *_r calls write into buffers we own and report their size; every string they
    // hand back is NUL-terminated, points into those buffers, and is copied before they go.
    unsafe {
        let field = |chars: *const libc::c_char| if chars.is_null() { String::new() } else { CStr::from_ptr(chars).to_string_lossy().into_owned() };
        let uid = libc::getuid();
        let mut entry: libc::passwd = std::mem::zeroed();
        let mut buffer = vec![0 as libc::c_char; 1 << 16];
        let mut found = std::ptr::null_mut();
        if libc::getpwuid_r(uid, &mut entry, buffer.as_mut_ptr(), buffer.len(), &mut found) != 0 || found.is_null() {
            return Err(format!("no user account has the id {uid}"));
        }
        let mut count: libc::c_int = 64;
        let mut ids = vec![0 as libc::gid_t; count as usize];
        while libc::getgrouplist(entry.pw_name, entry.pw_gid, ids.as_mut_ptr(), &mut count) < 0 {
            ids.resize(count.max(1) as usize * 2, 0);
            count = ids.len() as libc::c_int;
        }
        let mut groups = BTreeSet::new();
        for id in &ids[..count.max(0) as usize] {
            let mut group: libc::group = std::mem::zeroed();
            let mut names = vec![0 as libc::c_char; 1 << 16];
            let mut found = std::ptr::null_mut();
            if libc::getgrgid_r(*id, &mut group, names.as_mut_ptr(), names.len(), &mut found) == 0 && !found.is_null() {
                groups.insert(field(group.gr_name));
            }
        }
        Ok(User { name: field(entry.pw_name), uid, gecos: field(entry.pw_gecos), home: field(entry.pw_dir), shell: field(entry.pw_shell), groups })
    }
}

fn accounts_path() -> String {
    // SAFETY: getuid only returns a number.
    format!("/org/freedesktop/Accounts/User{}", unsafe { libc::getuid() })
}

fn accounts_get(property: &str) -> String {
    let ask = ["busctl", "--system", "-j", "get-property", "org.freedesktop.Accounts", &accounts_path(), "org.freedesktop.Accounts.User", property];
    let reply: Option<Value> = run(&ask, 5).filter(|d| d.ok).and_then(|d| serde_json::from_str(&d.out).ok());
    reply.and_then(|r| r.get("data").map(compat::str)).unwrap_or_default()
}

/// AccountsService lets you change your own name and picture without a password (polkit: change-own-user-data).
fn accounts_call(method: &str, value: &str) -> bool {
    let call = ["busctl", "--system", "call", "org.freedesktop.Accounts", &accounts_path(), "org.freedesktop.Accounts.User", method, "s", value];
    run(&call, 10).is_some_and(|d| d.ok)
}

fn face() -> PathBuf {
    paths::home().join(".face")
}

/// The name people see: AccountsService's, else the one in the user database.
fn real_name(me: &User) -> String {
    Some(accounts_get("RealName")).filter(|name| !name.is_empty()).unwrap_or_else(|| me.gecos.split(',').next().unwrap_or("").to_string())
}

fn account() -> Res<Value> {
    let me = user()?;
    let icon = accounts_get("IconFile");
    let mut configs = sorted(entries(&paths::system("/etc/sddm.conf.d")).into_iter().filter(|p| p.extension().is_some_and(|e| e == "conf")).collect());
    configs.push(paths::system("/etc/sddm.conf"));
    let autologin = configs.iter().filter_map(|conf| read(conf)).filter_map(|conf| SDDM_USER.captures(&conf).map(|m| m[1].to_string())).next_back();
    let picture = if face().is_file() { shown(&face()) } else { Some(icon).filter(|i| !i.is_empty() && Path::new(i).is_file()).unwrap_or_default() };
    Ok(json!({
        "user": me.name, "uid": me.uid, "realName": real_name(&me), "home": me.home, "shell": me.shell, "picture": picture,
        "admin": me.groups.contains("wheel"), "groups": me.groups, "passwordlessLogin": me.groups.contains("nopasswdlogin"),
        "autologin": autologin.as_deref() == Some(me.name.as_str()),
    }))
}

fn set_account_name(name: &str) -> Value {
    let name = name.trim();
    if name.is_empty() || name.chars().count() > 80 || name.contains([':', '\n', ',']) {
        return json!({"ok": false, "errors": ["A name can't be empty or contain : or ,"]});
    }
    json!({"ok": accounts_call("SetRealName", name), "errors": []})
}

/// The first letters of the first two words of a name, capitals ("" for no words).
fn initials(name: &str) -> String {
    name.split_whitespace().take(2).filter_map(|word| word.chars().next()).collect::<String>().to_uppercase()
}

/// Crop a picture (or draw initials) into a round 512 px ~/.face and register it with AccountsService.
fn set_account_picture(source: &str) -> Res<Value> {
    let (face, icon) = (face(), paths::home().join(".face.icon"));
    let target = format!("PNG:{}", shown(&face));
    if source == "--remove" {
        let _ = fs::remove_file(&face);
        let _ = fs::remove_file(&icon);
        accounts_call("SetIconFile", "");
    } else {
        if sys::which("magick").is_none() {
            return Ok(json!({"ok": false, "errors": ["ImageMagick (magick) is needed to crop the picture"]}));
        }
        let mask = ["(", "-size", "512x512", "xc:black", "-fill", "white", "-draw", "circle 256,256 256,0", ")", "-alpha", "off", "-compose", "CopyOpacity", "-composite"];
        let mut command: Vec<String> = vec!["magick".into()];
        if source == "--initials" {
            let me = user()?;
            let name = Some(real_name(&me)).filter(|n| !n.is_empty()).unwrap_or_else(|| me.name.clone());
            let letters = Some(initials(&name)).filter(|l| !l.is_empty()).unwrap_or_else(|| me.name.chars().take(1).collect::<String>().to_uppercase());
            let colors: Value = fs::read_to_string(paths::state().join("current/theme/colors.json")).ok().and_then(|c| serde_json::from_str(&c).ok()).unwrap_or(Value::Null);
            let color = |key: &str, fallback: &str| colors.get(key).map(compat::str).unwrap_or_else(|| fallback.into());
            let font = first_line(&["fc-match", "-f", "%{file}", "sans:bold"]);
            command.extend(["-size", "512x512"].map(String::from));
            command.push(format!("xc:{}", color("accent", "#7fbbb3")));
            command.extend(["-fill".to_string(), color("darker_background", "#181d20"), "-gravity".into(), "center".into(), "-pointsize".into(), "220".into()]);
            if !font.is_empty() {
                command.extend(["-font".to_string(), font]);
            }
            command.extend(["-annotate".to_string(), "+0+0".into(), letters]);
        } else {
            let picture = typed_path(source);
            if !picture.is_file() {
                return Ok(json!({"ok": false, "errors": [format!("no such picture: {source}")]}));
            }
            // Marks where the picture goes: it is handed over under a plain name (see sys::with_plain_name).
            command.push(String::new());
            command.extend(["-auto-orient", "-resize", "512x512^", "-gravity", "center", "-extent", "512x512"].map(String::from));
        }
        command.extend(mask.map(String::from));
        command.push(target);
        let crop = |command: &[String]| run(&command.iter().map(String::as_str).collect::<Vec<_>>(), 30);
        let done = if source == "--initials" {
            crop(&command)
        } else {
            sys::with_plain_name(&typed_path(source), |picture| {
                let mut command = command.clone();
                command[1] = format!("{}[0]", shown(picture));
                Ok(crop(&command))
            })?
        };
        if !done.as_ref().is_some_and(|d| d.ok) {
            let why = done.map(|d| {
                let said: Vec<char> = d.err.trim().chars().collect();
                format!(": {}", said[said.len().saturating_sub(200)..].iter().collect::<String>())
            });
            return Ok(json!({"ok": false, "errors": [format!("couldn't read that picture{}", why.unwrap_or_default())]}));
        }
        if !icon.exists() {
            std::os::unix::fs::symlink(".face", &icon).map_err(|e| format!("{}: {e}", icon.display()))?;
        }
        accounts_call("SetIconFile", &shown(&face));
    }
    // The lock screen shows the picture.
    let schema = load_schema()?;
    let flat = flatten(&load_user()?, &schema, "");
    {
        let _lock = apply::lock()?;
        apply::apply_domains(&flat, &schema, &["lock".to_string()]);
    }
    Ok(json!({"ok": true, "errors": [], "picture": if face.is_file() { shown(&face) } else { String::new() }}))
}

// ------------------------------------------------------------ game shortcuts --

/// What a launcher URL in an Exec line starts: steam:<appid>, lutris:<id>, lutris-slug:<slug>,
/// epic:<namespace>:<item> or heroic:<app name>.
static GAME_URL: LazyLock<Regex> = LazyLock::new(|| {
    re(r"steam://(?:rungameid|run)/(\d+)|lutris:rungameid/(\d+)|lutris:rungame/([\w.-]+)|com\.epicgames\.launcher://apps/([^:/?\s\x22']+):([^:/?\s\x22']+)|heroic://launch(?:/(?:[a-z]+/)?|\?(?:\S*&)?appName=)([\w-]+)")
});
const GAME_PREFIX: &str = "hyprazur-game-";

fn game_key(exec: &str) -> Option<String> {
    let exec = exec.replace("%3A", ":").replace("%3a", ":");
    let m = GAME_URL.captures(&exec)?;
    let at = |i: usize| m.get(i).map(|g| g.as_str());
    Some(match (at(1), at(2), at(3), at(4), at(6)) {
        (Some(appid), ..) => format!("steam:{appid}"),
        (_, Some(id), ..) => format!("lutris:{id}"),
        (_, _, Some(slug), ..) => format!("lutris-slug:{slug}"),
        (.., Some(namespace), _) => format!("epic:{namespace}:{}", at(5)?),
        (.., Some(app)) => format!("heroic:{app}"),
        _ => return None,
    })
}

/// A desktop entry's [Desktop Entry] value for `key` (later groups are actions).
fn entry_value(content: &str, key: &str) -> Option<String> {
    let mut main = false;
    for line in content.lines() {
        if line.starts_with('[') {
            main = line.trim() == "[Desktop Entry]";
        } else if let Some(value) = line.strip_prefix(key).and_then(|rest| rest.trim_start().strip_prefix('=')).filter(|_| main) {
            return Some(value.trim().to_string());
        }
    }
    None
}

/// Folders the launcher reads entries from: $XDG_DATA_HOME and $XDG_DATA_DIRS's applications/.
fn application_dirs() -> Vec<PathBuf> {
    let home = paths::home();
    let data_home = std::env::var("XDG_DATA_HOME").ok().filter(|d| !d.is_empty()).map(PathBuf::from).unwrap_or_else(|| home.join(".local/share"));
    let data_dirs = std::env::var("XDG_DATA_DIRS").ok().filter(|d| !d.is_empty()).unwrap_or_else(|| "/usr/local/share:/usr/share".into());
    let mut dirs = vec![data_home.join("applications")];
    dirs.extend(data_dirs.split(':').filter(|d| !d.is_empty()).map(|d| PathBuf::from(d).join("applications")));
    dirs.extend([home.join(".local/share/flatpak/exports/share/applications"), PathBuf::from("/var/lib/flatpak/exports/share/applications")]);
    dirs.dedup();
    dirs
}

/// The desktop entries in a folder and the folders below it.
fn desktop_files(dir: &Path, depth: u8) -> Vec<PathBuf> {
    let mut out = Vec::new();
    for path in entries(dir) {
        if path.is_dir() && depth > 0 {
            out.extend(desktop_files(&path, depth - 1));
        } else if file_name(&path).ends_with(".desktop") {
            out.push(path);
        }
    }
    out
}

/// The desktop folder (XDG_DESKTOP_DIR from user-dirs.dirs, else ~/Desktop).
fn desktop_dir() -> PathBuf {
    let home = paths::home();
    let dirs = read(&home.join(".config/user-dirs.dirs")).unwrap_or_default();
    dirs.lines()
        .find_map(|line| line.trim().strip_prefix("XDG_DESKTOP_DIR="))
        .map(|value| value.trim_matches('"').replace("$HOME", &shown(&home)))
        .map(PathBuf::from)
        .unwrap_or_else(|| home.join("Desktop"))
}

/// An icon name the icon theme has (as Steam and Lutris install them), else a picture of the game.
fn theme_icon(name: &str, fallback: String) -> String {
    let home = paths::home();
    let themes = [home.join(".local/share/icons/hicolor"), PathBuf::from("/usr/share/icons/hicolor")];
    let found = themes.iter().any(|t| entries(t).iter().any(|size| ["png", "svg"].iter().any(|ext| size.join(format!("apps/{name}.{ext}")).is_file())));
    if found { name.to_string() } else { fallback }
}

fn shortcut(name: &str, exec: &str, icon: &str, key: &str) -> String {
    use crate::webapps::desktop_escape;
    let lines = [
        "[Desktop Entry]".to_string(),
        "Type=Application".into(),
        format!("Name={}", desktop_escape(name)),
        format!("Exec={exec}"),
        format!("Icon={}", desktop_escape(icon)),
        "Terminal=false".into(),
        "Categories=Game;".into(),
        format!("X-HyprAzur-Game={key}"),
    ];
    lines.join("\n") + "\n"
}

/// A copy of a Desktop shortcut for the launcher, marked as ours.
fn mirrored(content: &str, key: &str) -> String {
    let mut out = String::new();
    for line in content.lines() {
        if line.starts_with("X-HyprAzur-Game") {
            continue;
        }
        out.push_str(line);
        out.push('\n');
        if line.trim() == "[Desktop Entry]" {
            out.push_str(&format!("X-HyprAzur-Game={key}\n"));
        }
    }
    out
}

/// Installed games the app launcher can't start because their store made no menu entry:
/// Steam and Lutris games get one, and Epic / Heroic shortcuts that only went on the Desktop are
/// copied. Entries made here are hyprazur-game-*.desktop, removed once the game is gone or has
/// an entry of its own.
fn game_shortcuts() -> Res<Value> {
    let home = paths::home();
    let apps = home.join(".local/share/applications");
    let ours = |path: &Path| path.parent() == Some(apps.as_path()) && file_name(path).starts_with(GAME_PREFIX);

    // Games something else already puts in the launcher.
    let mut covered = BTreeSet::new();
    for file in application_dirs().iter().flat_map(|d| desktop_files(d, 2)).filter(|f| !ours(f)) {
        if let Some(key) = read(&file).and_then(|c| entry_value(&c, "Exec")).and_then(|e| game_key(&e)) {
            covered.insert(key);
        }
    }

    // file name -> content of each entry this run wants.
    let mut wanted: BTreeMap<String, String> = BTreeMap::new();
    let schema = load_schema()?;
    let eff = effective_flat(&flatten(&load_user()?, &schema, ""), &schema);
    let steam = if sys::which("steam").is_some() { "steam".to_string() } else { "flatpak run com.valvesoftware.Steam".to_string() };
    for library in steam_libraries(&extra_libraries(&eff)) {
        for (appid, name, _) in steam_games(&library) {
            let key = format!("steam:{appid}");
            if !covered.contains(&key) {
                let icon = theme_icon(&format!("steam_icon_{appid}"), steam_art(&appid));
                wanted.insert(format!("{GAME_PREFIX}steam-{appid}.desktop"), shortcut(&name, &format!("{steam} steam://rungameid/{appid}"), &icon, &key));
            }
        }
    }

    let lutris = home.join(".local/share/lutris");
    if lutris.join("pga.db").is_file() && sys::which("sqlite3").is_some() {
        let database = format!("file:{}?mode=ro", shown(&lutris.join("pga.db")));
        let listing = printed(&["sqlite3", "-json", &database, "select id, name, slug from games where installed = 1"], 30);
        let rows: Vec<Value> = serde_json::from_str(listing.trim()).unwrap_or_default();
        for row in &rows {
            let (id, slug) = (row.get("id").map(compat::str).unwrap_or_default(), text(row, "slug").to_string());
            let key = format!("lutris:{id}");
            if id.is_empty() || covered.contains(&key) || covered.contains(&format!("lutris-slug:{slug}")) {
                continue;
            }
            let art = [lutris.join("coverart"), lutris.join("banners")].map(|folder| folder.join(format!("{slug}.jpg")));
            let picture = art.iter().find(|a| a.is_file()).map(|a| shown(a)).unwrap_or_else(|| "lutris".into());
            let name = Some(text(row, "name")).filter(|n| !n.is_empty()).unwrap_or(&slug);
            let exec = format!("env LUTRIS_SKIP_INIT=1 lutris lutris:rungameid/{id}");
            wanted.insert(format!("{GAME_PREFIX}lutris-{id}.desktop"), shortcut(name, &exec, &theme_icon(&format!("lutris_{slug}"), picture), &key));
        }
    }

    // Epic and Heroic say what's installed only on the Desktop.
    for file in desktop_files(&desktop_dir(), 0) {
        let Some(content) = read(&file) else { continue };
        let Some(key) = entry_value(&content, "Exec").and_then(|e| game_key(&e)) else { continue };
        if key.starts_with("steam:") || key.starts_with("lutris") || covered.contains(&key) {
            continue;
        }
        let slug: String = key.to_lowercase().chars().map(|c| if c.is_ascii_alphanumeric() { c } else { '-' }).collect();
        wanted.insert(format!("{GAME_PREFIX}{slug}.desktop"), mirrored(&content, &key));
    }

    let (mut added, mut removed) = (Vec::new(), Vec::new());
    for stale in entries(&apps).into_iter().filter(|p| ours(p) && file_name(p).ends_with(".desktop") && !wanted.contains_key(&file_name(p))) {
        if fs::remove_file(&stale).is_ok() {
            removed.push(file_name(&stale));
        }
    }
    for (name, content) in &wanted {
        if sys::write_if_changed(&apps.join(name), content)? {
            added.push(name.clone());
        }
    }
    if !added.is_empty() || !removed.is_empty() {
        printed(&["update-desktop-database", &shown(&apps)], 10);
    }
    Ok(json!({"ok": true, "entries": wanted.keys().collect::<Vec<_>>(), "written": added, "removed": removed}))
}

// ---------------------------------------------------------------- commands --

/// The pages' commands. None: not one of them (or not called the way it needs).
pub fn command(name: &str, args: &[String]) -> Option<Res<Value>> {
    Some(match (name, args) {
        ("xkb", _) => Ok(xkb_lists()),
        ("hypr-options", _) => Ok(hypr_option_list()),
        ("displays-import", _) => displays_import(),
        ("default-apps", _) => Ok(default_apps()),
        ("set-default", [role, app]) => Ok(set_default_app(role, app)),
        ("terminals", _) => terminals(),
        ("software", _) => Ok(software()),
        ("updates", _) => Ok(updates()),
        ("pkg-info", names) => Ok(package_info(names)),
        ("pkg-search", words) => Ok(pkg_search(words)),
        ("account", _) => account(),
        ("account-name", [_, ..]) => Ok(set_account_name(&args.join(" "))),
        ("account-picture", [source, ..]) => set_account_picture(source),
        ("games", _) => games(),
        ("game-shortcuts", _) => game_shortcuts(),
        ("about", _) => Ok(about()),
        ("qt-check", _) => Ok(qt_check()),
        ("import-legacy", _) => import_legacy(),
        _ => return None,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn game_launch_urls_are_recognized() {
        let key = |exec: &str| game_key(exec);
        assert_eq!(key("steam steam://rungameid/1142710").as_deref(), Some("steam:1142710"));
        assert_eq!(key("xdg-open steam://run/730").as_deref(), Some("steam:730"));
        assert_eq!(key("env LUTRIS_SKIP_INIT=1 lutris lutris:rungameid/12").as_deref(), Some("lutris:12"));
        assert_eq!(key("lutris lutris:rungame/battlenet").as_deref(), Some("lutris-slug:battlenet"));
        let epic = r#""/x/Epic.AppImage" "com.epicgames.launcher://apps/fn:4fe75bbc:Fortnite?action=launch""#;
        assert_eq!(key(epic).as_deref(), Some("epic:fn:4fe75bbc"));
        assert_eq!(key("start com.epicgames.launcher://apps/fn%3A4fe75bbc%3AFortnite?action=launch").as_deref(), Some("epic:fn:4fe75bbc"));
        assert_eq!(key("xdg-open heroic://launch/legendary/Quail").as_deref(), Some("heroic:Quail"));
        assert_eq!(key("xdg-open heroic://launch?appName=Quail&runner=legendary").as_deref(), Some("heroic:Quail"));
        assert_eq!(key("firefox %u"), None);
    }

    #[test]
    fn desktop_shortcuts_are_copied_marked() {
        let entry = "[Desktop Entry]\nName=Fortnite\nExec=x\n\n[Desktop Action Stop]\nExec=y\n";
        assert_eq!(entry_value(entry, "Exec").as_deref(), Some("x"));
        assert_eq!(mirrored(entry, "epic:fn:1"), "[Desktop Entry]\nX-HyprAzur-Game=epic:fn:1\nName=Fortnite\nExec=x\n\n[Desktop Action Stop]\nExec=y\n");
    }

    #[test]
    fn names_match_patterns() {
        assert!(wildcard("appmanifest_*.acf", "appmanifest_730.acf"));
        assert!(!wildcard("appmanifest_*.acf", "appmanifest_730.acf.tmp"));
        assert!(wildcard("*.exe", ".exe") && wildcard("*", "anything") && wildcard("Base*", "Base"));
        assert!(wildcard("a*b*c", "a-b-b-c") && !wildcard("a*b*c", "a-c") && !wildcard("ab*b", "ab"));
        assert!(wildcard("plain", "plain") && !wildcard("plain", "plainer"));
    }

    #[test]
    fn keyboard_rules_are_read() {
        let rules = "! model\n  pc105  Generic 105-key PC\n\n! layout\n  us              English (US)\n  es   Spanish\n  al Albanian\n\n! variant\n  intl            us: English (US, intl.)\n  odd   us: \n  nodeadkeys es: Spanish (no dead keys)\n  x zz: Unknown\n\n! option\n  grp   Switching to another layout\n  grp:alt_shift_toggle Alt+Shift\n";
        assert_eq!(
            xkb_parse(rules),
            json!({
                "layouts": [
                    {"name": "al", "desc": "Albanian", "variants": []},
                    {"name": "us", "desc": "English (US)", "variants": [{"name": "intl", "desc": "English (US, intl.)"}]},
                    {"name": "es", "desc": "Spanish", "variants": [{"name": "nodeadkeys", "desc": "Spanish (no dead keys)"}]}
                ],
                "options": [{"name": "grp:alt_shift_toggle", "desc": "Alt+Shift"}]
            })
        );
    }

    #[test]
    fn hyprland_options_get_their_type_and_choices() {
        let stubs = "---@field ['misc.vrr'] integer|boolean\n---@field ['general.layout'] string\n---@field ['decoration.blur.enabled'] boolean\n---@field ['decoration.dim_strength'] number\n---@field ['general.gaps_in'] string|integer|HL.Gaps\n";
        let descriptions = [json!({"name": "misc:vrr", "description": "VRR", "default": 0, "min": 0, "max": 3, "map": [{"off": 0}, {"on": 1}]})];
        let rows = hypr_option_rows(stubs, &descriptions, |names| {
            assert_eq!(names.len(), 5);
            Map::from_iter([("general.layout".to_string(), json!("dwindle"))])
        });
        let names: Vec<(&str, &str)> = rows.iter().map(|r| (text(r, "name"), text(r, "type"))).collect();
        assert_eq!(names, [("decoration.blur.enabled", "bool"), ("decoration.dim_strength", "float"), ("general.layout", "string"), ("misc.vrr", "int")]);
        assert_eq!(rows[2]["value"], "dwindle");
        assert_eq!(rows[3], json!({"name": "misc.vrr", "description": "VRR", "type": "int", "default": 0, "min": 0, "max": 3,
                                   "map": [{"label": "off", "value": 0}, {"label": "on", "value": 1}], "value": null}));
    }

    #[test]
    fn the_current_layout_becomes_settings() {
        let monitors = [
            json!({"name": "DP-1", "description": "Dell", "width": 2560, "height": 1440, "refreshRate": 143.99899, "x": 0, "y": 0, "scale": 1.25,
                   "transform": 1, "disabled": false, "currentFormat": "XRGB2101010", "colorManagementPreset": "hdr"}),
            json!({"name": "eDP-1", "width": 1920, "height": 1080, "refreshRate": 60.0, "x": 2560, "y": -200, "disabled": true}),
        ];
        let rules = [
            json!({"workspaceString": "1", "monitor": "DP-1", "default": true}),
            json!({"workspaceString": "special:x", "monitor": "DP-1"}),
            json!({"workspaceString": "2", "monitor": ""}),
        ];
        let settings = layout_settings(&monitors, &rules).unwrap();
        assert_eq!(
            settings["displays.monitors"],
            json!([
                {"name": "DP-1", "description": "Dell", "mode": "2560x1440@144", "position": "0x0", "scale": 1.25, "transform": 1, "enabled": true, "bitdepth": 10, "hdr": true},
                {"name": "eDP-1", "description": "", "mode": "1920x1080@60", "position": "2560x-200", "scale": 1, "transform": 0, "enabled": false, "bitdepth": 8, "hdr": false}
            ])
        );
        assert_eq!(settings["displays.workspaces"], json!([{"workspace": "1", "monitor": "DP-1", "default": true, "persistent": false}]));
        assert!(layout_settings(&[json!({"name": "X"})], &[]).is_err());
    }

    #[test]
    fn update_and_package_listings_are_read() {
        assert_eq!(
            parse_update_lines("  linux 6.1-1 -> 6.2-1\nnot an update\nfoo  1 ->  2 extra\n", "repo"),
            [json!({"name": "linux", "old": "6.1-1", "new": "6.2-1", "source": "repo"}), json!({"name": "foo", "old": "1", "new": "2", "source": "repo"})]
        );
        let fields = pacman_fields("Name            : kitty\nVersion         : 0.40-1\nDescription     : A terminal: fast\nGroups          :\nDepends On      : qt6-base>=6.8  foo");
        assert_eq!(fields["Name"], "kitty");
        assert_eq!(fields["Description"], "A terminal: fast");
        assert!(!fields.contains_key("Groups"));
    }

    #[test]
    fn qt_upgrades_are_found_in_the_log() {
        let log = "[2026-01-01T10:00:00+0000] [ALPM] installed qt6-base (6.10.1-1)\n[2026-03-01T10:00:00+0000] [ALPM] upgraded qt6-base (6.10.1-1 -> 6.11.0-1)\n[2026-04-01T10:00:00+0000] [ALPM] upgraded qt6-base (6.11.0-1 -> 6.11.2-1)\n[2026-05-01T10:00:00+0000] [ALPM] upgraded qt6-wayland (6.11.0-1 -> 6.12.0-1)\n";
        assert_eq!(qt_minor_upgrade(log), Some(("2026-03-01T10:00:00+0000".into(), "6.11".into())));
        assert_eq!(qt_minor_upgrade("nothing"), None);
        assert!(local_seconds("2026-03-01T10:00:00+0000").is_some());
        assert_eq!(local_seconds("2026-13-01T10:00:00"), None);
        assert_eq!(local_seconds("yesterday"), None);
    }

    #[test]
    fn game_names_and_paths_are_cleaned() {
        assert_eq!(exe_class("/games/Path of Exile/PathOfExile_x64.exe"), "(?i:PathOfExile_x64\\.exe)");
        assert_eq!(exe_class("Game (v2) [x].exe"), "(?i:Game \\(v2\\) \\[x\\]\\.exe)");
        assert_eq!(vdf_values("\"path\"\t\t\"/mnt/games\"\n\"name\"  \"A \\\"quoted\\\" game\"\n\"path\" \"D:\\\\Steam\"", "path"), ["/mnt/games", "D:\\\\Steam"]);
        assert_eq!(typed_path("/mnt//games/./steam/"), PathBuf::from("/mnt/games/steam"));
        assert_eq!(typed_path("games/"), PathBuf::from("games"));
        assert_eq!(typed_path(""), PathBuf::from("."));
        assert_eq!(uptime(59.0), "0h 0m");
        assert_eq!(uptime(3660.5), "1h 1m");
        assert_eq!(uptime(90000.0 + 86400.0), "2d 1h 0m");
        assert_eq!(initials("ada  lovelace king"), "AL");
        assert_eq!(initials("  "), "");
    }
}
