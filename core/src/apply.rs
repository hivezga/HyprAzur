//! Changing settings: check a change, save it, write the files it affects and reload only
//! the programs that read them. The one writer of ~/.config/hyprazur/settings.json.

use crate::generate::{self, is_control, round_to};
use crate::settings::{effective_flat, flatten, hypr_options, hypr_request, hypr_socket, load_schema, load_user, number, same};
use crate::sys::{self, write_if_changed, Done};
use crate::{hardware, island, paths, compat, Res};
use regex::Regex;
use serde_json::{json, Map, Value};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::LazyLock;
use std::time::Duration;

type Settings = Map<String, Value>;

/// Every domain, in the order they are applied.
const DOMAIN_ORDER: [&str; 20] = [
    "vars", "hyprland", "displays", "themed", "gtk", "cursor", "env", "kitty", "shellenv", "shell", "idle", "nightlight", "lock", "fish",
    "apps", "wireplumber", "eq", "island", "hardware", "clipboard",
];
const REVERT_UNIT: &str = "hyprazur-settings-revert";
const REVERT_SECONDS: u64 = 20;
/// Set for the programs we start: `hyprazur theme refresh` calls back into
/// `settings apply gtk`, which already runs under our lock and must not wait for it.
const LOCKED: &str = "HYPRAZUR_SETTINGS_LOCKED";

use crate::sys::re;

static TIME: LazyLock<Regex> = LazyLock::new(|| re(r"^(?:([01]?\d|2[0-3]):[0-5]\d)$"));
static LAYOUT: LazyLock<Regex> = LazyLock::new(|| re(r"^[a-z]{2,3}(\([^)]*\))?$"));
static OPTION: LazyLock<Regex> = LazyLock::new(|| re(r"^[a-z0-9_]+(\.[a-z0-9_]+)+$"));
// `\n?\z`: one trailing newline passes, as it always has (Lua output escapes it).
static COMBO: LazyLock<Regex> = LazyLock::new(|| re(r"^((SUPER|CTRL|ALT|SHIFT|MOD[2-5]) \+ )*[A-Za-z0-9_:.+-]+\n?\z"));
static WORKSPACE: LazyLock<Regex> = LazyLock::new(|| re(r"^(\d{1,2}|special(:[\w-]+)?|name:[\w -]+)\n?\z"));
static SIZE: LazyLock<Regex> = LazyLock::new(|| re(r"^\d{2,5}x\d{2,5}$"));
static MONITOR: LazyLock<Regex> = LazyLock::new(|| re(r"^[\w.-]+$"));
static VARIABLE: LazyLock<Regex> = LazyLock::new(|| re(r"^[A-Za-z_][A-Za-z0-9_]*$"));
static GAIN: LazyLock<Regex> = LazyLock::new(|| re(r#""Gain" = -?[\d.]+"#));
static ANSI: LazyLock<Regex> = LazyLock::new(|| re(r"\x1b\[[0-9;]*m"));
static SETTINGS_PATH: LazyLock<Regex> = LazyLock::new(|| re(r"\S*hyprazur/settings/"));
static LINE: LazyLock<Regex> = LazyLock::new(|| re(r":\d+:"));

fn has_control(text: &str) -> bool {
    text.chars().any(is_control)
}

fn cli() -> String {
    paths::home().join(".local/bin/hyprazur").display().to_string()
}

// --------------------------------------------------------------- checking --

/// A value as its key's type stores it, or why it can't be stored.
pub fn validate(key: &str, value: &Value, spec: &Value) -> Res<Value> {
    let kind = spec.get("type").and_then(Value::as_str).unwrap_or("");
    match kind {
        "bool" if !value.is_boolean() => Err(format!("{key}: expected true/false")),
        "int" | "float" => {
            let Value::Number(n) = value else { return Err(format!("{key}: expected a number")) };
            let stored = match (kind, n.as_f64()) {
                ("int", Some(f)) if n.is_f64() => json!(compat::round(f) as i64),
                ("float", Some(f)) => json!(round_to(f, 4)),
                _ => value.clone(),
            };
            let (lo, hi) = (spec.get("min").unwrap_or(&Value::Null), spec.get("max").unwrap_or(&Value::Null));
            let now = number(&stored).unwrap_or(0.0);
            if number(lo).is_some_and(|lo| now < lo) || number(hi).is_some_and(|hi| now > hi) {
                let shown = compat::str(&stored);
                return Err(match (lo.is_null(), hi.is_null()) {
                    (true, _) => format!("{key}: {shown} is above {}", compat::str(hi)),
                    (_, true) => format!("{key}: {shown} is below {}", compat::str(lo)),
                    _ => format!("{key}: {shown} is outside {}\u{2013}{}", compat::str(lo), compat::str(hi)),
                });
            }
            Ok(stored)
        }
        "string" => match value.as_str() {
            None => Err(format!("{key}: expected text")),
            Some(text) if has_control(text) => Err(format!("{key}: must be a single line")),
            Some(_) => Ok(value.clone()),
        },
        "enum" => {
            let options = spec.get("options").unwrap_or(&Value::Null);
            if options.as_array().is_some_and(|all| all.iter().any(|o| same(o, value))) {
                Ok(value.clone())
            } else {
                Err(format!("{key}: {} is not one of {}", compat::repr(value), compat::repr(options)))
            }
        }
        "list" if !value.is_array() => Err(format!("{key}: expected a list")),
        "map" if !value.is_object() => Err(format!("{key}: expected an object")),
        _ => Ok(value.clone()),
    }
}

/// Rules that span several keys (checked on the effective values after a change).
pub fn check_constraints(flat: &Settings, schema: &Settings) -> Vec<String> {
    let eff = effective_flat(flat, schema);
    let get = |key: &str| eff.get(key).unwrap_or(&Value::Null);
    let list = |key: &str| get(key).as_array().map(Vec::as_slice).unwrap_or(&[]);
    let entries = |key: &str| get(key).as_object().into_iter().flatten();
    // A field as text: "" when it is missing, empty, false or 0.
    let shown = |item: &Value, name: &str| item.get(name).filter(|v| compat::truthy(v)).map(compat::str).unwrap_or_default();
    let mut errors = Vec::new();

    let idle = |key: &str| number(get(key)).filter(|seconds| *seconds != 0.0);
    if let (Some(lock), Some(off)) = (idle("idle.lockAfter"), idle("idle.screenOffAfter")) {
        if off < lock {
            errors.push("The screen can't turn off before it locks: set \u{201c}Turn screens off\u{201d} to at least the lock time.".to_string());
        }
    }
    if idle("idle.suspendAfter").is_some_and(|sleep| sleep < 60.0) {
        errors.push("Suspend needs at least a minute of idle time.".into());
    }
    for key in ["nightlight.start", "nightlight.end"] {
        if !TIME.is_match(&compat::str(get(key))) {
            errors.push(format!("{key}: use a 24-hour time like 20:30"));
        }
    }
    for item in list("keyboard.layouts") {
        let layout = item.get("layout").map(compat::str).unwrap_or_default();
        if !item.is_object() || !LAYOUT.is_match(&layout) {
            errors.push(format!("keyboard.layouts: not a keyboard layout: {}", compat::repr(item)));
        }
    }
    if !compat::truthy(get("keyboard.layouts")) {
        errors.push("Keep at least one keyboard layout.".into());
    }
    if compat::truthy(get("displays.managed")) {
        let monitors = list("displays.monitors");
        // Items that aren't objects count as on here: the name check below reports them.
        let is_on = |m: &Value| !m.is_object() || m.get("enabled").is_none_or(compat::truthy);
        if !monitors.is_empty() && !monitors.iter().any(is_on) {
            errors.push("Keep at least one display turned on.".into());
        }
        for m in monitors {
            if !m.is_object() || !m.get("name").is_some_and(compat::truthy) {
                errors.push("displays.monitors: every display needs a name".into());
            }
        }
    }
    for (name, value) in entries("advanced.hyprland") {
        if !OPTION.is_match(name) {
            errors.push(format!("advanced.hyprland: not an option name: {name}"));
        }
        if matches!(value, Value::Null | Value::Array(_) | Value::Object(_)) {
            errors.push(format!("advanced.hyprland: {name} needs a plain value"));
        }
    }
    let keys_ok = |bind: &Value| COMBO.is_match(&bind.get("keys").map(compat::str).unwrap_or_default());
    for (id, bind) in entries("keybinds.overrides") {
        if !bind.is_object() || !(bind.get("disabled") == Some(&Value::Bool(true)) || keys_ok(bind)) {
            errors.push(format!("keybinds: invalid shortcut for {id}"));
        }
    }
    for custom in list("keybinds.custom") {
        let id_ok = custom.get("id").map(compat::str).unwrap_or_default().starts_with("custom.");
        let action = custom.get("action").filter(|a| a.is_object()).and_then(|a| a.get("type")).and_then(Value::as_str);
        if !custom.is_object() || !keys_ok(custom) || !id_ok || !matches!(action, Some("launch" | "exec" | "shell" | "workspace")) {
            errors.push(format!("keybinds: invalid custom shortcut {}", compat::repr(custom)));
        }
    }
    let gain_ok = |b: &Value| b.is_number() && number(b).is_some_and(|g| (-12.0..=12.0).contains(&g));
    if !get("sound.eq.bands").as_array().is_some_and(|bands| bands.len() == 10 && bands.iter().all(gain_ok)) {
        errors.push("sound.eq.bands: needs 10 gains between -12 and 12 dB".into());
    }
    if !get("sound.disabledCards").as_array().is_some_and(|cards| cards.iter().all(|c| c.as_str().is_some_and(|c| !c.is_empty()))) {
        errors.push("sound.disabledCards: needs card names".into());
    }
    for rule in list("apps.rules") {
        let Some(class) = rule.get("match").and_then(Value::as_str).filter(|c| !c.trim().is_empty() && !has_control(c)) else {
            errors.push(format!("apps.rules: every rule needs a window class to match: {}", compat::repr(rule)));
            continue;
        };
        if ["name", "title", "workspace", "monitor"].iter().any(|k| has_control(&shown(rule, k))) {
            let name = shown(rule, "name");
            errors.push(format!("apps.rules: names and titles must be a single line: {}", if name.is_empty() { class } else { &name }));
        }
        let (workspace, size, monitor) = (shown(rule, "workspace"), shown(rule, "size"), shown(rule, "monitor"));
        if !workspace.is_empty() && !WORKSPACE.is_match(&workspace) {
            errors.push(format!("apps.rules: not a workspace: {workspace}"));
        }
        if !size.is_empty() && !SIZE.is_match(&size) {
            errors.push(format!("apps.rules: size must look like 1200x800: {size}"));
        }
        if !monitor.is_empty() && !MONITOR.is_match(&monitor) {
            errors.push(format!("apps.rules: not a display name: {monitor}"));
        }
    }
    let names = |zone: Option<&Value>| zone.is_none_or(|z| z.as_array().is_some_and(|l| l.iter().all(Value::is_string)));
    let layout_ok = get("bar.layout")
        .as_object()
        .is_some_and(|l| ["start", "center", "end"].iter().all(|z| names(l.get(*z))) && l.keys().all(|k| matches!(k.as_str(), "start" | "center" | "end")));
    if !layout_ok {
        errors.push("bar.layout: needs start / center / end lists of module names".into());
    }
    let place = get("weather.location");
    let coordinate = |name: &str| place.get(name).is_some_and(|v| v.is_number() || v.is_boolean());
    if compat::truthy(place) && !(coordinate("lat") && coordinate("lon")) {
        errors.push("weather.location: needs numeric lat and lon (or {} for automatic)".into());
    }
    for (name, value) in entries("env.extra") {
        if !VARIABLE.is_match(name) || !value.as_str().is_some_and(|v| !v.contains('\n')) {
            errors.push(format!("env.extra: invalid variable {name}"));
        }
    }
    errors
}

// --------------------------------------------------------------- programs --

/// Run a program (30 s at most unless said otherwise). None when it isn't there or hangs.
fn run_for(command: &[&str], seconds: u64) -> Option<Done> {
    let (program, args) = command.split_first()?;
    // Only our own command calls back into the settings and must not wait for the lock we hold.
    // A service started from here would otherwise skip the lock for as long as it runs.
    let env: &[(&str, &str)] = if *program == cli() { &[(LOCKED, "1")] } else { &[] };
    sys::exec(program, args, env, seconds)
}

fn run(command: &[&str]) -> Option<Done> {
    run_for(command, 30)
}

fn succeeded(done: Option<Done>) -> bool {
    done.is_some_and(|d| d.ok)
}

fn hypr_config_errors() -> Vec<String> {
    let reply = hypr_request("j/configerrors").unwrap_or_default();
    let errors: Vec<Value> = serde_json::from_str(&reply).unwrap_or_default();
    errors.iter().filter(|e| compat::truthy(e)).map(compat::str).collect()
}

/// PipeWire's id for the node with this name ("" if there is none).
fn pw_node_id(name: &str) -> String {
    let dump = run_for(&["pw-dump"], 10).map(|d| d.out).unwrap_or_default();
    let objects: Vec<Value> = serde_json::from_str(&dump).unwrap_or_default();
    let found = objects.iter().find(|o| o.pointer("/info/props/node.name").and_then(Value::as_str) == Some(name));
    found.and_then(|o| o.get("id")).map(compat::str).unwrap_or_default()
}

/// A config error without what differs between two runs of the same config: line numbers, and
/// where the settings files lie (long paths arrive shortened to "...rest/of/it").
fn known_as(error: &str) -> String {
    LINE.replace_all(&SETTINGS_PATH.replace_all(error, "settings/"), ":").into_owned()
}

/// The errors that aren't in `before` too: what a change broke, not what already was.
fn only_new(errors: Vec<String>, before: &[String]) -> Vec<String> {
    let mut before: Vec<String> = before.iter().map(|e| known_as(e)).collect();
    let is_new = |error: &String| match before.iter().position(|b| *b == known_as(error)) {
        Some(at) => {
            before.swap_remove(at);
            false
        }
        None => true,
    };
    errors.into_iter().filter(is_new).collect()
}

/// The errors in what `Hyprland --verify-config` printed. None: it accepts the config.
fn verify_errors(printed: &str) -> Option<Vec<String>> {
    if printed.contains("config ok") {
        return None;
    }
    let printed = ANSI.replace_all(printed, "");
    let listed = printed.split_once("Config parsing result").map_or(&*printed, |(_, after)| after);
    let noise = |l: &str| l.is_empty() || l == ":" || l.starts_with("====") || l.contains("DEBUG") || l.contains("parsing result");
    Some(listed.lines().map(str::trim).filter(|l| !noise(l)).map(String::from).collect())
}

/// Run `Hyprland --verify-config` with generated files (name -> text under
/// hyprazur/settings/) staged ahead of the live ones. "" if Hyprland accepts them, or finds
/// nothing wrong that isn't wrong already (a mistake in one of your own files).
fn verify_hyprland(name: &str, text: &str) -> String {
    let entry = paths::home().join(".config/hypr/hyprland.lua");
    if !entry.exists() || sys::which("Hyprland").is_none() {
        return String::new();
    }
    let check = |staged: Option<&str>| -> Res<Option<Done>> {
        let tmp = sys::temp_dir("hyprazur-verify")?;
        let stage = tmp.join("hyprazur/settings");
        let written = staged.map_or(Ok(()), |text| fs::create_dir_all(&stage).and_then(|()| fs::write(stage.join(name), text)));
        let done = written.map_err(|e| format!("{}: {e}", stage.display())).map(|()| {
            sys::exec("Hyprland", &["--verify-config", "-c", &sys::text(&entry)], &[("HYPRAZUR_VERIFY_STATE", &sys::text(&tmp))], 20)
        });
        let _ = fs::remove_dir_all(&tmp);
        done
    };
    let done = match check(Some(text)) {
        Ok(Some(done)) => done,
        // Hyprland itself didn't answer: fall back to the error check after reloading.
        Ok(None) => return String::new(),
        // The change couldn't be handed to Hyprland to check (no room in the temporary folder?):
        // refuse it, rather than load a config nobody checked.
        Err(problem) => return format!("The change couldn't be checked with Hyprland first ({problem})"),
    };
    let Some(errors) = verify_errors(&(done.out + &done.err)) else { return String::new() };
    let mut broken = errors.clone();
    if !errors.is_empty() {
        if let Ok(Some(now)) = check(None) {
            broken = only_new(errors, &verify_errors(&(now.out + &now.err)).unwrap_or_default());
            if broken.is_empty() {
                return String::new();
            }
        }
    }
    let detail = broken.last().map(|e| SETTINGS_PATH.replace_all(e, "hyprazur/settings/").into_owned()).unwrap_or_else(|| "unknown error".into());
    format!("Hyprland rejected the change: {detail}")
}

// ---------------------------------------------------------------- domains --

/// What applying did, for the Settings window.
#[derive(Default)]
pub struct Applied {
    reloads: Vec<String>,
    warnings: Vec<String>,
    errors: Vec<String>,
    relogin: bool,
    restart_shell: bool,
    hypr_rejected: bool,
}

/// Runs domains, collects reload actions, and reloads Hyprland once at the end.
struct Applier<'a> {
    flat: &'a Settings,
    schema: &'a Settings,
    eff: Settings,
    out: PathBuf,
    state: PathBuf,
    result: Applied,
    hypr_written: bool,
    hypr_created: bool,
    /// Hyprland's events, listened to from before the first file is written.
    events: Option<std::os::unix::net::UnixStream>,
    /// What the running config already complained about before that.
    errors_before: Vec<String>,
}

/// The desktop entry of a terminal (System Settings > Default Apps), for xdg-terminal-exec.
/// Not every one is named after its program.
fn terminal_entry(terminal: &str) -> String {
    match terminal {
        "alacritty" => "Alacritty.desktop".into(),
        "ghostty" => "com.mitchellh.ghostty.desktop".into(),
        "wezterm" => "org.wezfurlong.wezterm.desktop".into(),
        "konsole" => "org.kde.konsole.desktop".into(),
        "gnome-terminal" => "org.gnome.Terminal.desktop".into(),
        other => format!("{other}.desktop"),
    }
}

fn touch(path: &Path) -> Res<()> {
    fs::OpenOptions::new().create(true).append(true).open(path).map(drop).map_err(|e| format!("{}: {e}", path.display()))
}

fn remove(path: &Path) {
    let _ = fs::remove_file(path);
}

impl Applier<'_> {
    fn note(&mut self, action: &str) {
        if !self.result.reloads.iter().any(|a| a == action) {
            self.result.reloads.push(action.into());
        }
    }

    fn value(&self, key: &str) -> Res<&Value> {
        self.eff.get(key).ok_or_else(|| format!("{key} has no value"))
    }

    fn text(&self, key: &str) -> Res<String> {
        self.value(key).map(compat::str)
    }

    fn on(&self, key: &str) -> bool {
        self.eff.get(key).is_some_and(compat::truthy)
    }

    /// A file Hyprland loads: never hand it one it rejects, keep the old one instead.
    fn write_lua(&mut self, name: &str, text: &str) -> Res<()> {
        let path = self.out.join(name);
        let existed = path.exists();
        if fs::read_to_string(&path).is_ok_and(|current| current == text) {
            return Ok(());
        }
        let problem = verify_hyprland(name, text);
        if !problem.is_empty() {
            self.result.errors.push(problem);
            self.result.hypr_rejected = true;
            return Ok(());
        }
        if write_if_changed(&path, text)? {
            self.hypr_written = true;
            self.hypr_created |= !existed;
        }
        Ok(())
    }

    fn domain(&mut self, name: &str) -> Res<()> {
        let (flat, schema) = (self.flat, self.schema);
        match name {
            "vars" => self.write_lua("vars.lua", &generate::vars(flat, schema)?)?,
            "hyprland" => {
                let before = fs::read_to_string(self.out.join("hyprland.lua")).is_ok_and(|text| text.contains("enforce_permissions"));
                self.write_lua("hyprland.lua", &generate::hyprland(flat, schema)?)?;
                if before != self.on("privacy.screencopy.enforce") {
                    // Hyprland reads permission rules only when it starts.
                    self.result.relogin = true;
                }
            }
            "displays" => {
                self.write_lua("late.lua", &generate::late(flat, schema)?)?;
                self.ensure_late_hook()?;
            }
            "themed" => {
                // (Not its `source` link: that breaks when the folder HyprAzur ran from moves, and
                // `theme refresh` then finds the theme by its name.)
                if self.state.join("current/theme").exists() {
                    match run_for(&[&cli(), "theme", "refresh"], 60) {
                        Some(done) if done.ok => {}
                        Some(done) => self.result.warnings.push(format!("re-rendering the theme failed: {}", done.err.trim())),
                        None => self.result.warnings.push("re-rendering the theme failed: hyprazur not found".into()),
                    }
                    self.note("theme");
                }
            }
            "gtk" => self.gtk()?,
            "cursor" => {
                let (theme, size) = (self.text("appearance.cursor.theme")?, self.text("appearance.cursor.size")?);
                if hypr_socket().is_some() {
                    hypr_request(&format!("setcursor {theme} {size}"));
                    self.note("cursor");
                }
                run(&["systemctl", "--user", "set-environment", &format!("XCURSOR_THEME={theme}"), &format!("XCURSOR_SIZE={size}")]);
            }
            "env" => {
                let (env, hypr) = generate::env(flat, schema)?;
                let changed = write_if_changed(&self.out.join("env"), &env)? | write_if_changed(&self.out.join("env-hyprland"), &hypr)?;
                self.result.relogin |= changed;
            }
            "kitty" => {
                if write_if_changed(&self.out.join("kitty.conf"), &generate::kitty(flat, schema)?)? {
                    run(&["pkill", "-USR1", "-x", "kitty"]);
                    self.note("kitty");
                }
            }
            "shellenv" => self.result.restart_shell |= write_if_changed(&self.out.join("shell.env"), &generate::shellenv(flat, schema)?)?,
            "shell" => {} // the shell watches settings.json itself
            "idle" => {
                if write_if_changed(&self.out.join("hypridle.conf"), &generate::hypridle(flat, schema)?)? {
                    run(&["systemctl", "--user", "try-restart", "hypridle.service"]);
                    self.note("hypridle");
                }
            }
            "nightlight" => {
                let changed = write_if_changed(&self.out.join("xdg/hypr/hyprsunset.conf"), &generate::hyprsunset(flat, schema)?)?;
                let running = succeeded(run(&["systemctl", "--user", "is-active", "--quiet", "hyprsunset.service"]));
                if self.value("nightlight.mode")? != "off" {
                    run(&["systemctl", "--user", "enable", "hyprsunset.service"]);
                    if changed || !running {
                        run(&["systemctl", "--user", "restart", "hyprsunset.service"]);
                    }
                } else {
                    run(&["systemctl", "--user", "disable", "--now", "hyprsunset.service"]);
                }
                self.note("nightlight");
            }
            "lock" => {
                if self.value("lock.background")? == "wallpaper" {
                    run_for(&[&cli(), "lock-background"], 60);
                }
                write_if_changed(&self.out.join("hyprlock.conf"), &generate::hyprlock(flat, schema)?)?;
                let flag = self.state.join("shell-lock");
                if self.value("lock.engine")? == "shell" {
                    touch(&flag)?;
                } else {
                    remove(&flag);
                }
            }
            "fish" => {
                if write_if_changed(&self.out.join("fish.fish"), &generate::fish(flat, schema)?)? {
                    self.result.warnings.push("New terminal windows pick this up.".into());
                }
            }
            "apps" => {
                let terminal = self.text("apps.terminal")?;
                write_if_changed(&paths::home().join(".config/xdg-terminals.list"), &format!("{}\n", terminal_entry(&terminal)))?;
                run(&["systemctl", "--user", "set-environment", &format!("TERMINAL={terminal}")]);
            }
            "wireplumber" => {
                let conf = paths::home().join(".config/wireplumber/wireplumber.conf.d/60-hyprazur-devices.conf");
                if write_if_changed(&conf, &generate::wireplumber(flat, schema)?)? {
                    run(&["systemctl", "--user", "try-restart", "wireplumber.service"]);
                    self.note("wireplumber");
                }
            }
            "eq" => self.eq()?,
            "island" => self.island()?,
            "hardware" => {
                // Session variables and browser flags for this machine's GPU.
                let result = hardware::apply()?;
                self.result.relogin |= result.get("relogin").is_some_and(compat::truthy);
                let restart: Vec<String> = result.get("restartBrowser").and_then(Value::as_array).into_iter().flatten().map(compat::str).collect();
                if !restart.is_empty() {
                    self.result.warnings.push(format!("Restart {} to apply its new graphics settings.", restart.join(", ")));
                }
                self.note("hardware");
            }
            "clipboard" => {
                let flag = self.state.join("clipboard-wipe-on-lock");
                if self.value("privacy.clipboard.keep")? == "lock" {
                    fs::create_dir_all(&self.state).map_err(|e| format!("{}: {e}", self.state.display()))?;
                    touch(&flag)?;
                } else {
                    remove(&flag);
                }
                let dropin = paths::home().join(".config/systemd/user/cliphist.service.d/10-hyprazur.conf");
                if write_if_changed(&dropin, &generate::cliphist(flat, schema)?)? {
                    run(&["systemctl", "--user", "daemon-reload"]);
                    let action = if self.on("privacy.clipboard.enabled") { "restart" } else { "stop" };
                    run(&["systemctl", "--user", action, "cliphist.service"]);
                    self.note("clipboard");
                }
            }
            _ => {}
        }
        Ok(())
    }

    fn gtk(&mut self) -> Res<()> {
        if sys::which("gsettings").is_none() {
            return Ok(());
        }
        let light = generate::theme_mode() == "light";
        let values = [
            ("color-scheme", if light { "prefer-light" } else { "prefer-dark" }.to_string()),
            ("gtk-theme", if light { "adw-gtk3" } else { "adw-gtk3-dark" }.to_string()),
            ("icon-theme", generate::icon_theme(&self.eff)),
            ("cursor-theme", self.text("appearance.cursor.theme")?),
            ("cursor-size", self.text("appearance.cursor.size")?),
            ("font-name", format!("{} {}", self.text("appearance.fonts.ui")?, self.text("appearance.fonts.uiSize")?)),
            ("monospace-font-name", format!("{} {}", self.text("appearance.fonts.mono")?, self.text("appearance.fonts.monoSize")?)),
        ];
        for (key, value) in &values {
            run(&["gsettings", "set", "org.gnome.desktop.interface", key, value]);
        }
        self.note("gtk");
        Ok(())
    }

    /// Start/stop the equalizer; band changes are applied live when only gains moved.
    fn eq(&mut self) -> Res<()> {
        const UNIT: &str = "hyprazur-eq.service";
        let conf = self.out.join("eq.conf");
        let text = generate::eq(self.flat, self.schema)?;
        let old = fs::read_to_string(&conf).unwrap_or_default();
        let changed = write_if_changed(&conf, &text)?;
        let running = succeeded(run(&["systemctl", "--user", "is-active", "--quiet", UNIT]));
        let target = self.text("sound.eq.target")?;
        if !self.on("sound.eq.enabled") {
            if running {
                let node = if self.on("sound.eq.target") { pw_node_id(&target) } else { String::new() };
                if !node.is_empty() {
                    run(&["wpctl", "set-default", &node]);
                }
                run(&["systemctl", "--user", "stop", UNIT]);
                self.note("eq");
            }
            return Ok(());
        }
        if running && changed && GAIN.replace_all(&text, "") == GAIN.replace_all(&old, "") {
            let node = pw_node_id("hyprazur_eq_sink");
            let mut gains = vec![format!("\"preamp:Gain\" {:.1}", generate::float(self.value("sound.eq.preamp")?)?)];
            let bands = self.value("sound.eq.bands")?.as_array().cloned().unwrap_or_default();
            for i in 0..10 {
                let gain = bands.get(i).map(generate::float).transpose()?.unwrap_or(0.0);
                gains.push(format!("\"band{}:Gain\" {gain:.1}", i + 1));
            }
            let params = format!("{{ params = [ {} ] }}", gains.join(" "));
            if !node.is_empty() && succeeded(run(&["pw-cli", "set-param", &node, "Props", &params])) {
                self.note("eq");
                return Ok(());
            }
        }
        if changed || !running {
            run(&["systemctl", "--user", "restart", UNIT]);
            // Make the equalizer the default output once its sink appears.
            for _ in 0..20 {
                let node = pw_node_id("hyprazur_eq_sink");
                if !node.is_empty() {
                    run(&["wpctl", "set-default", &node]);
                    break;
                }
                std::thread::sleep(Duration::from_millis(150));
            }
            self.note("eq");
        }
        Ok(())
    }

    /// Start/stop the island, and tell it where the bar is, how the shell looks and its settings.
    fn island(&mut self) -> Res<()> {
        let is = |what: &str| succeeded(run(&["systemctl", "--user", what, "--quiet", island::UNIT]));
        let units = paths::home().join(".config/systemd/user");
        if self.value("bar.mode")? == "modules" {
            let at_login = units.join("graphical-session.target.wants").join(island::UNIT);
            if at_login.symlink_metadata().is_ok() || is("is-active") {
                // Not `systemctl disable`: the unit is a link into HyprAzur, and that would delete it.
                remove(&at_login);
                run(&["systemctl", "--user", "stop", island::UNIT]);
                self.note("island");
            }
            return Ok(());
        }
        let mut lines = island::place(&self.eff)?;
        let read = |file: PathBuf| -> Value { serde_json::from_str(&fs::read_to_string(file).unwrap_or_default()).unwrap_or_default() };
        lines.extend(island::look(&self.eff, &read(self.state.join("current/theme/colors.json")))?);
        lines.extend(island::feel(&self.eff, &read(paths::hyprazur().join("default/motion.json")))?);
        lines.extend(island::share(&self.eff)?);
        lines.extend(island::own(&self.eff)?);
        let file = island::file();
        // A link (your own dotfiles) stays one: write what it leads to.
        let file = fs::canonicalize(&file).unwrap_or(file);
        let old = fs::read_to_string(&file).unwrap_or_default();
        if write_if_changed(&file, &island::merge(&old, &lines))? {
            self.note("island");
        }
        // Outside a session (an install over SSH, a migration) it is only set to start at login.
        let (enable, start) = (!is("is-enabled"), hypr_socket().is_some() && !is("is-active"));
        if enable || start {
            let unit = units.join(island::UNIT);
            if !unit.exists() {
                remove(&unit);
                fs::create_dir_all(&units).map_err(|e| format!("{}: {e}", units.display()))?;
                let from = paths::hyprazur().join("default/systemd/user").join(island::UNIT);
                std::os::unix::fs::symlink(&from, &unit).map_err(|e| format!("{}: {e}", unit.display()))?;
                run(&["systemctl", "--user", "daemon-reload"]);
            }
            if enable {
                run(&["systemctl", "--user", "enable", island::UNIT]);
            }
            if start {
                // Turned on and off a few times in a row isn't a crash loop.
                run(&["systemctl", "--user", "reset-failed", island::UNIT]);
                // Not waited for: the first start may have to build it.
                run(&["systemctl", "--user", "--no-block", "start", island::UNIT]);
            }
            self.note("island");
        }
        Ok(())
    }

    /// toggles.lua (loaded last by hyprland.lua) pulls in late.lua; older installs need the line.
    fn ensure_late_hook(&self) -> Res<()> {
        let toggles = self.state.join("toggles.lua");
        let line = r#"az.require_optional("hyprazur.settings.late")"#;
        let text = fs::read_to_string(&toggles).unwrap_or_else(|_| "-- Generated by hyprazur toggle \u{2014} edits are overwritten.\n".into());
        if !text.contains(line) {
            write_if_changed(&toggles, &format!("{}\n{line}\n", text.trim_end_matches('\n')))?;
        }
        Ok(())
    }

    /// Reload Hyprland with the files just written and collect errors from them. The files were
    /// checked with `Hyprland --verify-config` first; this catches what only shows against the
    /// running session (the change is then undone).
    fn finish_hyprland(&mut self) {
        if !self.hypr_written || hypr_socket().is_none() {
            return;
        }
        self.note("hyprland");
        let before = std::mem::take(&mut self.errors_before);
        let ours = |errors: Vec<String>| -> Vec<String> { only_new(errors, &before).into_iter().filter(|e| e.contains("settings/")).collect() };
        if let Some(mut events) = self.events.take() {
            // Reloads announced so far may have read only some of the files: forget them, ask for
            // one now that all are written, and check as soon as Hyprland says it is done.
            drain(&mut events);
            hypr_request("reload");
            if wait_for_event(&mut events, "configreloaded", Duration::from_secs(2)) {
                let errors = ours(hypr_config_errors());
                if !errors.is_empty() {
                    self.result.errors.extend(errors);
                    self.result.hypr_rejected = true;
                }
                return;
            }
        } else {
            // Hyprland auto-reloads when a file it required changes; only nudge it when needed.
            let option = "misc.disable_autoreload".to_string();
            let autoreload = !hypr_options(std::slice::from_ref(&option)).get(&option).is_some_and(compat::truthy);
            if self.hypr_created || !autoreload {
                hypr_request("reload");
            }
        }
        // No word from Hyprland: give the reload up to 2 s to report errors from our files.
        for _ in 0..10 {
            std::thread::sleep(Duration::from_millis(200));
            let errors = ours(hypr_config_errors());
            if !errors.is_empty() {
                self.result.errors.extend(errors);
                self.result.hypr_rejected = true;
                return;
            }
        }
    }
}

/// Throw away what a socket already has to read.
fn drain(stream: &mut std::os::unix::net::UnixStream) {
    use std::io::Read;
    if stream.set_nonblocking(true).is_err() {
        return;
    }
    let mut chunk = [0u8; 4096];
    while matches!(stream.read(&mut chunk), Ok(n) if n > 0) {}
    let _ = stream.set_nonblocking(false);
}

/// Wait at most `limit` for a Hyprland event line "<name>>>...". False on timeout or error.
fn wait_for_event(stream: &mut std::os::unix::net::UnixStream, name: &str, limit: Duration) -> bool {
    use std::io::Read;
    let deadline = std::time::Instant::now() + limit;
    let (prefix, mut pending, mut chunk) = (format!("{name}>>"), Vec::new(), [0u8; 4096]);
    loop {
        let left = deadline.saturating_duration_since(std::time::Instant::now());
        if left.is_zero() || stream.set_read_timeout(Some(left)).is_err() {
            return false;
        }
        match stream.read(&mut chunk) {
            Ok(n) if n > 0 => pending.extend_from_slice(&chunk[..n]),
            _ => return false,
        }
        if pending.split(|&b| b == b'\n').any(|line| line.starts_with(prefix.as_bytes())) {
            return true;
        }
    }
}

pub fn apply_domains(flat: &Settings, schema: &Settings, domains: &[String]) -> Applied {
    let wanted = |name: &str| domains.iter().any(|d| d == name);
    let mut applier = Applier {
        flat,
        schema,
        eff: effective_flat(flat, schema),
        out: paths::settings_out(),
        state: paths::state(),
        result: Applied::default(),
        hypr_written: false,
        hypr_created: false,
        events: hypr_socket().and_then(|_| crate::settings::hypr_events()),
        errors_before: hypr_config_errors(),
    };
    for domain in DOMAIN_ORDER {
        // Re-rendering the theme already re-applies GTK (theme refresh -> apply gtk).
        if !wanted(domain) || domain == "gtk" && wanted("themed") {
            continue;
        }
        // Keep going: one broken domain shouldn't block the rest.
        if let Err(problem) = applier.domain(domain) {
            applier.result.errors.push(format!("{domain}: {problem}"));
        }
    }
    applier.finish_hyprland();
    applier.result
}

// ---------------------------------------------------------------- storage --

/// One settings change at a time, across every program that makes them.
/// Released when dropped.
pub struct Lock(#[allow(dead_code)] Option<fs::File>);

pub fn lock() -> Res<Lock> {
    use std::os::fd::AsRawFd;
    let out = paths::settings_out();
    fs::create_dir_all(&out).map_err(|e| format!("{}: {e}", out.display()))?;
    let path = out.join(".lock");
    let file = fs::File::create(&path).map_err(|e| format!("{}: {e}", path.display()))?;
    // Started by a settings change that holds the lock: don't wait for it. The variable alone
    // isn't proof (a program started back then may still carry it), so somebody has to hold it.
    if std::env::var(LOCKED).is_ok_and(|v| v == "1") {
        // SAFETY: an all-zero `flock` is valid, and fcntl fills the one we own; the descriptor is open.
        let held = unsafe {
            let mut whole_file: libc::flock = std::mem::zeroed();
            whole_file.l_type = libc::F_WRLCK as _;
            whole_file.l_whence = libc::SEEK_SET as _;
            libc::fcntl(file.as_raw_fd(), libc::F_GETLK, &mut whole_file) == 0 && libc::c_int::from(whole_file.l_type) != libc::F_UNLCK
        };
        if held {
            return Ok(Lock(None));
        }
    }
    loop {
        // SAFETY: an all-zero `flock` is valid, and fcntl only reads it; the descriptor is open.
        let failed = unsafe {
            let mut whole_file: libc::flock = std::mem::zeroed();
            whole_file.l_type = libc::F_WRLCK as _;
            whole_file.l_whence = libc::SEEK_SET as _;
            libc::fcntl(file.as_raw_fd(), libc::F_SETLKW, &whole_file) == -1
        };
        let error = std::io::Error::last_os_error();
        if !failed {
            return Ok(Lock(Some(file)));
        }
        if error.kind() != std::io::ErrorKind::Interrupted {
            return Err(format!("{}: {error}", path.display()));
        }
    }
}

/// "settings-YYYYMMDD-HHMMSS.json" for now, in local time.
fn backup_name() -> String {
    let tm = sys::local_time();
    format!("settings-{:04}{:02}{:02}-{:02}{:02}{:02}.json", tm.tm_year + 1900, tm.tm_mon + 1, tm.tm_mday, tm.tm_hour, tm.tm_min, tm.tm_sec)
}

/// Keep a copy of settings.json before changing it (the last ten).
fn backup_current() -> Res<()> {
    let settings = paths::settings_file();
    if !settings.exists() {
        return Ok(());
    }
    let folder = paths::settings_out().join("backups");
    let fail = |e: std::io::Error| format!("{}: {e}", folder.display());
    fs::create_dir_all(&folder).map_err(fail)?;
    // Two saves in the same second keep both copies: the second one gets "-2" and so on.
    let name = backup_name();
    let stem = name.trim_end_matches(".json");
    let target = std::iter::once(folder.join(&name))
        .chain((2..).map(|n| folder.join(format!("{stem}-{n}.json"))))
        .find(|p| !p.exists())
        .unwrap_or_else(|| folder.join(&name));
    fs::copy(&settings, target).map_err(fail)?;
    let mut old: Vec<PathBuf> = fs::read_dir(&folder).map_err(fail)?.flatten().map(|e| e.path()).collect();
    old.retain(|p| p.file_name().and_then(|n| n.to_str()).is_some_and(|n| n.starts_with("settings-") && n.ends_with(".json")));
    old.sort();
    for path in old.iter().rev().skip(10) {
        remove(path);
    }
    Ok(())
}

fn save(flat: &Settings) -> Res<()> {
    let path = paths::settings_file();
    let mut nested = Map::new();
    nested.insert("version".into(), json!(1));
    if let Value::Object(sections) = generate::unflatten(flat)? {
        nested.extend(sections);
    }
    sys::write_atomic(&path, (compat::dumps_unicode(&Value::Object(nested), Some(2)) + "\n").as_bytes())
}

/// Snapshot the risky keys and start the undo timer. A snapshot still waiting for a
/// Confirm holds the last confirmed values: keep those, add only keys it doesn't have.
fn arm_revert_timer(risky: &[&String], before: &Settings) -> Res<bool> {
    let path = paths::settings_out().join("revert.json");
    let stored = fs::read_to_string(&path).ok().and_then(|text| serde_json::from_str::<Value>(&text).ok());
    let mut snapshot = match stored {
        Some(Value::Object(snapshot)) => snapshot,
        _ => Map::new(),
    };
    for key in risky {
        if !snapshot.contains_key(*key) {
            snapshot.insert((*key).clone(), before.get(*key).cloned().unwrap_or(Value::Null));
        }
    }
    write_if_changed(&path, &(compat::dumps(&Value::Object(snapshot), None) + "\n"))?;
    let (timer, service) = (format!("{REVERT_UNIT}.timer"), format!("{REVERT_UNIT}.service"));
    run(&["systemctl", "--user", "stop", &timer]);
    // A failed or still-loaded unit of the same name makes systemd-run refuse the new one.
    run(&["systemctl", "--user", "reset-failed", &timer, &service]);
    let (unit, delay) = (format!("--unit={REVERT_UNIT}"), format!("--on-active={REVERT_SECONDS}"));
    Ok(succeeded(run(&["systemd-run", "--user", "--quiet", &unit, &delay, &cli(), "settings", "revert"])))
}

// ----------------------------------------------------------------- changes --

/// Apply {"dotted.key": value | null} (null resets to the default). The caller holds the lock.
fn patch_locked(changes: &Settings, arm_revert: bool) -> Res<Value> {
    let schema = load_schema()?;
    let mut flat = flatten(&load_user()?, &schema, "");
    let before = flat.clone();
    let mut errors = Vec::new();
    for (key, value) in changes {
        let Some(spec) = schema.get(key) else {
            // A value left in the file by an older version can still be reset (`reset --all`).
            if !value.is_null() || flat.shift_remove(key).is_none() {
                errors.push(format!("unknown setting: {key}"));
            }
            continue;
        };
        if value.is_null() {
            flat.shift_remove(key);
            continue;
        }
        match validate(key, value, spec) {
            Ok(stored) => drop(flat.insert(key.clone(), stored)),
            Err(problem) => errors.push(problem),
        }
    }
    if errors.is_empty() {
        errors = check_constraints(&flat, &schema);
    }
    let mut changed: Vec<&String> = before.keys().chain(flat.keys()).filter(|k| match (before.get(*k), flat.get(*k)) {
        (Some(was), Some(now)) => !same(was, now),
        _ => true,
    }).collect();
    changed.sort();
    changed.dedup();
    let mut domains: Vec<String> = Vec::new();
    let mut applied = Applied::default();
    let mut confirm = None;
    if errors.is_empty() && !changed.is_empty() {
        let touched = |domain: &str| changed.iter().any(|k| schema.get(*k).and_then(|spec| spec.get("domains")).and_then(Value::as_array).is_some_and(|d| d.iter().any(|x| x == domain)));
        domains = DOMAIN_ORDER.iter().filter(|d| touched(d)).map(|d| d.to_string()).collect();
        // Run the generators before saving, so a value one of them can't handle is refused
        // instead of saved and left failing on every apply.
        for domain in domains.iter().filter(|d| generate::DOMAINS.contains(&d.as_str())) {
            if let Err(problem) = generate::generate(domain, &flat, &schema) {
                errors.push(format!("{domain}: can't apply this value ({problem})"));
            }
        }
    }
    if errors.is_empty() && !changed.is_empty() {
        backup_current()?;
        let risky: Vec<&String> = changed.iter().copied().filter(|k| schema.get(*k).and_then(|spec| spec.get("risk")).is_some_and(compat::truthy)).collect();
        if !risky.is_empty() && arm_revert {
            if arm_revert_timer(&risky, &before)? {
                confirm = Some(REVERT_SECONDS);
            } else {
                applied.warnings.push("The automatic undo couldn't be set up: if the screen goes wrong, run `hyprazur settings revert` from a terminal.".into());
            }
        }
        save(&flat)?;
        let warnings = std::mem::take(&mut applied.warnings);
        applied = apply_domains(&flat, &schema, &domains);
        applied.warnings.splice(0..0, warnings);
        if applied.hypr_rejected {
            // Hyprland rejected the generated config: put the previous settings back.
            save(&before)?;
            apply_domains(&before, &schema, &domains);
            applied.errors.push("Hyprland rejected the change, so it was undone.".into());
        }
    } else if !errors.is_empty() && domains.is_empty() {
        changed.clear();
    }
    errors.extend(applied.errors);
    let mut result = json!({
        "ok": errors.is_empty(), "changed": changed, "domains": domains, "reloads": applied.reloads, "warnings": applied.warnings,
        "errors": errors, "relogin": applied.relogin, "restartShell": applied.restart_shell,
    });
    if let Some(seconds) = confirm {
        result["confirm"] = json!(seconds);
    }
    Ok(result)
}

/// A change that is itself the fix for a bad screen (taking over the current layout): no undo timer.
pub fn patch_without_undo(changes: &Settings) -> Res<Value> {
    let _lock = lock()?;
    patch_locked(changes, false)
}

pub fn patch(changes: &Settings) -> Res<Value> {
    let _lock = lock()?;
    patch_locked(changes, true)
}

/// Regenerate and reload the given domains (all of them for none or `--all`).
pub fn apply(domains: &[String]) -> Res<Value> {
    let schema = load_schema()?;
    let all: Vec<String> = DOMAIN_ORDER.map(String::from).to_vec();
    let domains = if domains.is_empty() || domains == ["--all"] { &all } else { domains };
    let _lock = lock()?;
    let applied = apply_domains(&flatten(&load_user()?, &schema, ""), &schema, domains);
    let mut result = json!({
        "ok": applied.errors.is_empty(), "reloads": applied.reloads, "warnings": applied.warnings, "errors": applied.errors,
        "relogin": applied.relogin, "restartShell": applied.restart_shell,
    });
    if applied.hypr_rejected {
        result["hyprRejected"] = json!(true);
    }
    Ok(result)
}

/// Undo the last risky change (display layout) unless it was confirmed.
pub fn revert() -> Res<Value> {
    let path = paths::settings_out().join("revert.json");
    // A Confirm at the last moment either wins completely or not at all.
    let _lock = lock()?;
    run(&["systemctl", "--user", "stop", &format!("{REVERT_UNIT}.timer")]);
    if !path.exists() {
        return Ok(json!({"ok": true, "changed": []}));
    }
    let text = fs::read_to_string(&path).map_err(|e| format!("{}: {e}", path.display()))?;
    let Value::Object(previous) = serde_json::from_str(&text).map_err(|e| format!("{}: {e}", path.display()))? else {
        return Err(format!("{} must contain a JSON object", path.display()));
    };
    let result = patch_locked(&previous, false)?;
    if result["ok"] == true {
        remove(&path);
    }
    Ok(result)
}

/// Keep the last risky change.
pub fn confirm() -> Res<Value> {
    let _lock = lock()?;
    run(&["systemctl", "--user", "stop", &format!("{REVERT_UNIT}.timer")]);
    remove(&paths::settings_out().join("revert.json"));
    Ok(json!({"ok": true}))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn hyprland_events_are_read_line_by_line() {
        use std::io::Write;
        use std::os::unix::net::UnixStream;
        let (mut hypr, mut ours) = UnixStream::pair().unwrap();
        // What was said before we started listening doesn't count.
        hypr.write_all(b"configreloaded>>\nworkspace>>2\n").unwrap();
        drain(&mut ours);
        assert!(!wait_for_event(&mut ours, "configreloaded", Duration::from_millis(50)));
        hypr.write_all(b"activewindow>>kitty,~\nconfigrel").unwrap();
        let writer = std::thread::spawn(move || {
            std::thread::sleep(Duration::from_millis(20));
            hypr.write_all(b"oaded>>\n").unwrap();
            hypr
        });
        assert!(wait_for_event(&mut ours, "configreloaded", Duration::from_secs(2)));
        drop(writer.join().unwrap());
        // Hyprland gone: no wait.
        assert!(!wait_for_event(&mut ours, "configreloaded", Duration::from_secs(2)));
    }

    #[test]
    fn only_what_a_change_broke_counts() {
        assert_eq!(verify_errors("======== Config parsing result:\n\nconfig ok"), None);
        let printed = "\x1b[1;31mERR \x1b[0m]: no socket\n\n======== Config parsing result:\n\n/h/.config/hypr/looknfeel.lua:9: unknown config key 'general.x'\n...12-3/hyprazur/settings/hyprland.lua:4: unknown config key 'misc.y'\n";
        let errors = verify_errors(printed).unwrap();
        assert_eq!(errors.len(), 2);
        // The same mistakes, found on other lines and in the live folder: nothing new.
        let before = ["/h/.config/hypr/looknfeel.lua:9: unknown config key 'general.x'", "/h/.local/state/hyprazur/settings/hyprland.lua:3: unknown config key 'misc.y'"].map(String::from);
        assert!(only_new(errors.clone(), &before).is_empty());
        assert_eq!(only_new(errors.clone(), &before[..1]), errors[1..]);
        // Twice where it was once: one of them is new.
        assert_eq!(only_new([errors.clone(), errors.clone()].concat(), &before).len(), 2);
    }

    #[test]
    fn terminals_have_their_desktop_entry() {
        assert_eq!(terminal_entry("kitty"), "kitty.desktop");
        assert_eq!(terminal_entry("alacritty"), "Alacritty.desktop");
        assert_eq!(terminal_entry("ghostty"), "com.mitchellh.ghostty.desktop");
    }

    fn map(v: Value) -> Settings {
        v.as_object().unwrap().clone()
    }

    #[test]
    fn values_are_stored_as_their_type() {
        let int = json!({"type": "int", "min": 24, "max": 56});
        assert_eq!(validate("k", &json!(40), &int), Ok(json!(40)));
        assert_eq!(validate("k", &json!(40.5), &int), Ok(json!(40)));
        assert_eq!(validate("k", &json!(41.5), &int), Ok(json!(42)));
        assert_eq!(validate("k", &json!(500), &int), Err("k: 500 is outside 24\u{2013}56".into()));
        assert_eq!(validate("k", &json!(true), &int), Err("k: expected a number".into()));
        let float = json!({"type": "float", "max": 1});
        assert_eq!(compat::dumps(&validate("k", &json!(1), &float).unwrap(), None), "1.0");
        assert_eq!(validate("k", &json!(0.123456), &float), Ok(json!(0.1235)));
        assert_eq!(validate("k", &json!(1.5), &float), Err("k: 1.5 is above 1".into()));
        assert_eq!(validate("k", &json!("a\rb"), &json!({"type": "string"})), Err("k: must be a single line".into()));
        assert_eq!(validate("k", &json!(1), &json!({"type": "bool"})), Err("k: expected true/false".into()));
        let choice = json!({"type": "enum", "options": ["kitty", "foot"]});
        assert_eq!(validate("k", &json!("foot"), &choice), Ok(json!("foot")));
        assert_eq!(validate("k", &json!("x"), &choice), Err("k: 'x' is not one of ['kitty', 'foot']".into()));
        assert!(validate("k", &json!({}), &json!({"type": "list"})).is_err());
        assert!(validate("k", &json!([]), &json!({"type": "map"})).is_err());
        assert_eq!(validate("k", &json!([1]), &json!({})), Ok(json!([1])));
    }

    fn problems(change: Value) -> Vec<String> {
        let schema = map(json!({
            "idle.lockAfter": {"default": 300}, "idle.screenOffAfter": {"default": 330}, "idle.suspendAfter": {"default": 0},
            "nightlight.start": {"default": "20:30"}, "nightlight.end": {"default": "07:00"},
            "keyboard.layouts": {"default": [{"layout": "us"}]}, "displays.managed": {"default": false}, "displays.monitors": {"default": []},
            "advanced.hyprland": {"default": {}}, "keybinds.overrides": {"default": {}}, "keybinds.custom": {"default": []},
            "sound.eq.bands": {"default": [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]}, "sound.disabledCards": {"default": []},
            "apps.rules": {"default": []}, "bar.layout": {"default": {"start": ["logo"]}}, "weather.location": {"default": {}},
            "env.extra": {"default": {}}
        }));
        check_constraints(&map(change), &schema)
    }

    #[test]
    fn good_settings_pass() {
        assert_eq!(problems(json!({})), Vec::<String>::new());
        assert_eq!(
            problems(json!({
                "idle.lockAfter": 0, "idle.screenOffAfter": 10, "idle.suspendAfter": 60, "nightlight.start": "7:05",
                "keyboard.layouts": [{"layout": "es", "variant": "x"}, {"layout": "us(intl)"}],
                "displays.managed": true, "displays.monitors": [{"name": "DP-1"}, {"name": "DP-2", "enabled": false}],
                "advanced.hyprland": {"misc.vrr": 1, "a.b.c": "x"},
                "keybinds.overrides": {"a": {"disabled": true}, "b": {"keys": "SUPER + SHIFT + T"}},
                "keybinds.custom": [{"id": "custom.x", "keys": "MOD5 + F1", "action": {"type": "exec"}}],
                "sound.disabledCards": ["alsa_card.x"], "bar.layout": {"end": []}, "weather.location": {"lat": 1, "lon": 2.5},
                "apps.rules": [{"match": "kitty", "workspace": "special:term", "size": "800x600", "monitor": "DP-1"}, {"match": "x", "workspace": 3}],
                "env.extra": {"A_1": "x"}
            })),
            Vec::<String>::new()
        );
    }

    #[test]
    fn bad_settings_are_named() {
        let found = problems(json!({
            "idle.lockAfter": 600, "idle.screenOffAfter": 300, "idle.suspendAfter": 30, "nightlight.start": "25:00", "nightlight.end": "7:5",
            "keyboard.layouts": [{"layout": "USA"}, "us"],
            "displays.managed": true, "displays.monitors": [{"name": "DP-1", "enabled": false}, {"enabled": false}],
            "advanced.hyprland": {"bad name": 1, "misc.vrr": [1]},
            "keybinds.overrides": {"x": {"keys": "SUPER + ; rm -rf"}, "y": "SUPER + T", "z": {"disabled": 1}},
            "keybinds.custom": [{"id": "music", "keys": "SUPER + M", "action": {"type": "launch"}}, {"id": "custom.a", "keys": "SUPER + M", "action": {"type": "eval"}}],
            "sound.eq.bands": [0, 0, 0, 0, 0, 0, 0, 0, 0, 13], "sound.disabledCards": ["a", ""],
            "apps.rules": [{"match": " "}, {"match": "a", "name": "two\nlines", "workspace": "100", "size": "big", "monitor": "DP 1"}],
            "bar.layout": {"start": ["logo", 1], "top": []}, "weather.location": {"lat": "1", "lon": 2},
            "env.extra": {"1A": "x", "B": "two\nlines", "C": 3}
        }));
        assert_eq!(
            found,
            [
                "The screen can't turn off before it locks: set \u{201c}Turn screens off\u{201d} to at least the lock time.",
                "Suspend needs at least a minute of idle time.",
                "nightlight.start: use a 24-hour time like 20:30",
                "nightlight.end: use a 24-hour time like 20:30",
                "keyboard.layouts: not a keyboard layout: {'layout': 'USA'}",
                "keyboard.layouts: not a keyboard layout: 'us'",
                "Keep at least one display turned on.",
                "displays.monitors: every display needs a name",
                "advanced.hyprland: not an option name: bad name",
                "advanced.hyprland: misc.vrr needs a plain value",
                "keybinds: invalid shortcut for x",
                "keybinds: invalid shortcut for y",
                "keybinds: invalid shortcut for z",
                "keybinds: invalid custom shortcut {'id': 'music', 'keys': 'SUPER + M', 'action': {'type': 'launch'}}",
                "keybinds: invalid custom shortcut {'id': 'custom.a', 'keys': 'SUPER + M', 'action': {'type': 'eval'}}",
                "sound.eq.bands: needs 10 gains between -12 and 12 dB",
                "sound.disabledCards: needs card names",
                "apps.rules: every rule needs a window class to match: {'match': ' '}",
                "apps.rules: names and titles must be a single line: two\nlines",
                "apps.rules: not a workspace: 100",
                "apps.rules: size must look like 1200x800: big",
                "apps.rules: not a display name: DP 1",
                "bar.layout: needs start / center / end lists of module names",
                "weather.location: needs numeric lat and lon (or {} for automatic)",
                "env.extra: invalid variable 1A",
                "env.extra: invalid variable B",
                "env.extra: invalid variable C",
            ]
        );
    }
}
