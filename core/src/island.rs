//! The island (island/, Skylight for Hyprland): what System Settings and the theme decide
//! about it, merged into its own settings file. It watches that file and applies changes live.

use crate::generate::int;
use crate::{compat, paths, Res};
use serde_json::{Map, Value};
use std::path::PathBuf;

type Settings = Map<String, Value>;
type Lines = Vec<(&'static str, String)>;

pub const UNIT: &str = "hyprazur-island.service";
/// Height of the closed island in pixels (36.67 in its source).
const PILL: i64 = 37;
/// Air above it when the bar isn't at the top.
const FREE: i64 = 8;

/// The island's own settings file, which its settings window writes too.
pub fn file() -> PathBuf {
    let base = std::env::var_os("XDG_CONFIG_HOME").map(PathBuf::from).filter(|p| p.is_absolute());
    base.unwrap_or_else(|| paths::home().join(".config")).join("Skylight/settings.txt")
}

fn need<'a>(eff: &'a Settings, key: &str) -> Res<&'a Value> {
    eff.get(key).ok_or_else(|| format!("{key} has no value"))
}

fn yes(on: bool) -> String {
    if on { "yes" } else { "no" }.into()
}

/// Where it sits: in the bar at the top, or where that would be, on the chosen monitors.
pub fn place(eff: &Settings) -> Res<Lines> {
    let height = int(need(eff, "bar.height")?)?;
    let edge = if compat::truthy(need(eff, "bar.floating")?) { int(need(eff, "bar.margin")?)? } else { 0 };
    let (top, bar) = if need(eff, "bar.position")? == "top" {
        ((edge + (height - PILL).div_euclid(2) + 1).max(0), true)
    } else {
        (FREE, false)
    };
    let clock = compat::str(need(eff, "bar.clockFormat")?);
    // Names, or `*` for every monitor. None: it follows the user.
    let monitors = need(eff, "bar.island.monitors")?.as_array().into_iter().flatten().map(compat::str);
    Ok(vec![
        ("island_monitor", monitors.collect::<Vec<_>>().join(", ")),
        ("island_top", top.to_string()),
        ("in_bar", yes(bar)),
        ("clock_hours", if twelve_hours(&clock) { "12" } else { "24" }.into()),
        ("clock_format", clock),
    ])
}

/// Is a Qt time format one of twelve hours? `H` always counts to 24, and `h` counts to 12 only
/// beside an am/pm mark (AP, A, ap or a). Text in single quotes is just text.
fn twelve_hours(format: &str) -> bool {
    let code: String = format.split('\'').step_by(2).collect();
    !code.contains('H') && code.contains('h') && code.contains(['a', 'A'])
}

type Rgb = [f64; 3];

fn rgb(hex: &str) -> Option<Rgb> {
    let hex = hex.strip_prefix('#').filter(|h| h.len() == 6 && h.bytes().all(|b| b.is_ascii_hexdigit()))?;
    let part = |at: usize| u8::from_str_radix(&hex[at..at + 2], 16).ok().map(f64::from);
    Some([part(0)?, part(2)?, part(4)?])
}

fn hex(c: Rgb) -> String {
    let [r, g, b] = c.map(|v| v.round() as u8);
    format!("#{r:02x}{g:02x}{b:02x}")
}

/// How well one color reads on another, as in shell/Commons/Theme.qml (WCAG 2.1).
fn contrast(a: Rgb, b: Rgb) -> f64 {
    let light = |c: Rgb| {
        let [r, g, b] = c.map(|v| {
            let v = v / 255.0;
            if v <= 0.03928 { v / 12.92 } else { ((v + 0.055) / 1.055).powf(2.4) }
        });
        0.2126 * r + 0.7152 * g + 0.0722 * b + 0.05
    };
    let (a, b) = (light(a), light(b));
    if a > b { a / b } else { b / a }
}

const BLACK: Rgb = [0.0; 3];
const WHITE: Rgb = [255.0; 3];

/// Moved toward black or white until it reads as an icon (3:1), as the shell's own copy is.
fn readable(c: Rgb, back: Rgb) -> Rgb {
    let to = if contrast(back, BLACK) > contrast(back, WHITE) { BLACK } else { WHITE };
    let mixed = |step: i32| {
        let t = f64::from(step) / 10.0;
        [0, 1, 2].map(|i| c[i] * (1.0 - t) + to[i] * t)
    };
    (0..10).map(mixed).find(|m| contrast(*m, back) >= 3.0).unwrap_or(to)
}

/// Text on something filled with `fill`: the theme's own, or the better of black and white.
fn on(fill: Rgb, own: [Rgb; 2]) -> Rgb {
    let best = if contrast(BLACK, fill) >= contrast(WHITE, fill) { BLACK } else { WHITE };
    own.into_iter().find(|ink| contrast(*ink, fill) >= 4.5).unwrap_or(best)
}

/// The look of the shell's panels (Theme.surfaceStrong, border and radiusLg), and its palette for
/// all that is drawn. Nothing if the theme has no such colors.
pub fn look(eff: &Settings, colors: &Value) -> Res<Lines> {
    let color = |key: &str| colors.get(key).and_then(Value::as_str).and_then(rgb);
    let named = ["accent", "red", "orange", "yellow", "green", "magenta"].map(color);
    let (Some(back), Some(ink), [Some(accent), Some(red), Some(orange), Some(yellow), Some(green), Some(magenta)]) =
        (color("background"), color("foreground"), named)
    else {
        return Ok(vec![]);
    };
    let panel = color("dark_background").unwrap_or(back);
    let accent = readable(accent, back);
    let over = on(accent, [color("darker_background").unwrap_or(back), ink]);
    let palette = [panel, ink, over, accent, readable(red, back), readable(orange, back), readable(yellow, back), readable(green, back), readable(magenta, back)];
    let mode = if colors.get("mode").is_some_and(|m| m == "light") { "light" } else { "dark" };
    // Hyprland's own rounding where HyprAzur leaves it alone (default/hypr/looknfeel.lua).
    let rounding = eff.get("desktop.rounding.radius").and_then(|v| int(v).ok()).unwrap_or(10).clamp(0, 24);
    let no = || "no".to_string();
    Ok(vec![
        ("theme", "glass".into()),
        ("theme_colour", hex(panel)),
        ("theme_cover", "94".into()),
        ("theme_line_colour", hex(ink)),
        ("theme_line_width", "1".into()),
        ("theme_edge", "10".into()),
        ("theme_shine", "0".into()),
        ("theme_corners", (rounding + 6).to_string()),
        ("theme_corner_style", "round".into()),
        // Nothing else may lie over these.
        ("custom_theme", String::new()),
        ("theme_kit", String::new()),
        ("theme_snow", no()),
        ("theme_tree", no()),
        ("theme_ribbon", no()),
        ("theme_angel", no()),
        ("notch", no()),
        ("shell_colours", format!("{mode} {}", palette.map(hex).join(" "))),
    ])
}

/// Its font, and how it moves: as the shell does (Theme.qml), from default/motion.json.
pub fn feel(eff: &Settings, motion: &Value) -> Res<Lines> {
    let still = eff.get("desktop.animations.enabled") == Some(&Value::Bool(false));
    let style = motion.pointer(&format!("/styles/{}", compat::str(need(eff, "desktop.animations.style")?)));
    let of = |key: &str, usual: f64| style.and_then(|s| s.get(key)).and_then(Value::as_f64).unwrap_or(usual);
    let speed = need(eff, "desktop.animations.speed")?.as_f64().unwrap_or(1.0).max(0.25);
    // The island swings as far as the springy style does.
    let bounce = (of("overshoot", 0.9) / 0.9 * 100.0).clamp(0.0, 100.0);
    Ok(vec![
        ("font", compat::str(need(eff, "appearance.fonts.ui")?)),
        ("language", "en".into()),
        ("animations", if still { "off" } else { "on" }.into()),
        ("motion_pace", ((of("scale", 1.0) * speed * 100.0).round() as i64).to_string()),
        ("motion_bounce", (bounce.round() as i64).to_string()),
    ])
}

/// What the bar can show too appears in only one of them.
pub fn share(eff: &Settings) -> Res<Lines> {
    let here = |what: &str| need(eff, &format!("bar.shared.{what}")).map(|v| yes(v == "island"));
    Ok(vec![
        ("music_on_island", here("media")?),
        ("calls", here("microphone")?),
        ("bar_clock", here("clock")?),
        // Part of the clock, in the format of the bar.
        ("bar_date", yes(false)),
    ])
}

/// The settings that are the island's alone, and what each is in its file.
const OWN: [(&str, &str); 24] = [
    ("fullscreen", "show_in_fullscreen"),
    ("hide", "auto_hide"),
    ("lyrics", "lyrics"),
    ("lyricsBeside", "lyrics_beside"),
    ("focus", "focus_on_island"),
    ("focusMinutes", "focus_minutes"),
    ("breakMinutes", "break_minutes"),
    ("focusPausesMusic", "pause_music_on_break"),
    ("todo", "todo_on_island"),
    ("memory", "memory"),
    ("usage", "usage"),
    ("usageInBar", "bar_ai"),
    ("usageNumbers", "usage_percent"),
    ("replies", "replies"),
    ("power", "power_alerts"),
    ("lowBattery", "low_battery"),
    ("bluetooth", "bluetooth_alerts"),
    ("github", "github_alerts"),
    ("githubChecks", "github_checks"),
    ("githubReviewRequests", "github_review_requests"),
    ("githubReviews", "github_reviews"),
    ("githubMerges", "github_merges"),
    ("pet", "pet"),
    ("petVisits", "pet_visits"),
];

pub fn own(eff: &Settings) -> Res<Lines> {
    let get = |key: &str| need(eff, &format!("bar.island.{key}"));
    let mut lines: Lines = vec![];
    for (key, line) in OWN {
        let value = get(key)?;
        lines.push((line, value.as_bool().map_or_else(|| compat::str(value), yes)));
    }
    // With the list goes the number of tasks left on it.
    lines.push(("bar_tasks", yes(get("todo")? == true)));
    lines.push(("open_on_click", yes(get("open")? == "click")));
    // They are separated by commas there.
    let apps = get("notify")?.as_array().into_iter().flatten().map(|a| compat::str(a).replace(',', " "));
    lines.push(("notify", apps.collect::<Vec<_>>().join(", ")));
    // Anything else would be refused, and the whole file with it.
    let id = compat::str(get("discordApp")?);
    let id = id.trim();
    let real = (17..=20).contains(&id.len()) && id.bytes().all(|b| b.is_ascii_digit());
    lines.push(("discord_app", if real { id.into() } else { String::new() }));
    Ok(lines)
}

/// `text` with these lines set, each once. Everything else in the file stays as it is.
pub fn merge(text: &str, lines: &Lines) -> String {
    let mut all: Vec<String> = text.lines().map(str::to_owned).collect();
    for (key, value) in lines {
        // A line break in a value would start a line of its own.
        let new = format!("{key} = {}", value.replace(['\r', '\n'], ""));
        let new = new.trim_end().to_owned();
        let sets = |l: &String| !l.trim_start().starts_with('#') && l.split_once('=').is_some_and(|(k, _)| k.trim() == *key);
        match all.iter().position(sets) {
            Some(first) => {
                if all[first].trim_end() != new {
                    all[first] = new;
                }
                // The island reads the last one: a second line would undo this.
                let mut at = 0;
                all.retain(|l| {
                    at += 1;
                    at - 1 == first || !sets(l)
                });
            }
            None => all.push(new),
        }
    }
    all.join("\n") + "\n"
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn eff(position: &str, floating: bool, height: i64) -> Settings {
        let all = json!({ "bar.position": position, "bar.floating": floating, "bar.margin": 12, "bar.height": height, "bar.clockFormat": "ddd   h:mm AP", "bar.island.monitors": ["DP-1", "DP-3"] });
        all.as_object().unwrap().clone()
    }

    #[test]
    fn it_sits_in_the_bar() {
        let line = |e: Settings, key: &str| place(&e).unwrap().into_iter().find(|l| l.0 == key).unwrap().1;
        assert_eq!(line(eff("top", true, 36), "island_top"), "12");
        assert_eq!(line(eff("top", true, 56), "island_top"), "22");
        // A thin bar at the very edge: never off the screen.
        assert_eq!(line(eff("top", false, 24), "island_top"), "0");
        assert_eq!(line(eff("top", true, 40), "in_bar"), "yes");
        // Not in one on another edge.
        assert_eq!((line(eff("left", true, 36), "island_top"), line(eff("left", true, 36), "in_bar")), ("8".into(), "no".into()));
        assert_eq!(line(eff("top", true, 36), "island_monitor"), "DP-1, DP-3");
        assert_eq!(line(eff("top", true, 36), "clock_hours"), "12");
        assert_eq!(line(eff("top", true, 36), "clock_format"), "ddd   h:mm AP");
        assert!(place(&Settings::new()).is_err());
    }

    #[test]
    fn the_clock_counts_like_the_bars() {
        for twelve in ["h:mm A", "h:mm ap", "ddd   h:mm AP", "h:mm a 'Hours'"] {
            assert!(twelve_hours(twelve), "{twelve}");
        }
        for not in ["HH:mm", "HH:mm 'map'", "h:mm", "h:mm 'ap'", "HH:mm AP", "ddd d MMM", ""] {
            assert!(!twelve_hours(not), "{not}");
        }
    }

    #[test]
    fn shared_features_are_in_one_place() {
        let lines = |media: &str, clock: &str| {
            let eff = json!({ "bar.shared.media": media, "bar.shared.clock": clock, "bar.shared.microphone": "island" });
            share(eff.as_object().unwrap()).unwrap().iter().map(|l| format!("{}={}", l.0, l.1)).collect::<Vec<_>>().join(" ")
        };
        assert_eq!(lines("island", "island"), "music_on_island=yes calls=yes bar_clock=yes bar_date=no");
        assert_eq!(lines("bar", "bar"), "music_on_island=no calls=yes bar_clock=no bar_date=no");
        assert!(share(&Settings::new()).is_err());
    }

    /// The defaults of default/settings/schema.json.
    fn defaults() -> Settings {
        let text = std::fs::read_to_string(concat!(env!("CARGO_MANIFEST_DIR"), "/../default/settings/schema.json")).unwrap();
        let all: Value = serde_json::from_str(&text).unwrap();
        let keys = all.as_object().unwrap().get("keys").unwrap_or(&all).as_object().unwrap().clone();
        keys.into_iter().filter_map(|(k, spec)| Some((k, spec.get("default")?.clone()))).collect()
    }

    #[test]
    fn its_own_settings_become_lines() {
        let mut eff = defaults();
        let line = |eff: &Settings, key: &str| own(eff).unwrap().into_iter().find(|l| l.0 == key).unwrap().1;
        assert_eq!((line(&eff, "lyrics"), line(&eff, "focus_minutes"), line(&eff, "pet")), ("yes".into(), "25".into(), "no".into()));
        assert_eq!((line(&eff, "open_on_click"), line(&eff, "notify")), ("yes".into(), String::new()));
        eff.insert("bar.island.notify".into(), json!(["Mail", "A, B"]));
        eff.insert("bar.island.discordApp".into(), json!("not one"));
        assert_eq!((line(&eff, "notify"), line(&eff, "discord_app")), ("Mail, A  B".into(), String::new()));
        eff.insert("bar.island.discordApp".into(), json!(" 123456789012345678 "));
        assert_eq!(line(&eff, "discord_app"), "123456789012345678");
    }

    #[test]
    fn it_moves_like_the_shell() {
        let mut eff = defaults();
        let motion = json!({ "styles": { "springy": { "scale": 1.0, "overshoot": 0.9 }, "smooth": { "scale": 1.15, "overshoot": 0 } } });
        let lines = |eff: &Settings| feel(eff, &motion).unwrap().into_iter().map(|l| l.1).collect::<Vec<_>>();
        assert_eq!(lines(&eff), ["Noto Sans", "en", "on", "100", "100"]);
        eff.insert("desktop.animations.style".into(), json!("smooth"));
        eff.insert("desktop.animations.speed".into(), json!(2));
        eff.insert("desktop.animations.enabled".into(), json!(false));
        assert_eq!(lines(&eff)[2..], ["off", "230", "0"]);
    }

    #[test]
    fn the_theme_becomes_a_look() {
        let mut colors = json!({
            "mode": "dark", "background": "#1B1A28", "dark_background": "#13121c", "darker_background": "#0d0c13", "foreground": "#d4d2e4",
            "accent": "#967fe6", "red": "#d59090", "orange": "#d5b090", "yellow": "#d5c790", "green": "#9cd590", "magenta": "#be87de",
        });
        let line = |colors: &Value, key: &str| look(&defaults(), colors).unwrap().into_iter().find(|l| l.0 == key).unwrap().1;
        assert_eq!((line(&colors, "theme_colour"), line(&colors, "theme_corners")), ("#13121c".into(), "16".into()));
        assert_eq!(line(&colors, "shell_colours"), "dark #13121c #d4d2e4 #0d0c13 #967fe6 #d59090 #d5b090 #d5c790 #9cd590 #be87de");
        // On a pale background a pale color gets deeper.
        colors["mode"] = json!("light");
        colors["background"] = json!("#ffffff");
        let light = line(&colors, "shell_colours");
        assert!(light.starts_with("light ") && !light.contains("#d5c790"), "{light}");
        for (key, bad) in [("background", json!("red")), ("accent", json!("#967fe6\nlyrics = no")), ("foreground", Value::Null)] {
            let mut colors = colors.clone();
            colors[key] = bad;
            assert!(look(&defaults(), &colors).unwrap().is_empty());
        }
    }

    #[test]
    fn only_our_lines_change() {
        let lines = vec![("theme", "glass".to_string()), ("island_top", "12".to_string()), ("theme_kit", String::new())];
        let old = "# theme = solid\ntheme = solid\nlyrics = no\nnonsense\n";
        let new = merge(old, &lines);
        assert_eq!(new, "# theme = solid\ntheme = glass\nlyrics = no\nnonsense\nisland_top = 12\ntheme_kit =\n");
        assert_eq!(merge(&new, &lines), new);
        assert_eq!(merge("", &lines), "theme = glass\nisland_top = 12\ntheme_kit =\n");
        // Set twice in the file: once is left. A value never makes a line of its own.
        assert_eq!(merge("a = 1\nb = 2\n# a = 3\na = 4\n", &vec![("a", "5\nlyrics = no\r\n".to_string())]), "a = 5lyrics = no\nb = 2\n# a = 3\n");
    }
}
