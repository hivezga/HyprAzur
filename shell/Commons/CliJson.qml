import QtQuick
import Quickshell.Io

// Runs a command that prints JSON (usually `hyprazur … --json`) and keeps the answer.
//   data     the parsed answer (null until the first good run; kept when a later run fails)
//   error    "" or why the last run failed: it couldn't start, exited non-zero, printed
//            something that isn't JSON, or answered {"ok": false, "error(s)": …}
//   loading  a run is in progress
//   run()    start it; while it's running, one more run is queued for when it's done
// loaded(data) fires after each good run, failed(error) after each failed one.
QtObject {
  id: root

  property var command: []
  property var data: null
  property string error: ""
  readonly property bool loading: _busy
  // Commands that print nothing on success (or plain text) can opt out of parsing.
  property bool expectJson: true
  signal loaded(var data)
  signal failed(string error)

  property bool _again: false
  property bool _exited: false
  // Own flag: Process.running turns true only once the process has actually started.
  property bool _busy: false

  function run() {
    if (_busy) { _again = true; return }
    _busy = true
    proc.command = root.command
    proc.running = true
  }

  function clearError() { error = "" }

  function _what() {
    const c = root.command || []
    return c.length ? c.map(a => String(a).split("/").pop()).slice(0, 3).join(" ") : "command"
  }

  function _fail(message) {
    error = message
    console.warn(`CliJson: ${(root.command || []).join(" ")}: ${message}`)
    failed(message)
  }

  function _finish(code) {
    const out = stdoutCollector.text
    const err = stderrCollector.text.trim()
    let parsed
    try { parsed = JSON.parse(out) } catch (e) { parsed = undefined }
    const okFalse = parsed && typeof parsed === "object" && !Array.isArray(parsed) && parsed.ok === false
    if (okFalse) {
      const why = parsed.error || (parsed.errors || []).join("\n")
      _fail(why || `${_what()} failed`)
    } else if (code !== 0) {
      _fail(err.split("\n").pop().replace(/^hyprazur: /, "") || `${_what()} failed (exit code ${code})`)
    } else if (parsed === undefined && root.expectJson) {
      _fail(`Couldn't read the answer from ${_what()}`)
    } else {
      const result = root.expectJson ? parsed : out
      error = ""
      data = result
      loaded(result)
    }
  }

  function _rerun() {
    if (!_again) return
    _again = false
    Qt.callLater(root.run)
  }

  property Process proc: Process {
    stdout: StdioCollector { id: stdoutCollector }
    stderr: StdioCollector { id: stderrCollector }
    // The output streams are complete by the time exited() arrives.
    onExited: code => { root._exited = true; root._finish(code) }
    onRunningChanged: {
      if (running) return
      // No exited(): the program couldn't be started at all.
      if (!root._exited) root._fail(`Couldn't run ${root._what()}`)
      root._exited = false
      root._busy = false
      root._rerun()
    }
  }
}
