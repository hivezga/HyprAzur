//! Web apps: websites as their own apps (own window, launcher entry, icon).
//!
//! Each web app is a desktop entry that opens the site with a Chromium-based browser's
//! --app mode (no tabs or address bar). StartupWMClass matches the window Chromium makes,
//! so the bar and launcher show the right icon.

use crate::{paths, compat, sys, Res};
use regex::Regex;
use serde_json::{json, Value};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::sync::LazyLock;

const USAGE: &str = "\
Usage: webapps list                                    JSON list of your web apps
       webapps add <name> <url> [--icon <file|url|slug>] [--separate-profile] [--hidden]
                  (--hidden: not in the launcher; opened by something else, e.g. a script)
       webapps remove <id> [--keep-data]
       webapps browser                                 the browser web apps open in (JSON)";

const PREFIX: &str = "hyprazur-webapp-";
const AGENT: &str = "Mozilla/5.0 HyprAzur";

/// Chromium-based browsers: desktop id prefix -> window-class prefix of their --app windows.
const BROWSERS: [(&str, &str); 7] = [
    ("brave", "brave"), ("google-chrome", "chrome"), ("chromium", "chromium"), ("microsoft-edge", "msedge"),
    ("vivaldi", "vivaldi"), ("helium", "helium"), ("thorium", "thorium"),
];
const FALLBACKS: [&str; 9] = [
    "chromium", "google-chrome-stable", "brave", "brave-browser", "brave-origin", "vivaldi-stable",
    "microsoft-edge-stable", "helium-browser", "thorium-browser",
];

use crate::sys::re;

static SCHEME: LazyLock<Regex> = LazyLock::new(|| re(r"^[a-zA-Z][a-zA-Z0-9+.-]*:"));
static EXEC: LazyLock<Regex> = LazyLock::new(|| re(r"(?m)^Exec=(\S+)"));
static NOT_SLUG: LazyLock<Regex> = LazyLock::new(|| re(r"[^a-z0-9]+"));
static APP_ID: LazyLock<Regex> = LazyLock::new(|| re(r"^[a-z0-9-]+$"));
static EXEC_SPECIAL: LazyLock<Regex> = LazyLock::new(|| re(r#"(["`$\\])"#));
static TOUCH_ICON: LazyLock<Regex> = LazyLock::new(|| re(r#"(?i)<link[^>]*rel=["'][^"']*apple-touch-icon[^"']*["'][^>]*>"#));
static HREF: LazyLock<Regex> = LazyLock::new(|| re(r#"(?i)href=["']([^"']+)"#));

/// Launcher entries: ~/.local/share/applications.
fn apps() -> PathBuf {
    paths::home().join(".local/share/applications")
}

/// Outside ~/.local/share/hyprazur: that's HyprAzur's own code, replaced on every update.
fn data() -> PathBuf {
    paths::home().join(".local/share/hyprazur-webapps")
}

use crate::sys::text;

/// Run a program for what it prints ("" if it isn't there, fails or takes too long).
fn run(program: &str, args: &[&str]) -> String {
    let args: Vec<String> = args.iter().map(|a| a.to_string()).collect();
    sys::run(program, &args, 10).unwrap_or_default().trim().to_string()
}

// ------------------------------------------------------------------- urls --

/// The parts of a web address the entry needs.
struct Url<'a> {
    scheme: String,
    /// "user@host:port"
    netloc: &'a str,
    path: &'a str,
}

fn split_url(url: &str) -> Url<'_> {
    let (scheme, rest) = match SCHEME.find(url) {
        Some(m) => (url[..m.end() - 1].to_lowercase(), &url[m.end()..]),
        None => (String::new(), url),
    };
    let (netloc, rest) = match rest.strip_prefix("//") {
        Some(after) => after.split_at(after.find(['/', '?', '#']).unwrap_or(after.len())),
        None => ("", rest),
    };
    Url { scheme, netloc, path: &rest[..rest.find(['?', '#']).unwrap_or(rest.len())] }
}

impl Url<'_> {
    /// The host alone, lowercase: no user, no port.
    fn host(&self) -> Option<String> {
        let host = self.netloc.rsplit_once('@').map_or(self.netloc, |(_, h)| h);
        let host = match host.strip_prefix('[') {
            Some(v6) => v6.split(']').next().unwrap_or(""),
            None => host.split(':').next().unwrap_or(""),
        };
        Some(host.to_lowercase()).filter(|h| !h.is_empty())
    }

    fn origin(&self) -> String {
        format!("{}://{}", self.scheme, self.netloc)
    }
}

fn normalize_url(url: &str) -> Res<String> {
    let mut url = url.trim().to_string();
    if !SCHEME.is_match(&url) {
        url = format!("https://{url}");
    }
    let parts = split_url(&url);
    // --app treats javascript:, file: and data: as documents to run: only allow web pages.
    if !matches!(parts.scheme.as_str(), "http" | "https") || parts.netloc.is_empty() || url.chars().any(char::is_whitespace) {
        return Err("Use a web address like https://web.whatsapp.com".into());
    }
    Ok(url)
}

/// The Wayland app id Chromium gives an --app window: <browser>-<host>_<path, / as _>-Default.
fn window_class(url: &str, prefix: &str) -> String {
    if prefix.is_empty() {
        return String::new();
    }
    let parts = split_url(url);
    let path = if parts.path.is_empty() { "/" } else { parts.path };
    format!("{prefix}-{}_{}-Default", parts.host().unwrap_or_else(|| "None".into()), path.replace('/', "_"))
}

fn slug(name: &str) -> String {
    let lower = name.to_lowercase();
    NOT_SLUG.replace_all(&lower, "-").trim_matches('-').chars().take(40).collect()
}

/// A Desktop Entry string: no raw newlines/tabs (they'd start a new key).
pub(crate) fn desktop_escape(value: &str) -> String {
    let value = value.replace('\\', "\\\\").replace('\t', "\\t").replace('\r', "\\r").replace('\n', "\\n");
    match value.strip_prefix(' ') {
        Some(rest) => format!("\\s{rest}"),
        None => value,
    }
}

/// One quoted Exec argument (freedesktop Exec spec: escape " ` $ \, double %).
pub(crate) fn exec_arg(value: &str) -> String {
    format!("\"{}\"", EXEC_SPECIAL.replace_all(value, "\\$1").replace('%', "%%"))
}

// ---------------------------------------------------------------- browser --

fn desktop_exec(desktop_id: &str) -> String {
    let dirs = [apps(), paths::system("/usr/share/applications"), paths::system("/var/lib/flatpak/exports/share/applications")];
    for file in dirs.iter().map(|d| d.join(desktop_id)).filter(|f| f.is_file()) {
        let Ok(bytes) = fs::read(&file) else { continue };
        if let Some(m) = EXEC.captures(&String::from_utf8_lossy(&bytes)) {
            return m[1].to_string();
        }
    }
    String::new()
}

/// The default browser if it's Chromium-based, else the first installed one.
fn browser() -> Option<Value> {
    let default = run("xdg-settings", &["get", "default-web-browser"]);
    for (prefix, class) in BROWSERS {
        if default.starts_with(prefix) {
            let cmd = desktop_exec(&default);
            if !cmd.is_empty() && sys::which(&cmd).is_some() {
                let name = default.strip_suffix(".desktop").unwrap_or(&default);
                return Some(json!({"command": cmd, "classPrefix": class, "name": name, "default": true}));
            }
        }
    }
    let cmd = FALLBACKS.into_iter().find(|cmd| sys::which(cmd).is_some())?;
    let class = BROWSERS.iter().find(|(prefix, _)| cmd.starts_with(prefix)).map_or("", |(_, class)| class);
    Some(json!({"command": cmd, "classPrefix": class, "name": cmd, "default": false}))
}

// ------------------------------------------------------------------ icons --

fn offline() -> bool {
    // Tests never reach for the network.
    std::env::var_os("HYPRAZUR_OFFLINE").is_some_and(|v| !v.is_empty())
}

/// curl, limited to web addresses (also after redirects) and to `seconds`.
fn curl(url: &str, seconds: u64, more: &[&str]) -> Option<String> {
    if offline() {
        return None;
    }
    let time = seconds.to_string();
    let mut args = vec!["--fail", "--silent", "--location", "--proto", "=http,https", "--proto-redir", "=http,https",
                        "--max-time", &time, "--max-filesize", "2000000", "--user-agent", AGENT];
    args.extend_from_slice(more);
    args.extend_from_slice(&["--url", url]);
    let args: Vec<String> = args.iter().map(|a| a.to_string()).collect();
    sys::run_ok("curl", &args, seconds + 2)
}

/// Fetch a picture to `dest`. False if it can't be had or isn't a picture.
fn download(url: &str, dest: &Path) -> bool {
    let tmp = PathBuf::from(format!("{}.part", dest.display()));
    let fetch = || -> Option<()> {
        fs::create_dir_all(dest.parent()?).ok()?;
        let kind = curl(url, 8, &["--output", &text(&tmp), "--write-out", "%{content_type}"])?;
        let data = fs::read(&tmp).ok()?;
        let picture = kind.trim().starts_with("image/") || data.starts_with(b"\x89PNG\r\n\x1a\n");
        (data.len() >= 100 && picture).then_some(())?;
        fs::rename(&tmp, dest).ok()
    };
    let done = fetch().is_some();
    if !done {
        let _ = fs::remove_file(&tmp);
    }
    done
}

/// Where a link on a site's front page points.
fn join(origin: &str, href: &str) -> String {
    if SCHEME.is_match(href) {
        href.to_string()
    } else if let Some(rest) = href.strip_prefix("//") {
        format!("{}//{rest}", &origin[..origin.find("//").unwrap_or(0)])
    } else {
        format!("{origin}/{}", href.trim_start_matches('/'))
    }
}

/// The site's own large icon (apple-touch-icon), then Google's favicon service.
fn site_icon(url: &str, dest: &Path) -> bool {
    if offline() {
        return false;
    }
    let parts = split_url(url);
    let origin = parts.origin();
    if let Some(page) = curl(url, 6, &[]) {
        let page: String = page.chars().take(150_000).collect();
        let href = TOUCH_ICON.find(&page).and_then(|link| HREF.captures(link.as_str())).map(|m| m[1].to_string());
        if href.is_some_and(|href| download(&join(&origin, &href), dest)) {
            return true;
        }
    }
    download(&format!("{origin}/apple-touch-icon.png"), dest)
        || download(&format!("https://www.google.com/s2/favicons?domain={}&sz=256", parts.netloc), dest)
}

fn icon_cdn(name: &str) -> String {
    format!("https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/png/{name}.png")
}

/// "~/x" as a path in the home directory.
fn expand_user(path: &str) -> PathBuf {
    match path.strip_prefix('~') {
        Some("") => paths::home(),
        Some(rest) if rest.starts_with('/') => paths::home().join(&rest[1..]),
        _ => PathBuf::from(path),
    }
}

/// The app's icon: the one asked for (a file, an address, or a dashboard-icons name), else
/// one found by the app's name, else the site's own. Returns a file path or an icon name.
fn get_icon(app_id: &str, url: &str, icon: Option<&str>) -> Res<String> {
    let dest = data().join("icons").join(format!("{app_id}.png"));
    if let Some(icon) = icon.filter(|i| !i.is_empty()) {
        let file = expand_user(icon);
        if file.is_file() {
            let fail = |e: std::io::Error| format!("{}: {e}", dest.display());
            fs::create_dir_all(dest.parent().unwrap_or(Path::new("/"))).map_err(fail)?;
            fs::copy(&file, &dest).map_err(fail)?;
            return Ok(text(&dest));
        }
        let web = icon.starts_with("http://") || icon.starts_with("https://");
        if (web && download(icon, &dest)) || (APP_ID.is_match(icon) && download(&icon_cdn(icon), &dest)) {
            return Ok(text(&dest));
        }
    }
    if download(&icon_cdn(app_id), &dest) || site_icon(url, &dest) {
        return Ok(text(&dest));
    }
    Ok("applications-internet".into())
}

// ---------------------------------------------------------------- entries --

fn entries() -> Value {
    let mut files: Vec<PathBuf> = fs::read_dir(apps())
        .into_iter()
        .flatten()
        .flatten()
        .map(|e| e.path())
        .filter(|p| p.file_name().and_then(|n| n.to_str()).is_some_and(|n| n.starts_with(PREFIX) && n.ends_with(".desktop")))
        .collect();
    files.sort();
    let mut out = Vec::new();
    for file in files {
        let name = file.file_name().and_then(|n| n.to_str()).unwrap_or("").to_string();
        let Ok(bytes) = fs::read(&file) else { continue };
        let content = String::from_utf8_lossy(&bytes);
        let get = |key: &str| -> String {
            content.lines().find_map(|l| l.strip_prefix(key)?.strip_prefix('=')).unwrap_or("").to_string()
        };
        out.push(json!({
            "id": name[PREFIX.len()..name.len() - ".desktop".len()],
            "name": get("Name"),
            "url": get("X-HyprAzur-Url"),
            "icon": get("Icon"),
            "separateProfile": get("X-HyprAzur-Profile") == "separate",
            "desktop": name,
            "windowClass": get("StartupWMClass"),
            "hidden": get("NoDisplay") == "true",
        }));
    }
    Value::Array(out)
}

fn add(name: &str, url: &str, icon: Option<&str>, separate: bool, hidden: bool) -> Res<Value> {
    let name = name.trim();
    if name.is_empty() || name.contains('/') || name.chars().count() > 60 {
        return Err("Give the web app a short name (no slashes)".into());
    }
    let url = normalize_url(url)?;
    let b = browser()
        .ok_or("Web apps need a Chromium-based browser (Chromium, Chrome, Brave, Edge, Vivaldi). Install one first.")?;
    let app_id = Some(slug(name)).filter(|s| !s.is_empty()).unwrap_or_else(|| "webapp".into());
    // "Gmail" and "gmail!" are the same app id: adding the second would replace the first and
    // share its browser profile, so refuse instead. The same name again replaces the app (that is
    // how its address or icon is changed).
    let existing = fs::read_to_string(apps().join(format!("{PREFIX}{app_id}.desktop"))).ok();
    let same_name = |content: &str| content.lines().any(|l| l.strip_prefix("Name=") == Some(desktop_escape(name).as_str()));
    if let Some(content) = existing.filter(|content| !same_name(content)) {
        let other = content.lines().find_map(|l| l.strip_prefix("Name=")).unwrap_or(&app_id).to_string();
        return Err(format!("\"{other}\" already uses that name. Remove it first, or pick another name."));
    }
    let icon_path = get_icon(&app_id, &url, icon)?;
    let mut args = vec![compat::str(&b["command"]), exec_arg(&format!("--app={url}"))];
    if separate {
        let profile = data().join("profiles").join(&app_id);
        fs::create_dir_all(&profile).map_err(|e| format!("{}: {e}", profile.display()))?;
        args.push(exec_arg(&format!("--user-data-dir={}", profile.display())));
    }
    let mut lines = vec![
        "[Desktop Entry]".to_string(),
        "Version=1.0".into(),
        "Type=Application".into(),
        format!("Name={}", desktop_escape(name)),
        format!("Comment={} — web app", desktop_escape(split_url(&url).netloc)),
        format!("Exec={}", args.join(" ")),
        format!("Icon={}", desktop_escape(&icon_path)),
        "Terminal=false".into(),
        "Categories=Network;WebBrowser;".into(),
        "StartupNotify=true".into(),
    ];
    if hidden {
        lines.push("NoDisplay=true".into());
    }
    let class = window_class(&url, b["classPrefix"].as_str().unwrap_or(""));
    if !class.is_empty() {
        lines.push(format!("StartupWMClass={class}"));
    }
    lines.push("X-HyprAzur-WebApp=true".into());
    lines.push(format!("X-HyprAzur-Url={}", desktop_escape(&url)));
    lines.push(format!("X-HyprAzur-Profile={}", if separate { "separate" } else { "shared" }));
    let dir = apps();
    let desktop = format!("{PREFIX}{app_id}.desktop");
    fs::create_dir_all(&dir).map_err(|e| format!("{}: {e}", dir.display()))?;
    sys::write_atomic(&dir.join(&desktop), (lines.join("\n") + "\n").as_bytes())?;
    run("update-desktop-database", &[&text(&dir)]);
    Ok(json!({"ok": true, "id": app_id, "desktop": desktop, "icon": icon_path, "browser": b["name"]}))
}

fn remove(app_id: &str, keep_data: bool) -> Res<Value> {
    if !APP_ID.is_match(app_id) {
        return Err(format!("not a web app id: {app_id}"));
    }
    let dir = apps();
    let _ = fs::remove_file(dir.join(format!("{PREFIX}{app_id}.desktop")));
    let _ = fs::remove_file(data().join("icons").join(format!("{app_id}.png")));
    if !keep_data {
        let _ = fs::remove_dir_all(data().join("profiles").join(app_id));
    }
    run("update-desktop-database", &[&text(&dir)]);
    Ok(json!({"ok": true}))
}

pub fn main(args: &[String]) -> ExitCode {
    let has = |flag: &str| args.iter().any(|a| a == flag);
    let result = match (args.first().map(String::as_str), args.len()) {
        (Some("list"), _) => Ok(entries()),
        (Some("browser"), _) => Ok(browser().unwrap_or_else(|| json!({}))),
        (Some("add"), 3..) => {
            let icon = args.iter().position(|a| a == "--icon").map(|i| args.get(i + 1).map(String::as_str));
            match icon {
                Some(None) => Err("--icon needs a file, a web address or an icon name".to_string()),
                icon => add(&args[1], &args[2], icon.flatten(), has("--separate-profile"), has("--hidden")),
            }
        }
        (Some("remove"), 2..) => remove(&args[1], has("--keep-data")),
        _ => {
            eprintln!("{USAGE}");
            return ExitCode::from(2);
        }
    };
    match result {
        Ok(value) => {
            println!("{}", compat::dumps(&value, None));
            ExitCode::SUCCESS
        }
        Err(message) => {
            println!("{}", compat::dumps(&json!({"ok": false, "error": message}), None));
            ExitCode::FAILURE
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_web_addresses_are_accepted() {
        assert_eq!(normalize_url(" web.whatsapp.com ").unwrap(), "https://web.whatsapp.com");
        assert_eq!(normalize_url("http://10.0.0.2:8080/x?y=1#z").unwrap(), "http://10.0.0.2:8080/x?y=1#z");
        for bad in ["javascript:alert(1)", "file:///etc/passwd", "data:text/html,hi", "https://", "https://a b.com", "localhost:3000", ""] {
            assert!(normalize_url(bad).is_err(), "{bad}");
        }
    }

    #[test]
    fn window_class_matches_chromium() {
        assert_eq!(window_class("https://web.whatsapp.com", "brave"), "brave-web.whatsapp.com__-Default");
        assert_eq!(window_class("https://Mail.Example.com/u/0/?tab=1#inbox", "chrome"), "chrome-mail.example.com__u_0_-Default");
        assert_eq!(window_class("http://user:pw@host:8080/a", "chromium"), "chromium-host__a-Default");
        assert_eq!(window_class("http://[::1]:8080/", "chromium"), "chromium-::1__-Default");
        assert_eq!(window_class("https://example.com", ""), "");
    }

    #[test]
    fn names_and_arguments_are_escaped() {
        assert_eq!(slug("  My Mail (Work)!  "), "my-mail-work");
        assert_eq!(slug("ÉCOLE 42"), "cole-42");
        assert_eq!(slug("!!!"), "");
        assert_eq!(slug(&"a".repeat(60)).len(), 40);
        assert_eq!(desktop_escape(" a\tb\nc\\d"), "\\sa\\tb\\nc\\\\d");
        assert_eq!(exec_arg("--app=https://x.com/?q=50%&a=$HOME\"`"), "\"--app=https://x.com/?q=50%%&a=\\$HOME\\\"\\`\"");
    }

    #[test]
    fn links_resolve_against_the_site() {
        assert_eq!(join("https://x.com", "/icons/a.png"), "https://x.com/icons/a.png");
        assert_eq!(join("https://x.com", "icons/a.png"), "https://x.com/icons/a.png");
        assert_eq!(join("https://x.com", "//cdn.x.com/a.png"), "https://cdn.x.com/a.png");
        assert_eq!(join("https://x.com", "http://y.com/a.png"), "http://y.com/a.png");
    }
}
