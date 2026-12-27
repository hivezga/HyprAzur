//! Watches the notifications apps send to the desktop, over D-Bus. Nothing is
//! answered or changed; the desktop shows them as before.

use super::{chat, message, picked, Notice, Notices};
use crate::sources::apps::{entry, entries, picture};
use crate::sources::{bus, post, Event};
use std::collections::HashMap;
use zbus::blocking::{fdo::MonitoringProxy, MessageIterator};
use zbus::zvariant::OwnedValue;
use zbus::MatchRule;

/// Name, replaced id, icon, summary, body, actions, hints, time shown.
type Sent = (String, u32, String, String, String, Vec<String>, HashMap<String, OwnedValue>, i32);

impl Notices {
    /// `side` is the icon size to decode, in pixels.
    pub fn start(allowed: Vec<String>, side: u32) -> Self {
        let me = Self::default();
        me.allow(allowed);
        let shared = me.clone();
        std::thread::spawn(move || watch(&shared, side));
        me
    }
}

/// What an app asked the desktop to show, by either of the two ways.
struct Heard {
    /// Name the app gave, or its desktop entry's.
    app: String,
    entry: String,
    icon: String,
    title: String,
    body: String,
    /// Critical ones come through do not disturb.
    urgent: bool,
}

/// Whether HyprAzur's do not disturb is on.
fn silenced() -> bool {
    let home = std::path::PathBuf::from(std::env::var_os("HOME").unwrap_or_default());
    let text = std::fs::read_to_string(home.join(".local/state/hyprazur/shell-state.json")).unwrap_or_default();
    serde_json::from_str::<serde_json::Value>(&text).is_ok_and(|v| v["dnd"] == true)
}

fn hear(message: &zbus::Message) -> Option<Heard> {
    let header = message.header();
    let body = message.body();
    match header.member()?.as_str() {
        "Notify" => {
            let (app, _, icon, title, text, _, hints, _) = body.deserialize::<Sent>().ok()?;
            let entry = hints.get("desktop-entry").and_then(bus::text).unwrap_or_default();
            let urgent = hints.get("urgency").and_then(|v| u8::try_from(v).ok()) == Some(2);
            Some(Heard { app, entry, icon, title, body: text, urgent })
        }
        // The way GNOME's own apps use.
        "AddNotification" => {
            let (entry, _, parts) = body.deserialize::<(String, String, HashMap<String, OwnedValue>)>().ok()?;
            let text = |key| parts.get(key).and_then(bus::text).unwrap_or_default();
            Some(Heard { app: String::new(), title: text("title"), body: text("body"), entry, icon: String::new(), urgent: false })
        }
        _ => None,
    }
}

fn watch(shared: &Notices, side: u32) -> Option<()> {
    // A monitor can do nothing else, so it has its own connection.
    let bus = zbus::blocking::Connection::session().ok()?;
    let rule = |interface: &'static str, member: &'static str| {
        let rule = MatchRule::builder().msg_type(zbus::message::Type::MethodCall);
        Some(rule.interface(interface).ok()?.member(member).ok()?.build())
    };
    let rules = [
        rule("org.freedesktop.Notifications", "Notify")?,
        rule("org.gtk.Notifications", "AddNotification")?,
    ];
    MonitoringProxy::new(&bus).ok()?.become_monitor(&rules, 0).ok()?;
    let mut last = (String::new(), String::new(), String::new());
    let installed = entry(entries(), "org.telegram.desktop", None);
    if let Some(e) = installed {
        shared.0 .0.lock().unwrap().apps.push(e.name.clone());
    }
    for sent in MessageIterator::from(bus).flatten() {
        let Some(heard) = hear(&sent) else { continue };
        let asked = if heard.entry.is_empty() { &heard.app } else { &heard.entry };
        let known = entry(entries(), asked, None);
        let name = label(known.map_or(asked, |e| &e.name));
        if name.is_empty() {
            continue;
        }
        let title = one_line(&heard.title);
        let detail = one_line(&heard.body);
        // The desktop passes some on to a second service.
        let now = (name.clone(), title.clone(), detail.clone());
        if now == last {
            continue;
        }
        last = now;
        let wanted = {
            let mut s = shared.0 .0.lock().unwrap();
            if !s.apps.contains(&name) {
                s.apps.push(name.clone());
            }
            picked(&s.allowed, &name)
        };
        if wanted && (heard.urgent || !silenced()) {
            let icon = [heard.icon.as_str(), known.map_or("", |e| e.icon.as_str())]
                .iter()
                .find_map(|i| picture(i.strip_prefix("file://").unwrap_or(i), side));
            let id = known.map_or_else(|| asked.clone(), |e| e.id.clone());
            let title = if title.is_empty() { name } else { title };
            let (title, body) = if chat(&id) || chat(&heard.app) {
                message(&[title]).unwrap_or_default()
            } else {
                (title, detail)
            };
            post(Event::Notice(Box::new(Notice { id, title, body, icon, round: false })));
        }
    }
    Some(())
}

/// The name of an app as the settings can keep it: on one line, in a list with
/// commas. Any program can send one, so it must not end up as other settings.
fn label(name: &str) -> String {
    one_line(&name.replace(',', " "))
}

/// Text without markup or line breaks.
fn one_line(text: &str) -> String {
    let mut plain = String::new();
    let mut tag = false;
    for c in text.chars() {
        match c {
            '<' => tag = true,
            '>' if tag => tag = false,
            c if !tag => plain.push(c),
            _ => {}
        }
    }
    let plain = plain.replace("&lt;", "<").replace("&gt;", ">").replace("&quot;", "\"").replace("&apos;", "'").replace("&amp;", "&");
    plain.split_whitespace().collect::<Vec<_>>().join(" ")
}

#[cfg(test)]
mod tests {
    #[test]
    fn markup_is_removed() {
        assert_eq!(super::one_line("<b>Hi</b>\n a &amp;lt; b"), "Hi a &lt; b");
    }

    #[test]
    fn a_name_cannot_become_other_settings() {
        assert_eq!(super::label("Mail\nprivate = no, Chat"), "Mail private = no Chat");
        assert_eq!(super::label("Team Chat"), "Team Chat");
    }
}
