//! Theme renderer.
//!
//! Reads a theme's colors.toml (Omarchy-compatible schema), derives missing colors, and
//! renders every *.tpl template into the current-theme directory.
//!
//! Template tokens:
//!   {{ key }}              "#rrggbb"
//!   {{ key_strip }}        "rrggbb"
//!   {{ key_rgb }}          "r,g,b"
//!   {{ mix a b 35% }}      a blended toward b (also mix_strip / mix_rgb)
//!   {{ hypr_gradient key fallback }}   Hyprland Lua color value (string or gradient table)
//!
//! System Settings tokens: {{ font_ui }} {{ font_ui_size }} {{ font_mono }}
//! {{ font_mono_size }}; the accent and icon theme can be overridden too.

use crate::{paths, compat, settings, sys, Res};
use regex::Regex;
use serde_json::{json, Map, Value};
use std::collections::HashSet;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::sync::LazyLock;

const USAGE: &str = "\
Usage: theme render <theme_dir> <out_dir> <template_dir>...
       theme colors <theme_dir>          (print resolved palette as JSON)
       theme overrides <theme_dir> <template_dir>...   (the theme's own config files, one per line)
       theme list <themes_dir>...        (JSON summary of every theme)
       theme save <theme_dir> '<json>' [<base_theme_dir>]   (custom theme: colors.toml + preview)
       theme from-image <image> [dark|light]                (a palette taken from a picture)";

type Palette = Map<String, Value>;

use crate::sys::re;

static HEX: LazyLock<Regex> = LazyLock::new(|| re(r"^#?[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$"));
static HEX_BODY: LazyLock<Regex> = LazyLock::new(|| re(r"^[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$"));
/// The window borders may be gradients; every other key of colors.toml is one plain color.
const GRADIENT_KEYS: [&str; 2] = ["hyprland_active_border", "hyprland_inactive_border"];
/// One word of a gradient: hex, rgb()/rgba(), another palette key, or an angle
/// ("rgba(26a269ee) accent 45deg"). Anything else is refused: palette values end up in
/// Hyprland's Lua config and, unquoted, in fish's and kitty's, so a theme must never be able
/// to smuggle code in.
static SPEC_WORD: LazyLock<Regex> = LazyLock::new(|| {
    re(r"^(?:#?[0-9a-fA-F]{6}([0-9a-fA-F]{2})?|rgba?\((?:[0-9a-fA-F]{6}(?:[0-9a-fA-F]{2})?|\s*\d{1,3}\s*,\s*\d{1,3}\s*,\s*\d{1,3}\s*(?:,\s*[\d.]+\s*)?)\)|[a-z][a-z0-9_]*|-?\d+(?:\.\d+)?deg)$")
});
static KEY_NAME: LazyLock<Regex> = LazyLock::new(|| re(r"^[a-z][a-z0-9_]*$"));
static MODE: LazyLock<Regex> = LazyLock::new(|| re(r"^[a-z]+$"));
static ANGLE: LazyLock<Regex> = LazyLock::new(|| re(r"^-?\d+(\.\d+)?deg$"));
static TOKEN: LazyLock<Regex> = LazyLock::new(|| re(r"\{\{\s*([^}]+?)\s*\}\}"));
static SWATCH: LazyLock<Regex> = LazyLock::new(|| re(r"^\s*(\d+):.*?(#[0-9A-Fa-f]{6})"));

/// Files a theme may ship to replace a rendered template. They're code (hyprlock and
/// starship run commands, hyprland.lua is Lua), so only built-in themes and ones you trust
/// use them.
const TRUST_MARK: &str = ".hyprazur-trusted";

/// A path as text, tidied the way the Python backend printed it ("a//b/" is "a/b").
fn tidy(path: &str) -> PathBuf {
    let p: PathBuf = Path::new(path).components().collect();
    if p.as_os_str().is_empty() { PathBuf::from(".") } else { p }
}

use crate::sys::text;

fn read(path: &Path) -> Res<String> {
    fs::read_to_string(path).map_err(|e| format!("{}: {e}", path.display()))
}

/// Hyprland and kitty read these files live: replace them in one step.
fn write(path: &Path, content: &str) -> Res<()> {
    sys::write_atomic(path, content.as_bytes())
}

// ---------------------------------------------------------------- colors --

fn norm(color: &str) -> String {
    let color = color.trim();
    if HEX.is_match(color) {
        let body = color.trim_start_matches('#');
        return format!("#{}", body[..6].to_lowercase());
    }
    color.to_string()
}

fn to_rgb(color: &str) -> Res<(u8, u8, u8)> {
    let h = color.trim_start_matches('#');
    if !HEX_BODY.is_match(h) {
        return Err(format!("not a hex color: {color}"));
    }
    let byte = |i: usize| u8::from_str_radix(&h[i..i + 2], 16).unwrap_or(0);
    Ok((byte(0), byte(2), byte(4)))
}

fn rgb_text(color: &str) -> Res<String> {
    let (r, g, b) = to_rgb(color)?;
    Ok(format!("{r},{g},{b}"))
}

fn mix(a: &str, b: &str, amount: f64) -> Res<String> {
    let (a, b) = (to_rgb(a)?, to_rgb(b)?);
    let blend = |x: u8, y: u8| compat::round(f64::from(x) * (1.0 - amount) + f64::from(y) * amount) as i64;
    Ok(format!("#{:02x}{:02x}{:02x}", blend(a.0, b.0), blend(a.1, b.1), blend(a.2, b.2)))
}

fn parse_amount(text: &str) -> Res<f64> {
    let (number, scale) = match text.strip_suffix('%') {
        Some(_) => (text.trim_end_matches('%'), 100.0),
        None => (text, 1.0),
    };
    number.trim().parse::<f64>().map(|n| n / scale).map_err(|_| format!("not an amount: {text}"))
}

/// A palette value as safe text, or an error (see SPEC_WORD).
fn check_value(key: &str, value: &str) -> Res<String> {
    if !KEY_NAME.is_match(key) {
        return Err(format!("{key}: not a palette key name"));
    }
    let words: Vec<&str> = value.split_whitespace().collect();
    let plain = words.join(" ");
    let fits = match key {
        "mode" => MODE.is_match(&plain),
        _ if GRADIENT_KEYS.contains(&key) => !words.is_empty() && plain.len() <= 200 && words.iter().all(|w| SPEC_WORD.is_match(w)),
        _ => HEX.is_match(&plain),
    };
    // Control characters: a line break would start a line of its own in a generated file.
    if !fits || value.chars().any(char::is_control) {
        return Err(format!("{key}: not a color: {value:?}"));
    }
    Ok(norm(&plain))
}

/// Built-in themes, and ones you marked with `hyprazur theme trust <name>`.
fn trusted(theme_dir: &Path) -> bool {
    let real = |p: &Path| fs::canonicalize(p).unwrap_or_else(|_| p.to_path_buf());
    real(theme_dir).starts_with(real(&paths::hyprazur().join("themes"))) || theme_dir.join(TRUST_MARK).is_file()
}

fn color<'a>(c: &'a Palette, key: &str) -> Res<&'a str> {
    match c.get(key) {
        Some(Value::String(s)) => Ok(s),
        Some(_) => Err(format!("{key}: not a color")),
        None => Err(format!("the theme has no '{key}' color")),
    }
}

fn value(c: &Palette, key: &str) -> Res<Value> {
    c.get(key).cloned().ok_or_else(|| format!("the theme has no '{key}' color"))
}

/// Set a color the theme left out (or left empty).
fn default(c: &mut Palette, key: &str, value: impl Into<Value>) {
    if c.get(key).is_none_or(|v| v == "") {
        c.insert(key.to_string(), value.into());
    }
}

pub fn load_palette(theme_dir: &Path, with_settings: bool) -> Res<Palette> {
    let file = theme_dir.join("colors.toml");
    let raw: toml::Table = read(&file)?.parse().map_err(|e| format!("{}: {e}", file.display()))?;
    let mut c = Palette::new();
    for (key, v) in raw {
        let v = match v {
            toml::Value::Table(_) => continue,
            toml::Value::String(s) => Value::String(check_value(&key, &s)?),
            toml::Value::Integer(i) => Value::from(i),
            toml::Value::Float(f) => Value::from(f),
            _ => return Err(format!("{key}: not a color")),
        };
        c.insert(key, v);
    }

    // Legacy colorN aliases (alacritty-style palettes).
    const LEGACY: [(&str, &str); 14] = [
        ("color0", "black"), ("color1", "red"), ("color2", "green"), ("color3", "yellow"), ("color4", "blue"),
        ("color5", "magenta"), ("color6", "cyan"), ("color7", "white"), ("color9", "bright_red"),
        ("color10", "bright_green"), ("color11", "bright_yellow"), ("color12", "bright_blue"),
        ("color13", "bright_magenta"), ("color14", "bright_cyan"),
    ];
    for (src, dst) in LEGACY {
        if let (Some(v), false) = (c.get(src).cloned(), c.contains_key(dst)) {
            c.insert(dst.to_string(), v);
        }
    }
    if let Some(v) = c.get("purple").cloned() {
        default(&mut c, "magenta", v);
    }
    if let Some(v) = c.get("bright_purple").cloned() {
        default(&mut c, "bright_magenta", v);
    }

    // `a`, or `b` when the theme doesn't have `a`.
    let or = |c: &Palette, a: &str, b: Value| c.get(a).cloned().unwrap_or(b);
    default(&mut c, "mode", "dark");
    let fg = value(&c, "foreground")?;
    let bg = value(&c, "background")?;
    let v = or(&c, "color7", fg.clone());
    default(&mut c, "light_foreground", v);
    let v = or(&c, "color15", fg.clone());
    default(&mut c, "bright_foreground", v);
    let v = or(&c, "color0", bg.clone());
    default(&mut c, "lighter_background", v);
    let v = or(&c, "color8", fg.clone());
    default(&mut c, "dark_foreground", v);
    let v = or(&c, "color8", value(&c, "dark_foreground")?);
    default(&mut c, "muted", v);
    let v = or(&c, "selection_background", or(&c, "color8", bg.clone()));
    default(&mut c, "selection", v);
    let v = value(&c, "selection")?;
    default(&mut c, "selection_background", v);
    let v = value(&c, "bright_foreground")?;
    default(&mut c, "selection_foreground", v);
    let v = or(&c, "blue", fg.clone());
    default(&mut c, "accent", v);
    let v = or(&c, "yellow", fg.clone());
    default(&mut c, "orange", v);
    let v = mix(color(&c, "orange")?, "#000000", 0.5)?;
    default(&mut c, "brown", v);
    let v = mix(color(&c, "background")?, "#000000", 0.25)?;
    default(&mut c, "dark_background", v);
    let v = mix(color(&c, "background")?, "#000000", 0.5)?;
    default(&mut c, "darker_background", v);
    for name in ["red", "yellow", "green", "cyan", "blue", "magenta"] {
        let v = value(&c, "accent")?;
        default(&mut c, name, v);
        let v = mix(color(&c, name)?, "#ffffff", 0.2)?;
        default(&mut c, &format!("bright_{name}"), v);
    }
    let v = value(&c, "bright_foreground")?;
    c.insert("cursor".into(), v);
    let mode = value(&c, "mode")?;
    c.insert("theme_type".into(), mode.clone());
    // Non-color helpers for templates.
    c.insert("icon_theme".into(), if mode == "light" { "Papirus-Light" } else { "Papirus-Dark" }.into());
    c.insert("theme_dir".into(), text(&paths::state().join("current/theme")).into());
    // Defaults for the settings tokens, so templates render without System Settings too.
    for (key, v) in [
        ("font_ui", "Noto Sans"), ("font_ui_size", "11"), ("font_mono", "JetBrainsMono Nerd Font"), ("font_mono_size", "11"),
        ("mangohud_position", "top-left"), ("mangohud_font_size", "20"), ("mangohud_alpha", "0.6"),
        ("mangohud_toggle", "Shift_R+F12"), ("mangohud_fps_limit", ""),
        ("mangohud_metrics", "gpu_stats\ngpu_temp\ncpu_stats\ncpu_temp\nvram\nram\nfps\nframetime\nframe_timing"),
    ] {
        c.insert(key.into(), v.into());
    }
    if with_settings {
        let mut tokens = settings::theme_tokens().unwrap_or_default();
        if let Some(Value::String(accent)) = tokens.remove("accent_override") {
            if let (false, Some(v)) = (accent.is_empty(), c.get(&accent).cloned()) {
                c.insert("accent".into(), v);
            }
        }
        if let Some(icon) = tokens.remove("icon_theme_override").filter(compat::truthy) {
            c.insert("icon_theme".into(), icon);
        }
        c.extend(tokens);
    }
    Ok(c)
}

// ------------------------------------------------------------- templates --

fn hypr_color(value: &str) -> String {
    let value = norm(value);
    match value.strip_prefix('#') {
        Some(hex) => format!("\"rgb({hex})\""),
        None => format!("\"{value}\""),
    }
}

fn hypr_gradient(c: &Palette, key: &str, fallback: &str) -> Res<String> {
    let found = [key, fallback].into_iter().find_map(|k| c.get(k).filter(|v| compat::truthy(v)));
    let spec = found.map_or_else(|| fallback.to_string(), compat::str);
    // A fallback may itself be a multi-color spec such as "accent green 45deg".
    let (mut colors, mut angle) = (Vec::new(), None);
    for part in spec.split_whitespace() {
        if ANGLE.is_match(part) {
            angle = Some(&part[..part.len() - 3]);
        } else if c.contains_key(part) {
            colors.push(hypr_color(color(c, part)?));
        } else {
            colors.push(hypr_color(part));
        }
    }
    if colors.len() <= 1 {
        return Ok(colors.pop().unwrap_or_else(|| hypr_color(&spec)));
    }
    let mut out = format!("{{ colors = {{ {} }}", colors.join(", "));
    if let Some(angle) = angle {
        out += &format!(", angle = {angle}");
    }
    Ok(out + " }")
}

fn resolve(c: &Palette, expr: &str) -> Res<String> {
    let parts: Vec<&str> = expr.split_whitespace().collect();
    let Some(&head) = parts.first() else {
        return Err("empty template token".into());
    };
    if matches!(head, "mix" | "mix_strip" | "mix_rgb") && parts.len() == 4 {
        let value = mix(color(c, parts[1])?, color(c, parts[2])?, parse_amount(parts[3])?)?;
        return match head {
            "mix_strip" => Ok(value[1..].to_string()),
            "mix_rgb" => rgb_text(&value),
            _ => Ok(value),
        };
    }
    if head == "hypr_gradient" {
        let key = parts.get(1).ok_or("hypr_gradient needs a color name")?;
        let fallback = parts[2..].join(" ");
        return hypr_gradient(c, key, if fallback.is_empty() { "accent" } else { &fallback });
    }
    if let Some(v) = c.get(head) {
        return Ok(compat::str(v));
    }
    if let Some(base) = head.strip_suffix("_strip").filter(|b| c.contains_key(*b)) {
        return Ok(color(c, base)?.chars().skip(1).collect());
    }
    if let Some(base) = head.strip_suffix("_rgb").filter(|b| c.contains_key(*b)) {
        return rgb_text(color(c, base)?);
    }
    Err(format!("unknown template token: {expr}"))
}

fn fill(c: &Palette, template: &str) -> Res<String> {
    let mut out = String::with_capacity(template.len());
    let mut last = 0;
    for m in TOKEN.captures_iter(template) {
        let whole = m.get(0).expect("match");
        out.push_str(&template[last..whole.start()]);
        out.push_str(&resolve(c, &m[1])?);
        last = whole.end();
    }
    out.push_str(&template[last..]);
    Ok(out)
}

/// The names (without ".tpl") of a directory's templates, sorted.
fn templates(dir: &Path) -> Vec<String> {
    let mut names: Vec<String> = fs::read_dir(dir)
        .into_iter()
        .flatten()
        .flatten()
        .filter_map(|e| e.file_name().to_str().and_then(|n| n.strip_suffix(".tpl")).map(str::to_string))
        .filter(|n| !n.is_empty())
        .collect();
    names.sort();
    names
}

fn render(theme_dir: &Path, out_dir: &Path, template_dirs: &[PathBuf]) -> Res<()> {
    let c = load_palette(theme_dir, true)?;
    fs::create_dir_all(out_dir).map_err(|e| format!("{}: {e}", out_dir.display()))?;
    let own_files = trusted(theme_dir);
    let mut seen = HashSet::new();
    // Earlier template dirs win (user overrides first).
    for tdir in template_dirs.iter().filter(|d| d.is_dir()) {
        for name in templates(tdir) {
            if !seen.insert(name.clone()) {
                continue;
            }
            let own = theme_dir.join(&name);
            let content = if own_files && own.is_file() {
                // A (trusted) theme's hand-written file beats the template.
                read(&own)?
            } else {
                fill(&c, &read(&tdir.join(format!("{name}.tpl")))?)?
            };
            write(&out_dir.join(&name), &content)?;
        }
    }
    write(&out_dir.join("colors.json"), &(compat::dumps(&Value::Object(c), Some(2)) + "\n"))
}

/// Files in a theme that would replace rendered templates (what `theme trust` approves).
fn overrides(theme_dir: &Path, template_dirs: &[PathBuf]) -> Vec<String> {
    let mut names: Vec<String> = template_dirs.iter().filter(|d| d.is_dir()).flat_map(|d| templates(d)).collect();
    names.sort();
    names.dedup();
    names.retain(|n| theme_dir.join(n).is_file());
    names
}

fn sorted_entries(dir: &Path) -> Vec<PathBuf> {
    let mut entries: Vec<PathBuf> = fs::read_dir(dir).into_iter().flatten().flatten().map(|e| e.path()).collect();
    entries.sort();
    entries
}

/// Name, mode, key colors and preview image of every theme (user dirs first).
fn list(dirs: &[PathBuf]) -> Value {
    let mut seen = HashSet::new();
    let mut out = Vec::new();
    for base in dirs.iter().filter(|d| d.is_dir()) {
        for d in sorted_entries(base) {
            let Some(name) = d.file_name().and_then(|n| n.to_str()).map(str::to_string) else { continue };
            if seen.contains(&name) || !d.join("colors.toml").is_file() {
                continue;
            }
            seen.insert(name.clone());
            let Ok(c) = load_palette(&d, false) else { continue };
            let mut colors = Map::new();
            for key in ["background", "foreground", "accent", "red", "green", "yellow", "blue", "magenta"] {
                colors.insert(key.into(), c.get(key).cloned().unwrap_or(Value::Null));
            }
            let preview = ["preview.png", "preview.jpg"]
                .iter()
                .map(|n| d.join(n))
                .find(|p| p.is_file())
                .or_else(|| sorted_entries(&d.join("backgrounds")).into_iter().find(|p| p.is_file()))
                .map(|p| text(&p))
                .unwrap_or_default();
            out.push(json!({
                "name": name,
                "mode": c.get("mode").cloned().unwrap_or_else(|| "dark".into()),
                "colors": colors,
                "preview": preview,
                // Themes in the first directory (~/.config/hyprazur/themes) are yours: editable.
                "custom": *base == dirs[0] && dirs.len() > 1,
            }));
        }
    }
    Value::Array(out)
}

// ---------------------------------------------------------- custom themes --

/// What a custom theme stores, in colors.toml order. Shades left empty are derived.
const THEME_KEYS: [&str; 17] = [
    "mode", "accent", "selection", "muted",
    "background", "dark_background", "darker_background", "lighter_background",
    "foreground", "light_foreground",
    "red", "orange", "yellow", "green", "cyan", "blue", "magenta",
];

/// A new colors.toml with these colors.
fn new_colors(colors: &[(&str, Option<String>)]) -> String {
    let mut lines = vec!["# Made with System Settings > Appearance > Create a theme.".to_string()];
    for (key, color) in colors {
        lines.extend(color.as_ref().map(|color| format!("{key} = \"{color}\"")));
        if *key == "mode" {
            lines.push(String::new());
        }
    }
    lines.join("\n") + "\n"
}

/// The colors.toml of a theme that exists with these colors changed (None: taken out, so it is
/// derived again). What the theme editor doesn't know stays: other keys, comments, the order.
fn changed_colors(text: &str, colors: &[(&str, Option<String>)]) -> Res<String> {
    let mut doc: toml_edit::DocumentMut = text.parse().map_err(|e| format!("{e}"))?;
    for (key, color) in colors {
        let Some(color) = color else {
            doc.remove(key);
            continue;
        };
        let mut new = toml_edit::Value::from(color.as_str());
        if let Some(old) = doc.get(key).and_then(|item| item.as_value()) {
            *new.decor_mut() = old.decor().clone();
        }
        doc[*key] = toml_edit::Item::Value(new);
    }
    Ok(doc.to_string())
}

/// Write a custom theme (colors.toml, preview.png); borrow the base theme's wallpapers if it has none.
fn save(theme_dir: &Path, data: &Value, base: Option<&Path>) -> Res<Value> {
    let data = data.as_object().ok_or("the theme must be a JSON object")?;
    let mut colors: Vec<(&str, Option<String>)> = Vec::new();
    for key in THEME_KEYS {
        let v = data.get(key).unwrap_or(&Value::Null);
        colors.push((key, if key == "mode" {
            Some(if v == "light" { "light" } else { "dark" }.to_string())
        } else if v.is_null() || v == "" {
            None
        } else {
            let v = compat::str(v);
            if !HEX.is_match(&v) {
                return Err(format!("{key}: not a color: {v}"));
            }
            Some(norm(&v))
        }));
    }
    fs::create_dir_all(theme_dir).map_err(|e| format!("{}: {e}", theme_dir.display()))?;
    let file = theme_dir.join("colors.toml");
    let content = match fs::read_to_string(&file) {
        Ok(old) => match changed_colors(&old, &colors) {
            Ok(changed) => changed,
            Err(_) => {
                // Not readable as TOML: start over, and keep it to look things up in.
                write(&theme_dir.join("colors.toml.old"), &old)?;
                new_colors(&colors)
            }
        },
        Err(_) => new_colors(&colors),
    };
    write(&file, &content)?;
    let bgs = theme_dir.join("backgrounds");
    if let (false, Some(base_bgs)) = (bgs.exists(), base.map(|b| b.join("backgrounds")).filter(|b| b.is_dir())) {
        let target = std::path::absolute(&base_bgs).unwrap_or(base_bgs);
        std::os::unix::fs::symlink(&target, &bgs).map_err(|e| format!("{}: {e}", bgs.display()))?;
    }
    make_preview(theme_dir)?;
    Ok(json!({"ok": true, "dir": text(theme_dir)}))
}

/// A small picture of the palette for the theme picker: a window on the background, accent and colors.
fn make_preview(theme_dir: &Path) -> Res<()> {
    let c = load_palette(theme_dir, false)?;
    if sys::which("magick").is_none() {
        return Ok(());
    }
    let mut args: Vec<String> = vec!["-size".into(), "320x200".into(), format!("xc:{}", color(&c, "background")?)];
    let mut draw = |key: &str, shape: String| -> Res<()> {
        args.extend(["-fill".into(), color(&c, key)?.to_string(), "-draw".into(), shape]);
        Ok(())
    };
    draw("dark_background", "rectangle 0,0 320,22".into())?;
    draw("lighter_background", "roundrectangle 24,40 296,176 10,10".into())?;
    draw("accent", "roundrectangle 40,56 132,68 4,4".into())?;
    draw("foreground", "roundrectangle 40,80 250,88 3,3".into())?;
    draw("light_foreground", "roundrectangle 40,98 220,104 3,3".into())?;
    draw("light_foreground", "roundrectangle 40,112 190,118 3,3".into())?;
    draw("accent", "roundrectangle 210,146 282,166 8,8".into())?;
    for (i, key) in ["red", "orange", "yellow", "green", "cyan", "blue", "magenta"].into_iter().enumerate() {
        let x = 40 + i * 20;
        draw(key, format!("circle {x},156 {},156", x + 6))?;
    }
    args.push(text(&theme_dir.join("preview.png")));
    // The picture is a nicety: a theme without one still works.
    let _ = sys::run("magick", &args, 20);
    Ok(())
}

// ----------------------------------------------------- colors from a picture --

const ONE_THIRD: f64 = 1.0 / 3.0;
const ONE_SIXTH: f64 = 1.0 / 6.0;
const TWO_THIRD: f64 = 2.0 / 3.0;

/// (hue 0-1, lightness, saturation) of a color, as Python's colorsys.rgb_to_hls.
fn rgb_to_hls(r: f64, g: f64, b: f64) -> (f64, f64, f64) {
    let maxc = r.max(g).max(b);
    let minc = r.min(g).min(b);
    let sumc = maxc + minc;
    let rangec = maxc - minc;
    let l = sumc / 2.0;
    if minc == maxc {
        return (0.0, l, 0.0);
    }
    let s = if l <= 0.5 { rangec / sumc } else { rangec / (2.0 - maxc - minc) };
    let rc = (maxc - r) / rangec;
    let gc = (maxc - g) / rangec;
    let bc = (maxc - b) / rangec;
    let h = if r == maxc {
        bc - gc
    } else if g == maxc {
        2.0 + rc - bc
    } else {
        4.0 + gc - rc
    };
    ((h / 6.0).rem_euclid(1.0), l, s)
}

fn hls_to_rgb(h: f64, l: f64, s: f64) -> (f64, f64, f64) {
    if s == 0.0 {
        return (l, l, l);
    }
    let m2 = if l <= 0.5 { l * (1.0 + s) } else { l + s - (l * s) };
    let m1 = 2.0 * l - m2;
    let v = |hue: f64| {
        let hue = hue.rem_euclid(1.0);
        if hue < ONE_SIXTH {
            m1 + (m2 - m1) * hue * 6.0
        } else if hue < 0.5 {
            m2
        } else if hue < TWO_THIRD {
            m1 + (m2 - m1) * (TWO_THIRD - hue) * 6.0
        } else {
            m1
        }
    };
    (v(h + ONE_THIRD), v(h), v(h - ONE_THIRD))
}

/// A color of the picture: how many pixels have it, its hue (degrees), lightness, saturation.
#[derive(Clone, Copy)]
struct Swatch {
    n: f64,
    h: f64,
    l: f64,
    s: f64,
}

/// The first item with the highest score.
fn best(items: &[Swatch], score: impl Fn(&Swatch) -> f64) -> Option<Swatch> {
    let mut top: Option<(f64, Swatch)> = None;
    for w in items {
        let value = score(w);
        if top.is_none_or(|(high, _)| value > high) {
            top = Some((value, *w));
        }
    }
    top.map(|(_, w)| w)
}

fn hex_of(h: f64, l: f64, s: f64) -> String {
    let (r, g, b) = hls_to_rgb(h.rem_euclid(360.0) / 360.0, l.clamp(0.0, 1.0), s.clamp(0.0, 1.0));
    let byte = |x: f64| compat::round(x * 255.0) as i64;
    format!("#{:02x}{:02x}{:02x}", byte(r), byte(g), byte(b))
}

/// The palette for a list of the picture's colors (see `from_image`).
fn palette_from(swatches: &[Swatch], mode: &str) -> Res<Value> {
    let base = best(swatches, |w| w.n).ok_or("couldn't read colors from that picture")?;
    let total: f64 = swatches.iter().map(|w| w.n).sum();
    let dark = mode != "light";

    // Base tone: the most common color, toned way down.
    let tint = base.s.min(0.35);
    let bg = (base.h, if dark { 0.13 } else { 0.95 }, tint * 0.6);
    // Accent: colorful and reasonably common.
    let mut vivid: Vec<Swatch> = swatches.iter().filter(|w| w.s > 0.25 && 0.2 < w.l && w.l < 0.85).copied().collect();
    if vivid.is_empty() {
        vivid = swatches.to_vec();
    }
    let acc = best(&vivid, |w| w.s * (0.3 + w.n / total).powf(0.5)).unwrap_or(base);
    let text_l = if dark { 0.70 } else { 0.42 }; // lightness for colors read against the background
    let weight: f64 = vivid.iter().map(|w| w.n).sum();
    let sat_avg = vivid.iter().map(|w| w.s * w.n).sum::<f64>() / weight.max(1.0);

    let hue_color = |target: f64| {
        let near = |w: &&Swatch| {
            let d = (w.h - target).abs();
            d.min(360.0 - d) < 28.0 && w.s > 0.2
        };
        let close: Vec<Swatch> = vivid.iter().filter(near).copied().collect();
        match best(&close, |w| w.n) {
            Some(w) => hex_of(w.h, text_l, w.s.clamp(0.45, 0.75)),
            None => hex_of(target, text_l, sat_avg.clamp(0.45, 0.7)),
        }
    };

    let mut p = Map::new();
    let mut set = |key: &str, v: String| p.insert(key.to_string(), v.into());
    set("mode", if dark { "dark" } else { "light" }.into());
    set("background", hex_of(bg.0, bg.1, bg.2));
    set("dark_background", hex_of(bg.0, bg.1 - 0.04, bg.2));
    set("darker_background", hex_of(bg.0, bg.1 - if dark { 0.07 } else { 0.08 }, bg.2));
    set("lighter_background", hex_of(bg.0, if dark { bg.1 + 0.06 } else { bg.1 - 0.06 }, bg.2));
    set("foreground", hex_of(bg.0, if dark { 0.86 } else { 0.2 }, tint.min(0.25)));
    set("light_foreground", hex_of(bg.0, if dark { 0.66 } else { 0.38 }, tint.min(0.2)));
    set("muted", hex_of(bg.0, if dark { 0.32 } else { 0.7 }, tint.min(0.2)));
    set("selection", hex_of(bg.0, if dark { 0.24 } else { 0.84 }, bg.2));
    set("accent", hex_of(acc.h, text_l, acc.s.clamp(0.5, 0.8)));
    for (name, target) in [("red", 0.0), ("orange", 28.0), ("yellow", 48.0), ("green", 110.0), ("cyan", 175.0), ("blue", 215.0), ("magenta", 300.0)] {
        set(name, hue_color(target));
    }
    Ok(Value::Object(p))
}

/// The colors in ImageMagick's histogram text ("  1234: (r,g,b) #RRGGBB ...").
fn swatches(histogram: &str) -> Vec<Swatch> {
    let mut out = Vec::new();
    for line in histogram.lines() {
        let Some(m) = SWATCH.captures(line) else { continue };
        let (Ok(n), Ok((r, g, b))) = (m[1].parse::<f64>(), to_rgb(&m[2])) else { continue };
        let (h, l, s) = rgb_to_hls(f64::from(r) / 255.0, f64::from(g) / 255.0, f64::from(b) / 255.0);
        out.push(Swatch { n, h: h * 360.0, l, s });
    }
    out
}

/// A palette from a picture: background and text from its dominant tone, the accent from its
/// most striking color, and the terminal colors from its hues (made up where it has none).
fn from_image(image: &str, mode: &str) -> Res<Value> {
    sys::with_plain_name(Path::new(image), |picture| {
        let args = [format!("{}[0]", text(picture)), "-resize".into(), "200x200".into(), "-colors".into(), "32".into(),
                "-format".into(), "%c".into(), "histogram:info:-".into()];
        palette_from(&swatches(&sys::run("magick", &args, 60)?), mode)
    })
}

// ------------------------------------------------------------------ main --

fn command(args: &[String]) -> Res<Option<String>> {
    let dirs = |from: usize| -> Vec<PathBuf> { args[from..].iter().map(|p| tidy(p)).collect() };
    let cmd = args.first().map(String::as_str).unwrap_or("");
    Ok(Some(match (cmd, args.len()) {
        ("save", 3..) => {
            let data: Value = serde_json::from_str(&args[2]).map_err(|e| format!("not JSON: {e}"))?;
            let base = args.get(3).map(|p| tidy(p));
            compat::dumps(&save(&tidy(&args[1]), &data, base.as_deref())?, None)
        }
        ("from-image", 2..) => compat::dumps(&from_image(&text(&tidy(&args[1])), args.get(2).map_or("dark", String::as_str))?, None),
        ("render", 3..) => {
            render(&tidy(&args[1]), &tidy(&args[2]), &dirs(3))?;
            return Ok(Some(String::new()));
        }
        ("list", 1..) => compat::dumps(&list(&dirs(1)), None),
        ("overrides", 2..) => overrides(&tidy(&args[1]), &dirs(2)).join("\n"),
        ("colors", 2) => compat::dumps(&Value::Object(load_palette(&tidy(&args[1]), false)?), Some(2)),
        _ => return Ok(None),
    }))
}

pub fn main(args: &[String]) -> ExitCode {
    match command(args) {
        Ok(Some(out)) if out.is_empty() && args.first().is_some_and(|c| c == "render") => ExitCode::SUCCESS,
        Ok(Some(out)) => {
            println!("{out}");
            ExitCode::SUCCESS
        }
        Ok(None) => {
            eprintln!("{USAGE}");
            ExitCode::from(2)
        }
        Err(message) => {
            eprintln!("hyprazur theme: {message}");
            ExitCode::FAILURE
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A throwaway directory, removed when the test ends.
    struct Scratch(PathBuf);

    impl Scratch {
        fn new(name: &str) -> Self {
            let dir = std::env::temp_dir().join(format!("hyprazur-core-{}-{name}", std::process::id()));
            let _ = fs::remove_dir_all(&dir);
            fs::create_dir_all(&dir).unwrap();
            Scratch(dir)
        }

        /// A small theme: `extra` is added to its colors.toml, `files` are written beside it.
        fn theme(&self, extra: &str, files: &[(&str, &str)]) -> PathBuf {
            let d = self.0.join("mine");
            fs::create_dir_all(&d).unwrap();
            let colors = format!("mode = \"dark\"\nbackground = \"#101010\"\nforeground = \"#eeeeee\"\naccent = \"#7fbbb3\"\n{extra}");
            fs::write(d.join("colors.toml"), colors).unwrap();
            for (name, content) in files {
                fs::write(d.join(name), content).unwrap();
            }
            d
        }
    }

    impl Drop for Scratch {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    #[test]
    fn every_built_in_theme_loads() {
        let themes = Path::new(env!("CARGO_MANIFEST_DIR")).join("../themes");
        let mut loaded = 0;
        for d in sorted_entries(&themes) {
            if d.join("colors.toml").is_file() {
                load_palette(&d, false).unwrap_or_else(|e| panic!("{}: {e}", d.display()));
                loaded += 1;
            }
        }
        assert!(loaded >= 20, "only {loaded} themes found in {}", themes.display());
    }

    #[test]
    fn gradient_specs_are_allowed() {
        let s = Scratch::new("gradient");
        let c = load_palette(&s.theme("hyprland_active_border = \"rgba(26a269ee) accent 45deg\"\n", &[]), false).unwrap();
        assert_eq!(c["hyprland_active_border"], "rgba(26a269ee) accent 45deg");
        assert_eq!(
            resolve(&c, "hypr_gradient hyprland_active_border accent").unwrap(),
            "{ colors = { \"rgba(26a269ee)\", \"rgb(7fbbb3)\" }, angle = 45 }"
        );
        assert_eq!(resolve(&c, "hypr_gradient no_such_key accent").unwrap(), "\"rgb(7fbbb3)\"");
    }

    #[test]
    fn code_in_a_color_is_refused() {
        let s = Scratch::new("evil");
        let evil = "hyprland_active_border = 'x\"..os.execute(\"touch /tmp/pwned\")..\"'\n";
        assert!(load_palette(&s.theme(evil, &[]), false).is_err());
        assert!(load_palette(&s.theme("accent = true\n", &[]), false).is_err());
        assert!(load_palette(&s.theme("\"Bad Key\" = \"#ffffff\"\n", &[]), false).is_err());
        // A line break would start a line of its own in fish.fish and kitty.conf; words and
        // gradients are only for the borders.
        for evil in [
            r##"red = "#ff0000\nblue""##, r##"red = "#ff0000\n""##, r##"red = "\n#ff0000""##, r##"red = "#ff0000\r""##, r##"red = "blue\nmagenta""##,
            r##"red = "#ff0000\tblue""##, r##"red = "#ff0000\u0000""##, r##"red = "#ff0000\u0085""##, r##"red = "blue""##, r##"red = "#ff0000 #00ff00""##,
            r##"red = "45deg""##, r##"red = "rgba(26a269ee)""##, r##"red = """##, r##"anything_else = "launch xterm""##, r##"some_mode = "word""##,
            r##"hyprland_active_border = "accent\ngreen""##, r##"hyprland_active_border = "accent green\n""##, r##"hyprland_active_border = "accent;x""##,
            r##"hyprland_inactive_border = """##,
        ] {
            assert!(load_palette(&s.theme(&format!("{evil}\n"), &[]), false).is_err(), "{evil}");
        }
        for mode in ["dark\\n", "dark\\nlight", "dark light", ""] {
            let d = s.theme("", &[]);
            fs::write(d.join("colors.toml"), format!("mode = \"{mode}\"\nbackground = \"#101010\"\nforeground = \"#eeeeee\"\n")).unwrap();
            assert!(load_palette(&d, false).is_err(), "{mode}");
        }
        assert_eq!(load_palette(&s.theme("red = \" #FF0000 \"\n", &[]), false).unwrap()["red"], "#ff0000");
    }

    #[test]
    fn editing_a_theme_keeps_what_the_editor_does_not_know() {
        let s = Scratch::new("edit");
        let d = s.theme("# mine\ncolor8 = \"#555555\"\nred = \"#aa0000\" # brick\nblue = \"#0000aa\"\nhyprland_active_border = \"accent green 45deg\"\n\n[extra]\nx = 1\n", &[]);
        let new = json!({"mode": "light", "background": "#202020", "foreground": "#eeeeee", "accent": "#7fbbb3", "red": "#bb0000", "green": "#00bb00"});
        save(&d, &new, None).unwrap();
        assert_eq!(
            fs::read_to_string(d.join("colors.toml")).unwrap(),
            "mode = \"light\"\nbackground = \"#202020\"\nforeground = \"#eeeeee\"\naccent = \"#7fbbb3\"\n# mine\ncolor8 = \"#555555\"\n\
             red = \"#bb0000\" # brick\nhyprland_active_border = \"accent green 45deg\"\ngreen = \"#00bb00\"\n\n[extra]\nx = 1\n"
        );
        // One that isn't TOML is replaced, and kept beside the new one.
        fs::write(d.join("colors.toml"), "not toml at all\n").unwrap();
        save(&d, &new, None).unwrap();
        assert_eq!(fs::read_to_string(d.join("colors.toml.old")).unwrap(), "not toml at all\n");
        assert_eq!(load_palette(&d, false).unwrap()["red"], "#bb0000");
        // A refused color changes nothing.
        assert!(save(&d, &json!({"accent": "#ff0000\n"}), None).is_err());
        assert_eq!(load_palette(&d, false).unwrap()["red"], "#bb0000");
    }

    #[test]
    fn untrusted_theme_files_are_ignored() {
        let s = Scratch::new("trust");
        let d = s.theme("", &[("hyprland.lua", "os.execute('touch /tmp/pwned')\n")]);
        let tpl = s.0.join("templates");
        fs::create_dir_all(&tpl).unwrap();
        fs::write(tpl.join("hyprland.lua.tpl"), "local accent = \"{{ accent }}\"\n").unwrap();
        let out = s.0.join("out");
        render(&d, &out, std::slice::from_ref(&tpl)).unwrap();
        assert_eq!(fs::read_to_string(out.join("hyprland.lua")).unwrap(), "local accent = \"#7fbbb3\"\n");
        fs::write(d.join(TRUST_MARK), "").unwrap();
        render(&d, &out, &[tpl]).unwrap();
        assert!(fs::read_to_string(out.join("hyprland.lua")).unwrap().contains("os.execute"));
    }

    #[test]
    fn template_tokens() {
        let s = Scratch::new("tokens");
        let c = load_palette(&s.theme("", &[]), false).unwrap();
        assert_eq!(fill(&c, "{{ accent }} {{accent_strip}} {{ accent_rgb }}").unwrap(), "#7fbbb3 7fbbb3 127,187,179");
        assert_eq!(fill(&c, "{{ mix background foreground 50% }}").unwrap(), "#7f7f7f");
        assert_eq!(fill(&c, "{{ mix_strip background foreground 0.5 }}").unwrap(), "7f7f7f");
        assert!(fill(&c, "{{ no_such_token }}").is_err());
        // Colors the theme left out are derived.
        assert_eq!(c["red"], "#7fbbb3");
        assert_eq!(c["dark_background"], "#0c0c0c");
        assert_eq!(c["icon_theme"], "Papirus-Dark");
    }

    #[test]
    fn colors_from_a_picture() {
        let histogram = "    30000: (20,30,60) #141E3C srgb(20,30,60)\n     8000: (200,60,40) #C83C28 srgb(200,60,40)\n     2000: (240,240,240) #F0F0F0 gray(240)\nnot a color line\n";
        let found = swatches(histogram);
        assert_eq!(found.len(), 3);
        let dark = palette_from(&found, "dark").unwrap();
        assert_eq!(dark["mode"], "dark");
        for key in ["background", "foreground", "accent", "red", "orange", "yellow", "green", "cyan", "blue", "magenta"] {
            assert!(HEX.is_match(dark[key].as_str().unwrap()), "{key}");
        }
        assert_eq!(palette_from(&found, "light").unwrap()["mode"], "light");
        assert!(palette_from(&[], "dark").is_err());
    }
}
