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

  property bool locked: false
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
    stdout: StdioCollector { onStreamFinished: root.lockout = text.trim() }
  }
  Timer {
    interval: 1000
    repeat: true
    triggeredOnStart: true
    running: root.locked || root.previewing
    onTriggered: lockoutProc.running = true
  }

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
    pam.start()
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
