pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons

// System Settings backend for the UI. Reads go through Config (schema +
// settings.json + not-yet-written edits) and, for Hyprland options nobody has
// set, the values Hyprland is running with. Writes are shown immediately,
// previewed live in Hyprland where possible, and written by
// `hyprazur settings patch` (the backend, core/) after a short pause.
Singleton {
  id: root

  readonly property var schema: Config.schema
  property var live: ({})          // "dotted.key" -> value Hyprland runs with (unset Hyprland keys)
  property var overrides: ({})     // "dotted.key" -> { live, source } (your own config files win)
  property bool relogin: false     // a change needs a new login (environment)
  property bool restartShell: false
  property string error: ""
  property string warning: ""
  readonly property bool busy: _patching
  property var lastResult: ({})
  // Bumps after every write, for pages that read generated files (e.g. keybinds.json).
  property int revision: 0
  // A risky change (display layout) is applied but not confirmed: it reverts itself
  // at this time (ms since epoch) unless confirmChange() runs. 0 = nothing pending.
  property real confirmUntil: 0

  function spec(key) {
    return schema[key] || {}
  }

  function get(key) {
    const p = Config.pending
    if (key in p && p[key] !== null) return p[key]
    if (!(key in p) && key in Config.userFlat) return Config.userFlat[key]
    const s = spec(key)
    if (s.hypr) return live[key]
    return s.default
  }

  // True when the key differs from the shipped default (it's stored in settings.json).
  function isSet(key) {
    const p = Config.pending
    if (key in p) return p[key] !== null
    return key in Config.userFlat
  }

  function set(key, value) {
    const next = Object.assign({}, Config.pending)
    next[key] = value
    Config.pending = next
    _queue[key] = value
    const s = spec(key)
    if (s.live && s.hypr && value !== null) preview(s.hypr, value)
    flushTimer.restart()
  }

  function reset(key) {
    set(key, null)
  }

  function resetMany(keys) {
    for (const k of keys) if (isSet(k)) set(k, null)
  }

  // Write queued changes now (e.g. when the window closes).
  function flush() {
    flushTimer.stop()
    if (Object.keys(_queue).length === 0) return
    if (_patching) { _dirty = true; return }
    _patching = true
    _sent = _queue
    _queue = {}
    patchProc.command = [Paths.cli, "settings", "patch", JSON.stringify(_sent)]
    patchProc.running = true
  }

  // Keep / undo the last risky change (see revert/confirm in core/src/apply.rs).
  function confirmChange() {
    confirmUntil = 0
    Quickshell.execDetached([Paths.cli, "settings", "confirm"])
  }
  function revertChange() {
    confirmUntil = 0
    revertProc.running = true
  }

  // Write now instead of after the pause (e.g. an Apply button).
  function flushNow() {
    flush()
  }

  // A Process ignores `running = true` while it runs: a refresh asked for meanwhile
  // runs again once the current one is done (it may predate the latest write).
  function refresh() {
    if (liveProc.running) liveProc.again = true; else liveProc.running = true
    if (checkProc.running) checkProc.again = true; else checkProc.running = true
  }

  // ---- live preview (hyprctl eval) -----------------------------------------
  function lua(value) {
    if (typeof value === "boolean") return value ? "true" : "false"
    if (typeof value === "number") return String(value)
    return '"' + String(value).replace(/\\/g, "\\\\").replace(/"/g, '\\"') + '"'
  }

  function preview(option, value) {
    _previews[option] = value
    if (!previewTimer.running) previewTimer.start()
  }

  property var _previews: ({})
  property var _queue: ({})
  property var _sent: ({})
  property bool _dirty: false
  // A write is under way (Process.running turns true only once it has started).
  property bool _patching: false

  Timer {
    id: previewTimer
    interval: 50
    onTriggered: {
      const tree = {}
      for (const option in root._previews) {
        const parts = option.split(".")
        let node = tree
        for (let i = 0; i < parts.length - 1; i++) node = node[parts[i]] = node[parts[i]] || {}
        node[parts[parts.length - 1]] = root._previews[option]
      }
      root._previews = {}
      const toLua = n => typeof n === "object" ? "{ " + Object.keys(n).map(k => `${k} = ${toLua(n[k])}`).join(", ") + " }" : root.lua(n)
      Quickshell.execDetached(["hyprctl", "eval", `hl.config(${toLua(tree)})`])
    }
  }

  Timer {
    id: flushTimer
    interval: 250
    onTriggered: root.flush()
  }

  // Handled once the process is gone (running false), whether it exited — with or
  // without output — or never started, so _sent and Config.pending always settle.
  Process {
    id: patchProc
    property int exitCode: -1
    stdout: StdioCollector { id: patchOut }
    stderr: StdioCollector { id: patchErr }
    onExited: code => exitCode = code
    onRunningChanged: {
      if (running) return
      const code = exitCode
      exitCode = -1
      root._patching = false
      root._patched(code, patchOut.text, patchErr.text)
    }
  }
  function _patched(code, out, err) {
    let result
    try { result = JSON.parse(out) } catch (e) { result = null }
    if (!result || typeof result !== "object") {
      const why = err.trim().split("\n").pop().replace(/^hyprazur: /, "")
      result = { ok: false, errors: [code < 0 ? "Couldn't run hyprazur to save settings" : "Couldn't save settings" + (why ? ": " + why : "")] }
      console.warn("Settings: settings patch failed (exit " + code + "):", err.trim())
    } else if (code !== 0 && result.ok !== false) {
      result.ok = false
    }
    root.lastResult = result
    root.revision++
    root.error = (result.errors || []).join("\n") || (result.ok === false ? "Couldn't save settings" : "")
    root.warning = (result.warnings || []).join("\n")
    if (result.confirm) root.confirmUntil = Date.now() + result.confirm * 1000
    if (result.relogin) root.relogin = true
    if (result.restartShell) root.restartShell = true
    Config.reloadUser()
    // Drop the edits that are now in settings.json (unless they changed again meanwhile).
    const next = Object.assign({}, Config.pending)
    for (const k in root._sent) if (k in next && next[k] === root._sent[k] && !(k in root._queue)) delete next[k]
    if (!result.ok) for (const k in root._sent) delete next[k]
    Config.pending = next
    if ((result.domains || []).indexOf("hyprland") >= 0 || !result.ok) root.refresh()
    root._sent = {}
    if (root._dirty || Object.keys(root._queue).length) { root._dirty = false; Qt.callLater(root.flush) }
  }

  Process {
    id: revertProc
    command: [Paths.cli, "settings", "revert"]
    onExited: { Config.reloadUser(); root.refresh() }
  }

  Process {
    id: liveProc
    property bool again: false
    onRunningChanged: if (!running && again) { again = false; Qt.callLater(() => liveProc.running = true) }
    command: [Paths.cli, "settings", "effective"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const data = JSON.parse(text)
          const out = {}
          for (const k in data) if (root.spec(k).hypr) out[k] = data[k].value
          root.live = out
        } catch (e) { console.warn("Settings:", e) }
      }
    }
  }

  Process {
    id: checkProc
    property bool again: false
    onRunningChanged: if (!running && again) { again = false; Qt.callLater(() => checkProc.running = true) }
    command: [Paths.cli, "settings", "check"]
    stdout: StdioCollector {
      onStreamFinished: { try { root.overrides = JSON.parse(text) } catch (e) { root.overrides = {} } }
    }
  }
}
