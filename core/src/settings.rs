//! System Settings: reading them (get, effective, check, list) and the command line.
//! generate.rs writes the files, apply.rs changes and applies settings, pages.rs answers
//! what the Settings window's pages ask (software, games, your account...).

use crate::{paths, compat, Res};
use regex::Regex;
use serde_json::{Map, Value};
use std::fs;
use std::sync::LazyLock;

const USAGE: &str = r#"Usage:
  hyprazur settings get [key]                 effective value(s) as JSON
  hyprazur settings effective [key ...]       {key: {value, set}} for the UI (all keys if none given)
  hyprazur settings patch '<json>'            {"dotted.key": value | null}; null resets to default
  hyprazur settings set <key> <json-value>
  hyprazur settings reset <key> | --all
  hyprazur settings apply [domain ...|--all]  regenerate + reload (default --all)
  hyprazur settings check                     keys your own ~/.config/hypr files override
  hyprazur settings list cursors|icons        installed cursor / icon themes (JSON)
  hyprazur settings revert | confirm          undo / keep the last risky change (displays)
  hyprazur settings displays-import           manage the current monitor layout from Settings
  hyprazur settings xkb | hypr-options        keyboard layouts/options; every Hyprland option
  hyprazur settings default-apps | set-default <role> <app.desktop> | terminals
  hyprazur settings software | updates | pkg-search <words> | pkg-info <names>   Software page data
  hyprazur settings about                     versions and hardware (About page)
  hyprazur settings qt-check                  packages that need a rebuild after a Qt upgrade
  hyprazur settings games                     installed games: Steam, Lutris, added folders (Gaming page)
  hyprazur settings game-shortcuts            launcher entries for installed games their store left out
  hyprazur settings account | account-name <name> | account-picture <file|--initials|--remove>   Your Account page
  hyprazur settings import-legacy             merge an old shell.json into settings.json

Prints a JSON result: {ok, changed, domains, reloads, warnings, errors, relogin, restartShell}."#;

static METRIC: LazyLock<Regex> = LazyLock::new(|| Regex::new(r"^[a-z_]+$").unwrap());

/// Every known setting: the "keys" of default/settings/schema.json.
pub fn load_schema() -> Res<Map<String, Value>> {
    let path = paths::schema_file();
    let text = fs::read_to_string(&path).map_err(|e| format!("{}: {e}", path.display()))?;
    let mut doc: Value = serde_json::from_str(&text).map_err(|e| format!("{}: {e}", path.display()))?;
    match doc.get_mut("keys").map(Value::take) {
        Some(Value::Object(keys)) => Ok(keys),
        _ => Err(format!("{}: no \"keys\"", path.display())),
    }
}

/// The nested settings.json (empty if missing). Invalid JSON is an error: never clobber it.
pub fn load_user() -> Res<Map<String, Value>> {
    let path = paths::settings_file();
    if !path.exists() {
        return Ok(Map::new());
    }
    let text = fs::read_to_string(&path).map_err(|e| format!("{}: {e}", path.display()))?;
    if text.is_empty() {
        return Ok(Map::new());
    }
    match serde_json::from_str(&text).map_err(|e| format!("{}: {e}", path.display()))? {
        Value::Object(map) => Ok(map),
        _ => Err(format!("{} must contain a JSON object", path.display())),
    }
}

/// Nested settings -> {dotted.key: value}. Schema keys are leaves even if their value is an object.
pub fn flatten(nested: &Map<String, Value>, schema: &Map<String, Value>, prefix: &str) -> Map<String, Value> {
    let mut flat = Map::new();
    for (key, value) in nested {
        if key == "version" {
            continue;
        }
        let path = format!("{prefix}{key}");
        match value {
            Value::Object(inner) if !schema.contains_key(&path) => {
                flat.extend(flatten(inner, schema, &format!("{path}.")));
            }
            _ => {
                flat.insert(path, value.clone());
            }
        }
    }
    flat
}

/// User values over schema defaults (Hyprland-backed keys without a default are left out).
pub fn effective_flat(flat: &Map<String, Value>, schema: &Map<String, Value>) -> Map<String, Value> {
    let mut out = Map::new();
    for (key, spec) in schema {
        if let Some(default) = spec.get("default") {
            out.insert(key.clone(), default.clone());
        }
    }
    for (key, value) in flat {
        out.insert(key.clone(), value.clone());
    }
    out
}

/// Extra template tokens for the theme renderer (fonts, icons, accent override).
/// `None` when settings can't be read: templates then render with their defaults.
pub fn theme_tokens() -> Option<Map<String, Value>> {
    let schema = load_schema().ok()?;
    let flat = load_user().map(|user| flatten(&user, &schema, "")).unwrap_or_default();
    let eff = effective_flat(&flat, &schema);
    let or_empty = |key: &str| eff.get(key).filter(|v| compat::truthy(v)).cloned();

    let mut tokens = Map::new();
    tokens.insert("font_ui".into(), eff.get("appearance.fonts.ui")?.clone());
    tokens.insert("font_ui_size".into(), compat::str(eff.get("appearance.fonts.uiSize")?).into());
    tokens.insert("font_mono".into(), eff.get("appearance.fonts.mono")?.clone());
    tokens.insert("font_mono_size".into(), compat::str(eff.get("appearance.fonts.monoSize")?).into());
    tokens.insert("accent_override".into(), or_empty("appearance.accent").unwrap_or_else(|| "".into()));
    if let Some(icon) = or_empty("appearance.iconTheme") {
        if icon != "auto" {
            tokens.insert("icon_theme_override".into(), icon);
        }
    }
    let alpha = match eff.get("gaming.mangohud.alpha")? {
        Value::Number(n) => compat::g(n.as_f64()?),
        Value::Bool(b) => (*b as u8).to_string(),
        _ => return None,
    };
    let metrics: Vec<&str> = match eff.get("gaming.mangohud.metrics")? {
        Value::Array(items) => items.iter().map(Value::as_str).collect::<Option<_>>()?,
        _ => return None,
    };
    let metrics: Vec<&str> = metrics.into_iter().filter(|m| METRIC.is_match(m)).collect();
    let fps = eff.get("gaming.mangohud.fpsLimit")?;
    tokens.insert("mangohud_position".into(), eff.get("gaming.mangohud.position")?.clone());
    tokens.insert("mangohud_font_size".into(), compat::str(eff.get("gaming.mangohud.fontSize")?).into());
    tokens.insert("mangohud_alpha".into(), alpha.into());
    tokens.insert("mangohud_toggle".into(), eff.get("gaming.mangohud.toggleKey")?.clone());
    tokens.insert("mangohud_metrics".into(), metrics.join("\n").into());
    let limit = if compat::truthy(fps) { format!("fps_limit={}", compat::str(fps)) } else { String::new() };
    tokens.insert("mangohud_fps_limit".into(), limit.into());
    Some(tokens)
}

// ---------------------------------------------------------------- Hyprland --

/// Hyprland's control socket, when this runs inside a Hyprland session.
pub fn hypr_socket() -> Option<std::path::PathBuf> {
    let var = |name: &str| std::env::var_os(name).filter(|v| !v.is_empty());
    let path = std::path::PathBuf::from(var("XDG_RUNTIME_DIR")?).join("hypr").join(var("HYPRLAND_INSTANCE_SIGNATURE")?).join(".socket.sock");
    path.exists().then_some(path)
}

/// Hyprland's event socket (socket2): one line per event, such as "configreloaded>>".
pub fn hypr_events() -> Option<std::os::unix::net::UnixStream> {
    let socket = hypr_socket()?.with_file_name(".socket2.sock");
    std::os::unix::net::UnixStream::connect(socket).ok()
}

/// Send Hyprland one request and return its reply (None outside Hyprland or on any failure).
pub fn hypr_request(command: &str) -> Option<String> {
    use std::io::{Read, Write};
    let timeout = Some(std::time::Duration::from_secs(2));
    let mut socket = std::os::unix::net::UnixStream::connect(hypr_socket()?).ok()?;
    socket.set_read_timeout(timeout).ok()?;
    socket.set_write_timeout(timeout).ok()?;
    socket.write_all(command.as_bytes()).ok()?;
    let mut reply = Vec::new();
    socket.read_to_end(&mut reply).ok()?;
    Some(String::from_utf8_lossy(&reply).into_owned())
}

/// The values in Hyprland's reply to a batch of `j/getoption` requests, by option name.
fn parse_options(options: &[String], reply: &str) -> Map<String, Value> {
    let mut out = Map::new();
    for (option, part) in options.iter().zip(reply.split("\n\n\n")) {
        let Ok(Value::Object(data)) = serde_json::from_str::<Value>(part) else { continue };
        for kind in ["int", "float", "bool", "str", "css", "vec2", "custom"] {
            let Some(value) = data.get(kind) else { continue };
            let value = match (kind, value) {
                // "5 5 5 5" (one number for every side) is 5.
                ("css", Value::String(text)) => {
                    let mut nums = text.split_whitespace();
                    let first = nums.next();
                    match first.and_then(|n| n.parse::<i64>().ok()) {
                        Some(n) if nums.all(|other| Some(other) == first) => Value::from(n),
                        _ => value.clone(),
                    }
                }
                ("float", Value::Number(n)) if n.is_f64() => {
                    Value::from(format!("{:.4}", n.as_f64().unwrap_or(0.0)).parse::<f64>().unwrap_or(0.0))
                }
                _ => value.clone(),
            };
            out.insert(option.clone(), value);
            break;
        }
    }
    out
}

/// Live values of Hyprland options (dotted names), in one batched socket request.
pub fn hypr_options(options: &[String]) -> Map<String, Value> {
    if options.is_empty() {
        return Map::new();
    }
    let requests: Vec<String> = options.iter().map(|o| format!("j/getoption {}", o.replace('.', ":"))).collect();
    match hypr_request(&format!("[[BATCH]]{}", requests.join(";"))) {
        Some(reply) => parse_options(options, &reply),
        None => Map::new(),
    }
}

// ------------------------------------------------------------------ reading --

/// The Hyprland option a setting stands for, if it has one.
fn hypr_name(schema: &Map<String, Value>, key: &str) -> Option<String> {
    schema.get(key)?.get("hypr").map(compat::str)
}

/// {key: {value, set}} for the UI: what you set, else what Hyprland runs, else the default.
pub fn effective(keys: &[String]) -> Res<Map<String, Value>> {
    let schema = load_schema()?;
    let flat = flatten(&load_user()?, &schema, "");
    let all: Vec<String>;
    let keys = if keys.is_empty() {
        all = schema.keys().cloned().collect();
        &all
    } else {
        keys
    };
    let ask: Vec<String> = keys.iter().filter(|k| !flat.contains_key(*k)).filter_map(|k| hypr_name(&schema, k)).collect();
    let live = hypr_options(&ask);
    let mut out = Map::new();
    for key in keys {
        let Some(spec) = schema.get(key) else { continue };
        let (value, set) = match (flat.get(key), hypr_name(&schema, key)) {
            (Some(value), _) => (value.clone(), true),
            (None, Some(option)) => (live.get(&option).cloned().unwrap_or(Value::Null), false),
            (None, None) => (spec.get("default").cloned().unwrap_or(Value::Null), false),
        };
        out.insert(key.clone(), serde_json::json!({"value": value, "set": set}));
    }
    Ok(out)
}

/// A JSON value as a number, the way Python compares them (true is 1).
pub fn number(v: &Value) -> Option<f64> {
    match v {
        Value::Bool(b) => Some(f64::from(u8::from(*b))),
        Value::Number(n) => n.as_f64(),
        _ => None,
    }
}

/// `a == b` as Python compares JSON values: 1 equals 1.0.
pub fn same(a: &Value, b: &Value) -> bool {
    match (number(a), number(b)) {
        (Some(x), Some(y)) => x == y,
        (None, None) => match (a, b) {
            (Value::Array(x), Value::Array(y)) => x.len() == y.len() && x.iter().zip(y).all(|(p, q)| same(p, q)),
            (Value::Object(x), Value::Object(y)) => x.len() == y.len() && x.iter().all(|(k, p)| y.get(k).is_some_and(|q| same(p, q))),
            _ => a == b,
        },
        _ => false,
    }
}

/// Which of your own Hyprland files sets this option ("" if none does).
fn overriding_file(leaf: &str, files: &[std::path::PathBuf]) -> String {
    let Ok(assignment) = Regex::new(&format!(r"\b{}\s*=", regex::escape(leaf))) else { return String::new() };
    for path in files {
        let Ok(bytes) = fs::read(path) else { continue };
        let text = String::from_utf8_lossy(&bytes);
        // Lua comments ("-- ...") don't count.
        if text.lines().any(|line| assignment.is_match(line.split("--").next().unwrap_or(""))) {
            return path.to_string_lossy().into_owned();
        }
    }
    String::new()
}

/// Keys whose stored value differs from what Hyprland runs: a later file overrides them.
pub fn check() -> Res<Map<String, Value>> {
    let schema = load_schema()?;
    let flat = flatten(&load_user()?, &schema, "");
    let keys: Vec<(&String, String)> = flat.keys().filter_map(|k| Some((k, hypr_name(&schema, k)?))).collect();
    let live = hypr_options(&keys.iter().map(|(_, option)| option.clone()).collect::<Vec<_>>());
    let no_gaps = paths::state().join("toggles/no-gaps").exists();
    let mut user_files: Vec<std::path::PathBuf> = fs::read_dir(paths::home().join(".config/hypr"))
        .into_iter()
        .flatten()
        .flatten()
        .map(|e| e.path())
        .filter(|p| p.extension().is_some_and(|e| e == "lua"))
        .collect();
    user_files.sort();
    let mut out = Map::new();
    for (key, option) in keys {
        let (Some(running), Some(stored)) = (live.get(&option), flat.get(key)) else { continue };
        if same(running, stored) {
            continue;
        }
        // 0.9 stored and 0.9000001 running are the same setting.
        let close = number(running).zip(stored.as_f64()).is_some_and(|(r, s)| (r - s).abs() < 1e-3);
        if stored.as_number().is_some_and(|n| n.is_f64()) && close {
            continue;
        }
        let leaf = option.rsplit('.').next().unwrap_or("");
        let source = if no_gaps && matches!(leaf, "gaps_in" | "gaps_out" | "border_size" | "rounding") {
            "toggle:gaps".to_string()
        } else {
            overriding_file(leaf, &user_files)
        };
        out.insert(key.clone(), serde_json::json!({"live": running, "source": source}));
    }
    let text = compat::dumps(&Value::Object(out.clone()), Some(2)) + "\n";
    crate::sys::write_if_changed(&paths::settings_out().join("overrides.json"), &text)?;
    Ok(out)
}

/// Installed cursor or icon themes, by name.
fn theme_dirs(kind: &str) -> Vec<String> {
    let home = paths::home();
    let roots = [home.join(".local/share/icons"), home.join(".icons"), std::path::PathBuf::from("/usr/share/icons")];
    let mut names = std::collections::BTreeSet::new();
    for dir in roots.iter().flat_map(|root| fs::read_dir(root).into_iter().flatten().flatten()).map(|e| e.path()) {
        let Some(name) = dir.file_name().and_then(|n| n.to_str()).map(str::to_string) else { continue };
        if !dir.is_dir() {
            continue;
        }
        let has_cursors = dir.join("cursors").is_dir();
        let wanted = match kind {
            "cursors" => has_cursors,
            _ => dir.join("index.theme").is_file() && !has_cursors && !matches!(name.as_str(), "default" | "hicolor" | "locolor"),
        };
        if wanted {
            names.insert(name);
        }
    }
    let mut names: Vec<String> = names.into_iter().collect();
    names.sort_by_key(|n| n.to_lowercase());
    names
}

/// {domain: the text it would write} for the given domains (all of them if none): what
/// `apply` writes, without writing or reloading anything.
fn generated(domains: &[String]) -> Res<Map<String, Value>> {
    let schema = load_schema()?;
    let flat = flatten(&load_user()?, &schema, "");
    let all: Vec<String> = crate::generate::DOMAINS.map(String::from).to_vec();
    let domains = if domains.is_empty() { &all } else { domains };
    domains.iter().map(|d| Ok((d.clone(), crate::generate::generate(d, &flat, &schema)?))).collect()
}

// --------------------------------------------------------------------- main --

/// A command's result, and whether the exit code follows the result's "ok".
/// `None`: no such command (or not called the way it needs).
fn command(args: &[String]) -> Option<(Res<Value>, bool)> {
    use crate::apply;
    let rest = args.get(1..).unwrap_or(&[]);
    let changes = |text: &str| match serde_json::from_str(text) {
        Ok(Value::Object(changes)) => Ok(changes),
        Ok(_) => Err("patch needs a JSON object like {\"key\": value}".to_string()),
        Err(_) => Err("patch: that isn't valid JSON".to_string()),
    };
    let reads = |result: Res<Value>| Some((result, false));
    let changing = |result: Res<Value>| Some((result, true));
    match (args.first()?.as_str(), rest) {
        ("get", []) => reads(effective(&[]).map(|all| all.into_iter().map(|(k, v)| (k, v["value"].clone())).collect())),
        ("get", [key, ..]) => reads(
            effective(std::slice::from_ref(key)).and_then(|found| found.get(key).map(|v| v["value"].clone()).ok_or_else(|| format!("unknown setting: {key}"))),
        ),
        ("effective", keys) => reads(effective(keys).map(Value::Object)),
        ("check", _) => reads(check().map(Value::Object)),
        ("list", [kind, ..]) if kind == "cursors" || kind == "icons" => reads(Ok(theme_dirs(kind).into())),
        ("generate", domains) => reads(generated(domains).map(Value::Object)),
        ("patch", []) => changing(apply::patch(&Map::new())),
        ("patch", [text, ..]) => changing(changes(text).and_then(|c| apply::patch(&c))),
        ("set", [key, value]) => {
            // Anything that isn't JSON is the text itself: `set apps.terminal foot`.
            let value = serde_json::from_str(value).unwrap_or_else(|_| Value::from(value.as_str()));
            changing(apply::patch(&Map::from_iter([(key.clone(), value)])))
        }
        ("reset", [first, ..]) => {
            let keys = if first == "--all" { load_schema().and_then(|schema| Ok(flatten(&load_user()?, &schema, "").keys().cloned().collect())) } else { Ok(rest.to_vec()) };
            changing(keys.and_then(|keys: Vec<String>| apply::patch(&keys.into_iter().map(|k| (k, Value::Null)).collect())))
        }
        ("apply", domains) => changing(apply::apply(domains)),
        ("revert", _) => reads(apply::revert()),
        ("confirm", _) => reads(apply::confirm()),
        (name, _) => reads(crate::pages::command(name, rest)?),
    }
}

pub fn main(args: &[String]) -> std::process::ExitCode {
    use std::process::ExitCode;
    match command(args) {
        None => {
            eprintln!("{USAGE}");
            ExitCode::from(2)
        }
        Some((Ok(value), follows_ok)) => {
            println!("{}", compat::dumps(&value, None));
            if follows_ok && value["ok"] == false {
                ExitCode::FAILURE
            } else {
                ExitCode::SUCCESS
            }
        }
        Some((Err(message), _)) => {
            println!("{}", compat::dumps(&serde_json::json!({"ok": false, "errors": [message]}), None));
            ExitCode::FAILURE
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn map(v: Value) -> Map<String, Value> {
        v.as_object().unwrap().clone()
    }

    #[test]
    fn nested_settings_flatten_to_dotted_keys() {
        let schema = map(json!({"bar.height": {}, "bar.layout": {}, "weather.location": {}}));
        let nested = map(json!({"version": 1, "bar": {"height": 40, "layout": {"start": ["logo"]}, "version": 2},
                                "weather": {"location": {"name": "Home"}}, "other": {"deep": {"key": true}}}));
        let flat = flatten(&nested, &schema, "");
        assert_eq!(Value::Object(flat), json!({"bar.height": 40, "bar.layout": {"start": ["logo"]},
                                               "weather.location": {"name": "Home"}, "other.deep.key": true}));
    }

    #[test]
    fn defaults_fill_what_you_did_not_set() {
        let schema = map(json!({"a": {"default": 1}, "b": {"default": null}, "c": {"hypr": "general.gaps_in"}}));
        let eff = effective_flat(&map(json!({"a": 5, "x": true})), &schema);
        assert_eq!(Value::Object(eff), json!({"a": 5, "b": null, "x": true}));
    }

    #[test]
    fn hyprland_replies_are_read() {
        let options: Vec<String> = ["general.gaps_in", "decoration.rounding", "decoration.active_opacity", "general.layout", "misc.vfr", "bad", "decoration.blur.size"]
            .map(String::from).to_vec();
        let reply = [
            r#"{"option": "general:gaps_in", "css": "5 5 5 5", "set": true}"#,
            r#"{"option": "decoration:rounding", "int": 12, "set": true}"#,
            r#"{"option": "decoration:active_opacity", "float": 0.960000038, "set": true}"#,
            r#"{"option": "general:layout", "str": "dwindle", "set": true}"#,
            r#"{"option": "misc:vfr", "bool": true, "set": false}"#,
            "no such option",
            r#"{"option": "decoration:blur:size", "css": "1 2 3 4", "set": true}"#,
        ]
        .join("\n\n\n");
        assert_eq!(
            Value::Object(parse_options(&options, &reply)),
            json!({"general.gaps_in": 5, "decoration.rounding": 12, "decoration.active_opacity": 0.96,
                   "general.layout": "dwindle", "misc.vfr": true, "decoration.blur.size": "1 2 3 4"})
        );
    }

    #[test]
    fn values_compare_like_python() {
        assert!(same(&json!(1), &json!(1.0)));
        assert!(same(&json!(true), &json!(1)));
        assert!(same(&json!([1, {"a": 2.0}]), &json!([1.0, {"a": 2}])));
        assert!(!same(&json!("1"), &json!(1)));
        assert!(!same(&json!(null), &json!(0)));
        assert!(!same(&json!(0.9), &json!(0.9001)));
    }
}
