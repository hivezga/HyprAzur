import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// Idle timeouts and the lock screen's look.
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  property bool paused: false
  property var faillock: ({})

  function duration(seconds) {
    if (seconds % 3600 === 0) return (seconds / 3600) + (seconds === 3600 ? " hour" : " hours")
    if (seconds % 60 === 0) return (seconds / 60) + (seconds === 60 ? " minute" : " minutes")
    return (seconds / 60).toFixed(1).replace(".5", "½").replace(".0", "") + " minutes"
  }
  // Presets in minutes, plus whatever value is set now (e.g. 330 s from an older config).
  function minutes(key, list, never) {
    const opts = [{ value: 0, label: never }].concat(list.map(m => ({ value: m * 60, label: duration(m * 60) })))
    const cur = Settings.get(key)
    if (cur && !opts.some(o => o.value === cur)) opts.push({ value: cur, label: duration(cur) })
    return opts.sort((a, b) => a.value - b.value)
  }
  function refreshPaused() { pausedProc.running = true }
  Component.onCompleted: refreshPaused()

  Process {
    id: pausedProc
    command: ["systemctl", "--user", "is-active", "--quiet", "hyprazur-idle-inhibit.service"]
    onExited: code => page.paused = code === 0
  }
  Process {
    running: true
    command: ["sh", "-c", "grep -E '^\\s*(deny|unlock_time)\\s*=' /etc/security/faillock.conf 2>/dev/null"]
    stdout: StdioCollector {
      onStreamFinished: {
        const out = {}
        for (const line of text.split("\n")) {
          const m = line.match(/^\s*(\w+)\s*=\s*(\d+)/)
          if (m) out[m[1]] = parseInt(m[2])
        }
        page.faillock = out
      }
    }
  }
  Timer { id: pausedTimer; interval: 600; onTriggered: page.refreshPaused() }

  SettingsGroup {
    title: "When the computer is idle"

    ChoiceRow {
      key: "idle.lockAfter"
      title: "Lock the screen after"
      options: page.minutes("idle.lockAfter", [1, 2, 3, 5, 10, 15, 20, 30, 60], "Never")
    }
    ChoiceRow {
      key: "idle.screenOffAfter"
      title: "Turn screens off after"
      options: page.minutes("idle.screenOffAfter", [1, 2, 3, 5, 6, 10, 15, 20, 30, 60], "Never")
    }
    ChoiceRow {
      key: "idle.suspendAfter"
      title: "Sleep after"
      options: page.minutes("idle.suspendAfter", [15, 20, 30, 45, 60, 120, 180], "Never")
    }
    SwitchRow { key: "idle.lockBeforeSleep"; title: "Lock before sleeping" }
    SwitchRow {
      anchor: "idle.pause"
      title: "Pause idle locking"
      subtitle: "Keep the screen awake until you turn this off (SUPER + CTRL + I)"
      checked: page.paused
      onToggled: { Cli.hyprazur(["toggle", "idle"]); pausedTimer.restart() }
    }
  }

  SettingsGroup {
    title: "Lock screen"

    ChoiceRow {
      key: "lock.clockFormat"
      title: "Clock"
      options: [
        { value: "%H:%M", label: "14:30" }, { value: "%-I:%M", label: "2:30" },
        { value: "%-I:%M %p", label: "2:30 PM" }, { value: "%H:%M:%S", label: "14:30:05" }
      ]
    }
    ChoiceRow {
      key: "lock.dateFormat"
      title: "Date"
      options: [
        { value: "%A, %d %B", label: "Monday, 05 October" }, { value: "%A, %B %-d", label: "Monday, October 5" },
        { value: "%a %d %b %Y", label: "Mon 05 Oct 2026" }, { value: "%Y-%m-%d", label: "2026-10-05" },
        { value: "", label: "Don't show the date" }
      ]
    }
    SegmentedRow {
      key: "lock.background"
      title: "Background"
      options: [{ value: "screenshot", label: "Blurred desktop" }, { value: "wallpaper", label: "Wallpaper" }]
    }
    SliderRow { key: "lock.blurPasses"; title: "Blur" }
    SliderRow { key: "lock.brightness"; title: "Brightness"; percent: true }
    ChoiceRow {
      key: "lock.monitor"
      title: "Show the clock and password on"
      options: [{ value: "", label: "Every screen" }].concat(Quickshell.screens.map(s => ({ value: s.name, label: s.name + (s.model ? " · " + s.model : "") })))
    }
    ButtonRow {
      title: "Lock now"
      subtitle: "See how it looks (unlock with your password)"
      buttonText: "Lock"
      buttonIcon: "󰌾"
      onPressed: Cli.hyprazur(["power", "lock"])
    }
  }

  SettingsGroup {
    title: "Advanced"
    footer: "The shell's own lock screen is newer; preview it before switching. Failed password attempts are limited by the system (pam_faillock)" +
            (page.faillock.deny ? `: ${page.faillock.deny} tries, then a ${Math.round((page.faillock.unlock_time || 600) / 60)}-minute wait.` : ".")

    SegmentedRow {
      key: "lock.engine"
      title: "Lock screen"
      options: [{ value: "hyprlock", label: "hyprlock" }, { value: "shell", label: "HyprAzur shell" }]
    }
    ButtonRow {
      visible: Settings.get("lock.engine") === "shell"
      title: "Preview the shell lock screen"
      subtitle: "Doesn't lock; press Escape to close"
      buttonText: "Preview"
      onPressed: Cli.hyprazur(["lock", "--preview"])
    }
    SegmentedRow {
      key: "idle.engine"
      title: "Idle timers run in"
      options: [{ value: "hypridle", label: "hypridle" }, { value: "shell", label: "HyprAzur shell" }]
    }
  }
}
