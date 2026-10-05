import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// Power profile, the power button, and the CPU scheduler (sched-ext).
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  property string scxStatus: ""
  property var schedulers: []
  property var modes: []
  property string scxSched: ""
  property string scxMode: ""
  property string pickSched: ""
  property string pickMode: ""

  function refreshScx() { scxGet.running = true }
  Component.onCompleted: { refreshScx(); scxList.running = true }

  Process {
    id: scxGet
    command: ["scxctl", "get"]
    stdout: StdioCollector {
      onStreamFinished: {
        page.scxStatus = text.trim()
        const m = text.match(/running (\w+)(?: in (\w+) mode)?/i)
        page.scxSched = m ? m[1].toLowerCase() : ""
        page.scxMode = m && m[2] ? m[2] : ""
        if (!page.pickSched) page.pickSched = page.scxSched
        if (!page.pickMode) page.pickMode = page.scxMode
      }
    }
  }
  Process {
    id: scxList
    command: ["scxctl", "list"]
    stdout: StdioCollector { onStreamFinished: { const m = text.match(/\[(.*)\]/); page.schedulers = m ? m[1].split(",").map(s => s.trim().replace(/"/g, "")) : [] } }
  }
  Process {
    id: scxModes
    command: ["scxctl", "modes", "--sched", page.pickSched || "lavd"]
    stdout: StdioCollector { onStreamFinished: { const m = text.match(/\[(.*)\]/); page.modes = m ? m[1].split(",").map(s => s.trim()) : [] } }
  }
  onPickSchedChanged: if (pickSched) scxModes.running = true
  Process {
    id: scxSwitch
    onExited: page.refreshScx()
  }

  SettingsGroup {
    title: "Power mode"
    footer: "Performance also switches the CPU scheduler to its gaming mode."

    Repeater {
      model: [
        { profile: PowerProfile.PowerSaver, icon: "󰌪", tint: "green", label: "Power saver", sub: "Quieter and cooler, lower clocks" },
        { profile: PowerProfile.Balanced, icon: "󰾅", tint: "blue", label: "Balanced", sub: "The everyday default" },
        { profile: PowerProfile.Performance, icon: "󰓅", tint: "red", label: "Performance", sub: "Highest clocks" }
      ]
      SettingsRow {
        required property var modelData
        anchor: "power.profile"
        visible: modelData.profile !== PowerProfile.Performance || PowerProfiles.hasPerformanceProfile
        icon: modelData.icon
        iconTint: Theme[modelData.tint]
        title: modelData.label
        subtitle: modelData.sub
        resettable: false
        clickable: true
        onClicked: PowerProfiles.profile = modelData.profile
        Glyph { text: PowerProfiles.profile === modelData.profile ? "󰄬" : ""; color: Theme.accent; size: Theme.fontLg }
      }
    }
  }

  SettingsGroup {
    title: "Buttons"
    ChoiceRow {
      key: "power.powerButton"
      title: "When the power button is pressed"
      options: [
        { value: "menu", label: "Show the power menu" }, { value: "lock", label: "Lock the screen" },
        { value: "suspend", label: "Sleep" }, { value: "poweroff", label: "Shut down" }, { value: "ignore", label: "Do nothing" }
      ]
    }
    NavRow {
      title: "Sleep when idle"
      value: Settings.get("idle.suspendAfter") ? Math.round(Settings.get("idle.suspendAfter") / 60) + " min" : "Never"
      onClicked: page.nav.open("lock", "idle.suspendAfter")
    }
  }

  SettingsGroup {
    title: "CPU scheduler (sched-ext)"
    footer: "Changing the scheduler asks for your password and lasts until the next restart. The power mode above picks the scheduler's mode automatically."

    InfoRow { anchor: "power.scheduler"; title: "Running"; value: page.scxStatus || "Not running (kernel default: BORE)" }
    SettingsRow {
      title: "Switch to"
      resettable: false
      Dropdown {
        options: page.schedulers.map(s => ({ value: s, label: "scx_" + s }))
        value: page.pickSched
        onActivated: v => { page.pickSched = v; page.pickMode = "" }
      }
      Dropdown {
        visible: page.modes.length > 0
        options: page.modes.map(m => ({ value: m, label: m }))
        value: page.pickMode
        placeholder: "Mode…"
        onActivated: v => page.pickMode = v
      }
      PushButton {
        text: "Switch"
        enabled: page.pickSched !== "" && !scxSwitch.running && (page.pickSched !== page.scxSched || (page.pickMode && page.pickMode !== page.scxMode))
        onClicked: {
          scxSwitch.command = ["scxctl", "switch", "--sched", page.pickSched].concat(page.pickMode ? ["--mode", page.pickMode] : [])
          scxSwitch.running = true
        }
      }
    }
  }
}
