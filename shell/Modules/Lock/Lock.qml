import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pam
import qs.Commons

// HyprAzur lock screen (ext-session-lock + PAM).
// Off by default: hyprlock stays the locker until you opt in with
//   touch ~/.local/state/hyprazur/shell-lock
// Try the look first, without locking:  hyprazur lock --preview
Scope {
  id: root

  // The lock state outlives this instance: a marker in $XDG_RUNTIME_DIR (gone at
  // logout/reboot) is read synchronously when the shell is (re)created, so a hot
  // reload or a crash-restart comes back locked instead of unlocking the session.
  // (A reloaded WlSessionLock adopts the old lock; locked=false would release it.)
  property bool locked: lockMarker.text().trim() === "locked"
  onLockedChanged: {
    lockMarker.setText(locked ? "locked\n" : "")
    if (locked) lockoutProc.running = true
  }
  FileView {
    id: lockMarker
    path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/hyprazur-shell-locked"
    blockLoading: true
    printErrors: false
  }
  property string password: ""
  property bool busy: false
  property bool error: false
  property string message: ""
  property bool previewing: false
  property string lockout: ""      // non-empty while pam_faillock has the account locked
  signal failed()

  Process {
    id: lockoutProc
    command: [Paths.cli, "lockout-status"]
    stdout: StdioCollector { onStreamFinished: root.lockoutSaid(text.trim()) }
  }
  // pam_faillock countdown: asked after a failed attempt, then counted down here from
  // the time it gave ("locked for 9 min 41 s"), and asked once more when that runs out.
  property string _lockoutText: ""
  property real _unlockAt: 0       // ms since epoch, 0 = unknown
  readonly property var _waitPattern: /(?:(\d+) min )?(\d+) s\b/
  function lockoutSaid(t) {
    const m = t.match(_waitPattern)
    _lockoutText = t
    _unlockAt = m ? Date.now() + (parseInt(m[1] || "0") * 60 + parseInt(m[2])) * 1000 : 0
    renderLockout()
  }
  function renderLockout() {
    if (!_unlockAt) { lockout = _lockoutText; return }
    const total = Math.max(0, Math.ceil((_unlockAt - Date.now()) / 1000))
    const mins = Math.floor(total / 60), secs = total % 60
    lockout = _lockoutText.replace(_waitPattern, mins > 0 ? `${mins} min ${String(secs).padStart(2, "0")} s` : `${secs} s`)
  }
  Timer {
    interval: 1000
    repeat: true
    running: (root.locked || root.previewing) && root.lockout !== ""
    onTriggered: {
      if (root._unlockAt && Date.now() < root._unlockAt) root.renderLockout()
      else lockoutProc.running = true      // over, or no time to count down: ask again
    }
  }
  onPreviewingChanged: if (previewing) lockoutProc.running = true

  function submit() {
    if (root.busy || root.password === "") return
    if (root.previewing && !root.locked) {
      // Preview never authenticates; just demonstrate the failure state.
      root.password = ""
      root.error = true
      root.message = "Preview — press Esc to close"
      root.failed()
      return
    }
    root.busy = true
    root.error = false
    // It couldn't even start (no PAM file): nothing will answer, so take a new try.
    if (!pam.start() && root.busy) {
      root.busy = false
      root.password = ""
      root.error = true
      root.message = "Couldn't check the password"
      root.failed()
    }
  }

  PamContext {
    id: pam
    // hyprlock's PAM file ("auth include login") — already installed, no sudo needed.
    config: "hyprlock"

    onResponseRequiredChanged: {
      if (responseRequired) respond(root.password)
    }
    onCompleted: result => {
      root.busy = false
      if (result === PamResult.Success) {
        root.password = ""
        root.error = false
        root.locked = false
      } else {
        root.password = ""
        root.error = true
        root.message = result === PamResult.MaxTries ? "Too many attempts" : (pam.messageIsError && pam.message ? pam.message : "Wrong password")
        lockoutProc.running = true
        root.failed()
      }
    }
  }

  WlSessionLock {
    locked: root.locked
    // Unlocked from outside (the compositor or another locker took over): forget our lock.
    onLockedChanged: if (!locked && root.locked) root.locked = false

    WlSessionLockSurface {
      color: Theme.backgroundDarker
      LockContent {
        anchors.fill: parent
        lock: root
      }
    }
  }

  // Non-locking preview of the lock screen (fullscreen overlay, Esc closes).
  LazyLoader {
    active: root.previewing
    PanelWindow {
      anchors { top: true; bottom: true; left: true; right: true }
      exclusiveZone: -1
      WlrLayershell.namespace: "hyprazur-lock-preview"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
      LockContent {
        anchors.fill: parent
        lock: root
        focus: true
        Keys.onEscapePressed: root.previewing = false
      }
      MouseArea { anchors.fill: parent; acceptedButtons: Qt.RightButton; onClicked: root.previewing = false }
    }
  }

  IpcHandler {
    target: "lock"
    function lock(): void { root.previewing = false; root.error = false; root.password = ""; root.locked = true }
    function preview(): void { root.error = false; root.password = ""; root.previewing = true }
    function closePreview(): void { root.previewing = false }
    function isLocked(): bool { return root.locked }
  }
}
