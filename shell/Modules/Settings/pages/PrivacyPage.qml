import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// What the desktop remembers and who may see your screen.
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  property int clipCount: -1
  function countClips() { clipCountProc.running = true }
  Component.onCompleted: countClips()
  Process {
    id: clipCountProc
    command: ["sh", "-c", "cliphist list 2>/dev/null | wc -l"]
    stdout: StdioCollector { onStreamFinished: page.clipCount = parseInt(text) || 0 }
  }

  SettingsGroup {
    title: "Clipboard history"
    footer: "Copies that password managers mark as secret (KeePassXC, Bitwarden desktop…) are never kept. Browser extensions and terminals don't mark them, so clear the history after copying a password from those — or keep it only until the screen locks."

    SwitchRow {
      key: "privacy.clipboard.enabled"
      icon: "󰅍"
      iconTint: Theme.accent
      title: "Remember what you copy"
      subtitle: Settings.get("privacy.clipboard.enabled") ? "SUPER + CTRL + V shows your history" : "Paused: new copies aren't kept"
    }
    SegmentedRow {
      key: "privacy.clipboard.keep"
      title: "Keep history"
      options: [{ value: "always", label: "Across restarts" }, { value: "logout", label: "Until you log out" },
                { value: "lock", label: "Until the screen locks" }]
    }
    ChoiceRow {
      key: "privacy.clipboard.maxItems"
      title: "Remember up to"
      options: [100, 250, 500, 750, 1500, 3000].map(n => ({ value: n, label: n + " copies" }))
    }
    ButtonRow {
      title: "Clear clipboard history"
      subtitle: page.clipCount < 0 ? "" : page.clipCount === 1 ? "1 copy remembered" : page.clipCount + " copies remembered"
      buttonText: "Clear"
      destructive: true
      onPressed: { Quickshell.execDetached(["cliphist", "wipe"]); clearTimer.restart() }
      Timer { id: clearTimer; interval: 400; onTriggered: page.countClips() }
    }
  }

  SettingsGroup {
    title: "Your screen"

    SwitchRow {
      key: "privacy.screencopy.enforce"
      icon: "󰹑"
      iconTint: Theme.orange
      title: "Only trusted programs can read the screen"
      subtitle: "Others must ask first; plugins are refused. Applies after you log out and back in"
    }
    SwitchRow {
      key: "privacy.recording.ask"
      title: "Ask what to record"
      subtitle: "Screen recordings (ALT + PRINT) open the screen-sharing dialog first"
    }
  }

  SettingsGroup {
    title: "Notifications"
    SwitchRow {
      key: "privacy.notifications.images"
      title: "Load pictures linked in notifications"
      subtitle: "Off: the sender can't tell you saw it. Icons and attached pictures always show"
    }
  }

  SettingsGroup {
    title: "Lock screen"
    NavRow {
      title: "Lock screen & idle"
      subtitle: "When the screen locks, its background, and clearing the clipboard on lock (above)"
      onClicked: page.nav.open("lock", "")
    }
  }
}
