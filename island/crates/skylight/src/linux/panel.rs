//! What System Settings > Island shows of this program and asks of it. The
//! settings themselves are lines in the settings file, which HyprAzur writes.
//! This is about the rest: the connections to AI tools and Discord, the apps
//! heard from, and plugins. It is written to a file in the user's runtime
//! folder, which the page watches, and what is clicked there comes back over
//! the socket.

use super::*;
use crate::sources::plugins::{knobs, Act, Listed};
use crate::views::menu::Pick;
use serde_json::{json, Value};
use std::os::unix::fs::OpenOptionsExt;
use std::path::PathBuf;

fn file() -> Option<PathBuf> {
    let run = std::env::var_os("XDG_RUNTIME_DIR").map(PathBuf::from).filter(|p| p.is_absolute())?;
    Some(run.join("hyprazur-island.json"))
}

/// Nothing is left that could be taken for the state of a program that runs.
pub(super) fn clear() {
    if let Some(file) = file() {
        let _ = std::fs::remove_file(file);
    }
}

/// Whole or not at all, and for nobody else to read.
fn write(text: &str) -> std::io::Result<()> {
    let Some(file) = file() else { return Ok(()) };
    let new = file.with_extension("json.new");
    let _ = std::fs::remove_file(&new);
    let mut out = std::fs::OpenOptions::new().write(true).create_new(true).mode(0o600).open(&new)?;
    std::io::Write::write_all(&mut out, text.as_bytes())?;
    std::fs::rename(new, file)
}

fn setting(f: &knobs::Field, value: Option<&Value>) -> Value {
    let mut row = json!({ "id": f.id, "label": f.label, "note": f.note, "hint": f.hint, "value": value });
    let (kind, more) = match &f.kind {
        knobs::Kind::Switch => ("switch", json!({})),
        knobs::Kind::Choice(all) => ("choice", json!({ "options": all.iter().map(|o| json!({ "value": o.0, "label": o.1 })).collect::<Vec<_>>() })),
        knobs::Kind::Number(from, to, unit) => ("number", json!({ "from": from, "to": to, "unit": unit })),
        knobs::Kind::Text => ("text", json!({})),
        // Only whether there is one. It is never shown again.
        knobs::Kind::Secret => ("secret", json!({ "value": null, "kept": value.and_then(Value::as_str).is_some_and(|v| !v.is_empty()) })),
        knobs::Kind::Button => ("button", json!({})),
    };
    row["kind"] = kind.into();
    for (key, value) in more.as_object().into_iter().flatten() {
        row[key] = value.clone();
    }
    row
}

fn plugin(p: &Listed) -> Value {
    let act = p.act.as_ref().map(|act| match act {
        Act::Say(text) => json!({ "text": text }),
        Act::Do { text, main, pick } => {
            let ask = match pick {
                Pick::Install(id, command) => json!({ "do": "install", "id": id, "command": command }),
                Pick::Uninstall(id) => json!({ "do": "uninstall", "id": id }),
                Pick::PluginSite(site) => json!({ "do": "site", "address": site }),
                _ => Value::Null,
            };
            json!({ "text": text, "main": main, "ask": ask })
        }
    });
    let values = knobs::values(&p.id, &p.settings);
    json!({
        "id": p.id, "name": p.name, "text": p.about.text, "author": p.about.author, "version": p.about.version,
        "website": p.about.website, "on": p.on, "command": p.command, "note": p.note, "act": act,
        "settings": p.settings.iter().map(|f| setting(f, values.get(&f.id))).collect::<Vec<_>>(),
    })
}

impl App {
    fn told(&self, trouble: Option<&str>) -> Value {
        let tools: Vec<Value> = ai::TOOLS.into_iter().enumerate().map(|(i, tool)| {
            let on = self.tool_on(i);
            let heard = self.views.ai.as_ref().is_some_and(|v| v.heard(i));
            let note = match (on, heard) {
                (false, _) => "",
                (true, _) if i == 1 && !connect::connected(1) => "To answer it on the island, turn this off and on again",
                (true, _) if i == 1 => "To answer it on the island, type /hooks in it and trust HyprAzur's hook",
                (true, false) => "Appears after your next message",
                (true, true) => "",
            };
            json!({
                "name": ai::name(tool), "found": connect::available(i), "on": on, "note": note, "trouble": self.disconnect_trouble[i],
                // Only that one can ask before each command.
                "commands": (ai::TOOLS[i] == ai::AGENT).then_some(self.config.commands),
            })
        }).collect();
        let stage = self.stage();
        let (all, offers) = (plugins::list(), if store::shown() { Some(store::offers()) } else { None });
        json!({
            "monitors": self.windows.places(),
            "tools": tools,
            "apps": self.notices.choices().into_iter().map(|a| a.0).collect::<Vec<_>>(),
            "discord": {
                "on": stage == Stage::On, "waiting": stage == Stage::Waiting,
                "trouble": stage.trouble().map(Trouble::long),
            },
            "github": self.github_note(),
            "plugins": all.iter().map(plugin).collect::<Vec<_>>(),
            "store": offers.map(|(stage, all)| json!({
                "reading": stage == store::Stage::Reading, "offline": stage == store::Stage::Offline,
                "plugins": all.iter().map(plugin).collect::<Vec<_>>(),
            })),
            "trouble": trouble.or(self.save_trouble.as_deref()),
        })
    }

    /// Brings the page in System Settings up to date.
    pub(super) fn publish(&mut self, trouble: Option<&str>) {
        let now = self.told(trouble);
        self.tell(now);
    }

    /// Says where it shows. The bars on other monitors show its part meanwhile.
    pub(super) fn publish_place(&mut self) {
        let mut now = self.told.clone();
        now["monitors"] = self.windows.places().into();
        self.tell(now);
    }

    fn tell(&mut self, now: Value) {
        if now == self.told {
            return;
        }
        match write(&now.to_string()) {
            Ok(()) => self.told = now,
            Err(e) => eprintln!("skylight: could not tell HyprAzur's shell: {e}"),
        }
    }

    /// Something was clicked there.
    pub(super) fn asked_for(&mut self, what: &Value) -> Result<()> {
        let text = |key: &str| what[key].as_str().unwrap_or_default().to_owned();
        let command = || -> Vec<String> { what["command"].as_array().into_iter().flatten().filter_map(|w| w.as_str().map(Into::into)).collect() };
        let on = what["on"] == true;
        let pick = match what["do"].as_str().unwrap_or_default() {
            // It may have changed since it was shown, so this says which way.
            "tool" => match what["tool"].as_u64().map(|i| i as usize).filter(|i| *i < ai::TOOLS.len()) {
                Some(i) if self.tool_on(i) != on => Pick::Tool(i),
                _ => return self.fill_settings(None, None),
            },
            "commands" if self.config.commands != on => Pick::Commands,
            "discord" if sources::voice::linked() != on => Pick::Voice,
            "plugin" if plugins::list().iter().any(|p| p.id == text("id") && p.on != on) => Pick::Plugin(text("id"), command()),
            "set" => Pick::PluginSet(text("id"), text("field"), what["value"].clone()),
            "press" => Pick::PluginDo(text("id"), text("field")),
            "install" => Pick::Install(text("id"), command()),
            "uninstall" => Pick::Uninstall(text("id")),
            "site" if text("address").starts_with("https://") => Pick::PluginSite(text("address")),
            "folder" => Pick::PluginFolder,
            "again" => Pick::StoreAgain,
            "store" => {
                if on { store::open() } else { store::close() }
                return self.fill_settings(None, None);
            }
            // The page was opened, and wants to know what is new.
            _ => {
                self.sync_plugins()?;
                return self.fill_settings(None, None);
            }
        };
        self.picked(pick, true)
    }
}
