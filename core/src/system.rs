//! The look of the login screen (SDDM), boot splash (Plymouth) and boot menu (Limine):
//! what system/apply.sh renders as your user and then installs with sudo.

use crate::theme::load_palette;
use crate::{paths, py, sys, Res};
use regex::Regex;
use serde_json::{json, Map, Value};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::ExitCode;

const USAGE: &str = "Usage: hyprazur-core system <command>
  render <theme_dir> <out_dir> [--wallpaper FILE]
        render a theme's login screen, boot splash and boot menu into a staging folder:
          out/sddm/hyprazur/       the SDDM theme with this theme's colors and background
          out/plymouth/hyprazur/   the Plymouth theme with this theme's colors and logo
          out/limine.png           boot menu wallpaper
          out/limine-colors.json   boot menu colors (for limine-theme)
  limine-theme <wallpaper.png> [colors.json]
        add or refresh HyprAzur's theme block at the top of /boot/limine.conf (run as root)
  assets
        regenerate the shipped Everforest assets (logo, boot menu and login wallpapers)
  status <json> <theme> <step...>
        record which steps were applied, and in which look, into the status JSON";

const FONT: &str = "/usr/share/fonts/TTF/JetBrainsMonoNerdFont-ExtraBold.ttf";
/// The Hyprland logo glyph in Nerd Fonts.
const DROPLET: &str = "\u{f359}";

fn shown(path: &Path) -> String {
    path.display().to_string()
}

fn fail(path: &Path) -> impl Fn(std::io::Error) -> String + '_ {
    move |e| format!("{}: {e}", path.display())
}

/// "#RRGGBB" (or longer) as "rrggbb".
fn bare(color: &str) -> String {
    color.trim_start_matches('#').chars().take(6).collect::<String>().to_lowercase()
}

fn color(colors: &Map<String, Value>, key: &str) -> Res<String> {
    colors.get(key).and_then(Value::as_str).map(String::from).ok_or_else(|| format!("the theme has no {key} color"))
}

/// "#2d353b" as Plymouth wants it: "0.176, 0.208, 0.231".
fn plymouth_rgb(color: &str) -> Res<String> {
    let hex = bare(color);
    let channel = |i: usize| hex.get(i..i + 2).and_then(|pair| u8::from_str_radix(pair, 16).ok()).ok_or_else(|| format!("{color} is not a color"));
    Ok([channel(0)?, channel(2)?, channel(4)?].map(|c| format!("{:.3}", f64::from(c) / 255.0)).join(", "))
}

// ------------------------------------------------------------------ images --

fn magick(args: &[&str]) -> Res<()> {
    match sys::exec("magick", args, &[], 120) {
        Some(done) if done.ok => Ok(()),
        Some(done) => Err(format!("ImageMagick failed: {}", done.err.trim())),
        None => Err("ImageMagick (magick) is needed to draw the login and boot images".into()),
    }
}

/// Droplet glyph above the HyprAzur wordmark, transparent background.
fn logo(path: &Path, colors: &Map<String, Value>) -> Res<()> {
    let (accent, foreground) = (color(colors, "accent")?, color(colors, "foreground")?);
    let out = format!("PNG32:{}", shown(path));
    magick(&[
        "-size", "640x480", "xc:none", "-font", FONT, "-gravity", "North", "-fill", &accent, "-pointsize", "160", "-annotate", "+0+10", DROPLET,
        "-fill", &foreground, "-pointsize", "53", "-annotate", "+0+220", "HyprAzur", "-trim", "+repage", &out,
    ])
}

/// The progress dot of the boot splash.
fn dot(path: &Path, colors: &Map<String, Value>) -> Res<()> {
    let out = format!("PNG32:{}", shown(path));
    magick(&["-size", "14x14", "xc:none", "-fill", &color(colors, "accent")?, "-draw", "circle 6.5,6.5 6.5,0", &out])
}

/// A picture cropped to cover `size`, optionally blurred, dimmed (1 = as it is) and darkened
/// (levels out of 255 taken off every channel).
fn wallpaper(path: &Path, size: &str, blur: u32, dim: f64, darken: u32, src: &Path) -> Res<()> {
    use std::os::unix::fs::DirBuilderExt;
    // ImageMagick reads meaning into a file name ("label:x", "a%d.png", "x[2]", a leading "-"),
    // and this one is the user's. It gets the picture through a link with a plain name instead.
    let real = fs::canonicalize(src).map_err(fail(src))?;
    let nanos = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.subsec_nanos()).unwrap_or(0);
    let tmp = std::env::temp_dir().join(format!("hyprazur-picture-{}-{nanos}", std::process::id()));
    fs::DirBuilder::new().mode(0o700).create(&tmp).map_err(fail(&tmp))?;
    let kind: String = real.extension().and_then(|e| e.to_str()).unwrap_or("").chars().filter(char::is_ascii_alphanumeric).collect();
    let link = tmp.join(if kind.is_empty() { "picture".to_string() } else { format!("picture.{kind}") });
    let drawn = std::os::unix::fs::symlink(&real, &link).map_err(fail(&link)).and_then(|()| draw_wallpaper(path, size, blur, dim, darken, &link));
    let _ = fs::remove_dir_all(&tmp);
    drawn
}

fn draw_wallpaper(path: &Path, size: &str, blur: u32, dim: f64, darken: u32, src: &Path) -> Res<()> {
    let first = format!("{}[0]", shown(src));
    let (cover, sigma, dimmed, darker) = (format!("{size}^"), format!("0x{blur}"), dim.to_string(), format!("{}%", f64::from(darken) / 2.55));
    let mut args = vec![first.as_str(), "-alpha", "off", "-colorspace", "sRGB", "-filter", "Lanczos", "-resize", &cover, "-gravity", "center", "-extent", size];
    if blur > 0 {
        args.extend(["-gaussian-blur", &sigma]);
    }
    args.extend(["-evaluate", "Multiply", &dimmed]);
    if darken > 0 {
        args.extend(["-evaluate", "Subtract", &darker]);
    }
    let out = shown(path);
    args.extend(["-strip", "-quality", if out.ends_with(".jpg") { "75" } else { "95" }, &out]);
    magick(&args)
}

/// The login screen's wallpaper, blurred and dimmed here: the greeter draws without the GPU
/// (see system/sddm/hyprazur/Main.qml), so it can't blur. Matches the live blur it replaced
/// (MultiEffect blur 0.6 x 48 px, brightness -0.15 on a 3440 px screen).
fn login_background(path: &Path, src: &Path) -> Res<()> {
    wallpaper(path, "2560x1440", 4, 0.9, 38, src)
}

/// The first picture (by name) in a theme's backgrounds folder.
fn first_background(theme_dir: &Path) -> Option<PathBuf> {
    let mut pictures: Vec<PathBuf> = fs::read_dir(theme_dir.join("backgrounds")).ok()?.flatten().map(|e| e.path()).filter(|p| p.is_file()).collect();
    pictures.sort();
    pictures.into_iter().next()
}

fn default_theme() -> PathBuf {
    paths::hyprazur().join("themes/everforest")
}

// ------------------------------------------------------------------ render --

fn copy_tree(from: &Path, to: &Path) -> Res<()> {
    fs::create_dir_all(to).map_err(fail(to))?;
    for entry in fs::read_dir(from).map_err(fail(from))?.flatten() {
        let (source, target) = (entry.path(), to.join(entry.file_name()));
        if source.is_dir() {
            copy_tree(&source, &target)?;
        } else {
            fs::copy(&source, &target).map_err(fail(&source))?;
        }
    }
    Ok(())
}

/// theme.conf with this theme's colors (the SDDM QML reads colors and the background from it).
fn sddm_conf(conf: &str, c: &Map<String, Value>) -> Res<String> {
    let values = [
        ("background_color", color(c, "background")?),
        ("foreground", color(c, "foreground")?),
        ("foreground_dim", color(c, "light_foreground")?),
        ("accent", color(c, "accent")?),
        ("error", color(c, "red")?),
        ("surface", format!("#cc{}", bare(&color(c, "dark_background")?))),
    ];
    let mut conf = conf.to_string();
    for (key, value) in values {
        let line = Regex::new(&format!("(?m)^{key}=.*$")).expect("a valid pattern");
        conf = line.replace_all(&conf, regex::NoExpand(&format!("{key}={value}"))).into_owned();
    }
    Ok(conf)
}

/// The Plymouth script with this theme's background gradient and text colors.
fn plymouth_script(script: &str, c: &Map<String, Value>) -> Res<String> {
    let rgb = |key: &str| plymouth_rgb(&color(c, key)?);
    let call = |name: &str, key: &str| -> Res<(Regex, String)> {
        Ok((Regex::new(&format!(r"{name}\([^)]*\);.*")).expect("a valid pattern"), format!("{name}({});", rgb(key)?)))
    };
    let mut script = script.to_string();
    for (pattern, with) in [call("SetBackgroundTopColor", "background")?, call("SetBackgroundBottomColor", "dark_background")?] {
        script = pattern.replace_all(&script, regex::NoExpand(&with)).into_owned();
    }
    let texts = [("text, 0.83, 0.78, 0.67, 1", "text", "foreground"), ("bullet_text, 0.5, 0.73, 0.70, 1", "bullet_text", "accent"), ("text, 0.62, 0.66, 0.63, 1", "text", "light_foreground")];
    for (shipped, what, key) in texts {
        script = script.replace(&format!("Image.Text({shipped}"), &format!("Image.Text({what}, {}, 1", rgb(key)?));
    }
    Ok(script)
}

/// The boot menu's colors, as limine-theme reads them.
fn limine_colors(c: &Map<String, Value>) -> Res<Value> {
    let bare_of = |key: &str| color(c, key).map(|value| bare(&value));
    let row = |keys: [&str; 8]| keys.iter().map(|key| bare_of(key)).collect::<Res<Vec<String>>>().map(|colors| colors.join(";"));
    Ok(json!({
        "backdrop": bare_of("background")?, "interface_branding_color": bare_of("accent")?,
        "term_background": format!("30{}", bare_of("darker_background")?), "term_foreground": bare_of("foreground")?,
        "term_background_bright": bare_of("background")?, "term_foreground_bright": bare_of("foreground")?,
        "term_palette": row(["background", "red", "green", "yellow", "blue", "magenta", "cyan", "foreground"])?,
        "term_palette_bright": row(["muted", "bright_red", "bright_green", "bright_yellow", "bright_blue", "bright_magenta", "bright_cyan", "bright_foreground"])?,
    }))
}

fn render(theme_dir: &Path, out: &Path, wallpaper_arg: Option<&Path>) -> Res<String> {
    let system = paths::hyprazur().join("system");
    let picture = wallpaper_arg.map(Path::to_path_buf).or_else(|| first_background(theme_dir)).or_else(|| first_background(&default_theme()));
    let picture = picture.ok_or("no wallpaper: the theme has no backgrounds, and none was given")?;
    let c = load_palette(theme_dir, false)?;
    if out.exists() {
        fs::remove_dir_all(out).map_err(fail(out))?;
    }

    let sddm = out.join("sddm/hyprazur");
    copy_tree(&system.join("sddm/hyprazur"), &sddm)?;
    login_background(&sddm.join("background.jpg"), &picture)?;
    logo(&sddm.join("logo.png"), &c)?;
    let conf = sddm.join("theme.conf");
    fs::write(&conf, sddm_conf(&fs::read_to_string(&conf).map_err(fail(&conf))?, &c)?).map_err(fail(&conf))?;

    let plymouth = out.join("plymouth/hyprazur");
    copy_tree(&system.join("plymouth/hyprazur"), &plymouth)?;
    fs::copy(sddm.join("logo.png"), plymouth.join("logo.png")).map_err(fail(&plymouth))?;
    let script = plymouth.join("hyprazur.script");
    fs::write(&script, plymouth_script(&fs::read_to_string(&script).map_err(fail(&script))?, &c)?).map_err(fail(&script))?;
    dot(&plymouth.join("dot.png"), &c)?;

    wallpaper(&out.join("limine.png"), "1920x1080", 0, 0.55, 0, &picture)?;
    let colors = out.join("limine-colors.json");
    fs::write(&colors, py::dumps(&limine_colors(&c)?, Some(2)) + "\n").map_err(fail(&colors))?;
    let name = theme_dir.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
    Ok(format!("rendered {name} into {}", shown(out)))
}

/// Regenerate the shipped assets from themes/everforest (the default theme).
fn assets() -> Res<String> {
    let system = paths::hyprazur().join("system");
    let theme = default_theme();
    let colors = load_palette(&theme, false)?;
    let picture = first_background(&theme).ok_or("themes/everforest has no backgrounds")?;
    logo(&system.join("assets/logo.png"), &colors)?;
    wallpaper(&system.join("assets/limine.png"), "1920x1080", 0, 0.55, 0, &picture)?;
    login_background(&system.join("sddm/hyprazur/background.jpg"), &picture)?;
    Ok("wrote limine.png, logo.png and the SDDM background".into())
}

// ------------------------------------------------------------------ Limine --

const BEGIN: &str = "# >>> HyprAzur theme >>>";
const END: &str = "# <<< HyprAzur theme <<<";
/// Everforest: the boot menu's colors when no theme was rendered.
const EVERFOREST: [(&str, &str); 8] = [
    ("backdrop", "2d353b"),
    ("interface_branding_color", "7fbbb3"),
    ("term_background", "30181d20"),
    ("term_foreground", "d3c6aa"),
    ("term_background_bright", "2d353b"),
    ("term_foreground_bright", "d3c6aa"),
    ("term_palette", "2d353b;e67e80;a7c080;dbbc7f;7fbbb3;d699b6;83c092;d3c6aa"),
    ("term_palette_bright", "475258;e67e80;a7c080;dbbc7f;7fbbb3;d699b6;83c092;d3c6aa"),
];

/// The boot menu's colors: Everforest, with what a rendered theme gave. That file was written
/// as your user and this runs as root: accept nothing but hex colors (6 or 8 digits,
/// ";"-separated for palettes), so a tampered file can't add lines (boot entries) to limine.conf.
fn boot_colors(rendered: Option<&Value>) -> (Map<String, Value>, Vec<String>) {
    let hex = Regex::new(r"^[0-9a-fA-F]{6}([0-9a-fA-F]{2})?(;[0-9a-fA-F]{6}([0-9a-fA-F]{2})?)*$").expect("a valid pattern");
    let mut colors: Map<String, Value> = EVERFOREST.iter().map(|(key, value)| (key.to_string(), json!(value))).collect();
    let mut ignored = Vec::new();
    for (key, value) in rendered.and_then(Value::as_object).into_iter().flatten() {
        if colors.contains_key(key) && value.as_str().is_some_and(|v| hex.is_match(v)) {
            colors.insert(key.clone(), value.clone());
        } else {
            ignored.push(key.clone());
        }
    }
    (colors, ignored)
}

/// limine.conf with HyprAzur's block (global appearance options only) at the top, replacing
/// the one from last time. Boot entries are left to limine-entry-tool.
fn themed_conf(conf: &str, wallpaper_name: &str, digest: &str, colors: &Map<String, Value>) -> String {
    let c = |key: &str| colors.get(key).and_then(Value::as_str).unwrap_or("");
    let block = format!(
        "{BEGIN}\nwallpaper: boot():/{wallpaper_name}#{digest}\nwallpaper_style: stretched\nbackdrop: {}\ninterface_branding: HyprAzur\n\
         interface_branding_color: {}\nterm_background: {}\nterm_foreground: {}\nterm_background_bright: {}\nterm_foreground_bright: {}\n\
         term_palette: {}\nterm_palette_bright: {}\nterm_margin: 64\n{END}\n",
        c("backdrop"), c("interface_branding_color"), c("term_background"), c("term_foreground"), c("term_background_bright"),
        c("term_foreground_bright"), c("term_palette"), c("term_palette_bright"),
    );
    let rest = match (conf.find(BEGIN), conf.find(END)) {
        (Some(start), Some(end)) => format!("{}{}", &conf[..start], conf[end + END.len()..].trim_start_matches('\n')),
        _ => conf.to_string(),
    };
    format!("{block}\n{rest}")
}

/// The wallpaper path carries its BLAKE2B hash, which CachyOS's config verification
/// (ENABLE_VERIFICATION=yes) expects. The caller re-enrolls the config afterwards.
fn limine_theme(wallpaper_src: &Path, colors_file: Option<&Path>) -> Res<String> {
    // The folder Limine boots from. The variable is for tests, so root doesn't listen to it.
    // SAFETY: geteuid only returns a number.
    let root = unsafe { libc::geteuid() } == 0;
    let boot = PathBuf::from(std::env::var_os("HYPRAZUR_BOOT").filter(|_| !root).unwrap_or_else(|| "/boot".into()));
    let (conf, picture) = (boot.join("limine.conf"), boot.join("hyprazur-limine.png"));
    fs::copy(wallpaper_src, &picture).map_err(fail(wallpaper_src))?;
    let hashed = sys::exec("b2sum", &[&shown(&picture)], &[], 60).filter(|d| d.ok).ok_or("b2sum is needed to hash the boot wallpaper")?;
    let digest = hashed.out.split_whitespace().next().filter(|d| d.len() == 128).ok_or("b2sum gave no hash")?.to_string();
    let rendered = match colors_file {
        Some(file) => Some(serde_json::from_str::<Value>(&fs::read_to_string(file).map_err(fail(file))?).map_err(|e| format!("{}: {e}", file.display()))?),
        None => None,
    };
    let (colors, ignored) = boot_colors(rendered.as_ref());
    for key in ignored {
        eprintln!("limine-theme: ignoring {}: not a color", py::repr(&json!(key)));
    }
    let current = fs::read_to_string(&conf).map_err(fail(&conf))?;
    fs::write(&conf, themed_conf(&current, "hyprazur-limine.png", &digest, &colors)).map_err(fail(&conf))?;
    Ok(format!("    themed {} (wallpaper {}, blake2b {}\u{2026})", shown(&conf), shown(&picture), &digest[..12]))
}

// ------------------------------------------------------------------ status --

/// "2026-12-04 18:30", local time.
fn now() -> String {
    // SAFETY: time() with a null pointer only returns the time; localtime_r fills the `tm` we own.
    let tm = unsafe {
        let now = libc::time(std::ptr::null_mut());
        let mut tm: libc::tm = std::mem::zeroed();
        libc::localtime_r(&now, &mut tm);
        tm
    };
    format!("{:04}-{:02}-{:02} {:02}:{:02}", tm.tm_year + 1900, tm.tm_mon + 1, tm.tm_mday, tm.tm_hour, tm.tm_min)
}

/// What was applied and in which look, for System Settings > Login & Boot.
fn status(current: &str, theme: &str, steps: &[String], when: &str) -> Res<String> {
    let parsed: Value = serde_json::from_str(if current.trim().is_empty() { "{}" } else { current }).map_err(|e| format!("the status isn't valid JSON: {e}"))?;
    let Value::Object(mut data) = parsed else { return Err("the status must be a JSON object".into()) };
    for step in steps {
        let mut entry = json!({"applied": when});
        if matches!(step.as_str(), "sddm" | "plymouth" | "limine") {
            entry["theme"] = json!(theme);
        }
        data.insert(step.clone(), entry);
    }
    Ok(py::dumps(&Value::Object(data), Some(2)))
}

pub fn main(args: &[String]) -> ExitCode {
    let path = |text: &String| PathBuf::from(text);
    let result = match args {
        [command, theme_dir, out, rest @ ..] if command == "render" => {
            let wallpaper = rest.iter().position(|a| a == "--wallpaper").and_then(|at| rest.get(at + 1)).map(path);
            render(&path(theme_dir), &path(out), wallpaper.as_deref())
        }
        [command, wallpaper] if command == "limine-theme" => limine_theme(&path(wallpaper), None),
        [command, wallpaper, colors] if command == "limine-theme" => limine_theme(&path(wallpaper), Some(&path(colors))),
        [command] if command == "assets" => assets(),
        [command, current, theme, steps @ ..] if command == "status" => status(current, theme, steps, &now()),
        _ => {
            eprintln!("{USAGE}");
            return ExitCode::from(2);
        }
    };
    match result {
        Ok(message) => {
            println!("{message}");
            ExitCode::SUCCESS
        }
        Err(message) => {
            eprintln!("hyprazur system: {message}");
            ExitCode::FAILURE
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn palette() -> Map<String, Value> {
        let names = ["background", "dark_background", "darker_background", "foreground", "light_foreground", "accent", "muted", "red", "green", "yellow",
                     "blue", "magenta", "cyan", "bright_red", "bright_green", "bright_yellow", "bright_blue", "bright_magenta", "bright_cyan", "bright_foreground"];
        names.iter().enumerate().map(|(i, name)| (name.to_string(), json!(format!("#{:02X}{:02x}{:02x}", i * 10, i * 5 + 1, 255 - i)))).collect()
    }

    #[test]
    fn colors_are_written_for_plymouth() {
        assert_eq!(plymouth_rgb("#2d353b").unwrap(), "0.176, 0.208, 0.231");
        assert_eq!(plymouth_rgb("FFFFFF80").unwrap(), "1.000, 1.000, 1.000");
        assert!(plymouth_rgb("#12").is_err());
        assert_eq!(bare("#AbCdEf99"), "abcdef");
    }

    #[test]
    fn the_login_theme_gets_its_colors() {
        let conf = "[General]\nbackground=background.jpg\nbackground_color=#2d353b\nforeground=#d3c6aa\nforeground_dim=#9da9a0\naccent=#7fbbb3\nerror=#e67e80\nsurface=#cc21272c\n";
        let themed = sddm_conf(conf, &palette()).unwrap();
        assert_eq!(themed, "[General]\nbackground=background.jpg\nbackground_color=#0001ff\nforeground=#1E10fc\nforeground_dim=#2815fb\naccent=#321afa\nerror=#4624f8\nsurface=#cc0a06fe\n");
    }

    #[test]
    fn the_boot_splash_gets_its_colors() {
        let script = "Window.SetBackgroundTopColor(0.176, 0.208, 0.231);     # #2d353b\nWindow.SetBackgroundBottomColor(0.129, 0.153, 0.173);  # #21272c\n  a = Image.Text(text, 0.83, 0.78, 0.67, 1, \"Sans 13\");\n  b = Image.Text(bullet_text, 0.5, 0.73, 0.70, 1, \"Sans 16\");\n  c = Image.Text(text, 0.62, 0.66, 0.63, 1, \"Sans 11\");\n";
        assert_eq!(
            plymouth_script(script, &palette()).unwrap(),
            "Window.SetBackgroundTopColor(0.000, 0.004, 1.000);\nWindow.SetBackgroundBottomColor(0.039, 0.024, 0.996);\n  a = Image.Text(text, 0.118, 0.063, 0.988, 1, \"Sans 13\");\n  b = Image.Text(bullet_text, 0.196, 0.102, 0.980, 1, \"Sans 16\");\n  c = Image.Text(text, 0.157, 0.082, 0.984, 1, \"Sans 11\");\n"
        );
    }

    #[test]
    fn only_colors_reach_the_boot_menu() {
        let rendered = json!({"backdrop": "112233", "term_background": "30AABBCC", "term_palette": "111111;222222", "interface_branding_color": "fff\n/Evil entry",
                              "term_foreground": 5, "comment": "aaaaaa", "term_palette_bright": "111111;22"});
        let (colors, ignored) = boot_colors(Some(&rendered));
        assert_eq!(colors["backdrop"], "112233");
        assert_eq!(colors["term_background"], "30AABBCC");
        assert_eq!(colors["term_palette"], "111111;222222");
        assert_eq!(colors["interface_branding_color"], "7fbbb3");
        assert_eq!(colors["term_foreground"], "d3c6aa");
        assert_eq!(ignored, ["interface_branding_color", "term_foreground", "comment", "term_palette_bright"]);
        assert_eq!(boot_colors(None).1.len(), 0);
    }

    #[test]
    fn the_boot_menu_block_replaces_the_old_one() {
        let (colors, _) = boot_colors(None);
        let first = themed_conf("timeout: 5\n\n/Arch\n", "w.png", "abc", &colors);
        assert!(first.starts_with("# >>> HyprAzur theme >>>\nwallpaper: boot():/w.png#abc\nwallpaper_style: stretched\nbackdrop: 2d353b\ninterface_branding: HyprAzur\n"));
        assert!(first.ends_with("term_margin: 64\n# <<< HyprAzur theme <<<\n\ntimeout: 5\n\n/Arch\n"));
        let again = themed_conf(&first, "w.png", "def", &colors);
        assert_eq!(again, first.replace("#abc", "#def"));
        assert_eq!(again.matches(BEGIN).count(), 1);
    }

    #[test]
    fn applied_steps_are_recorded() {
        let before = r#"{"scx": {"applied": "2026-01-01 10:00"}, "sddm": {"applied": "old", "theme": "nord"}}"#;
        let after = status(before, "everforest", &["sddm".into(), "gaming".into()], "2026-12-04 18:30").unwrap();
        assert_eq!(after, "{\n  \"scx\": {\n    \"applied\": \"2026-01-01 10:00\"\n  },\n  \"sddm\": {\n    \"applied\": \"2026-12-04 18:30\",\n    \"theme\": \"everforest\"\n  },\n  \"gaming\": {\n    \"applied\": \"2026-12-04 18:30\"\n  }\n}");
        assert_eq!(status("", "x", &[], "now").unwrap(), "{}");
        assert!(status("[]", "x", &[], "now").is_err());
    }
}
