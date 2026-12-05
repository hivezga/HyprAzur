import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// Every Hyprland option, environment variables, and housekeeping.
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  readonly property var options: optCli.data || []
  property string query: ""
  readonly property var changed: Settings.get("advanced.hyprland") || ({})
  readonly property var env: Settings.get("env.extra") || ({})
  readonly property var shown: {
    const q = query.trim().toLowerCase()
    if (!q) return options.filter(o => o.name in changed)
    return options.filter(o => (o.name + " " + o.description).toLowerCase().includes(q)).slice(0, 60)
  }
  property string newEnvName: ""
  property string newEnvValue: ""
  readonly property bool confirmReset: resetArm.armed === "reset"
  ArmedConfirm { id: resetArm }

  CliJson { id: optCli; command: [Paths.cli, "settings", "hypr-options"]; Component.onCompleted: run() }
  // Settings re-read once the reset has rewritten settings.json (a backup is kept).
  CliJson {
    id: resetCli
    command: [Paths.cli, "settings", "reset", "--all"]
    expectJson: false
    onLoaded: { Config.reloadUser(); Settings.refresh() }
    onFailed: { Config.reloadUser(); Settings.refresh() }
  }
  CliErrorBanner { sources: [optCli, resetCli] }

  function setOption(name, value) {
    const next = Object.assign({}, changed)
    if (value === null) delete next[name]
    else next[name] = value
    Settings.set("advanced.hyprland", Object.keys(next).length ? next : null)
  }
  function valueOf(o) {
    return o.name in changed ? changed[o.name] : o.value
  }

  SettingsGroup {
    title: "Hyprland options"
    footer: "Search any of Hyprland's " + page.options.length + " options. Changes apply right away and are saved with your settings; " +
            "your own ~/.config/hypr files still win. <a href=\"https://wiki.hypr.land/Configuring/Basics/Variables/\">Reference</a>"

    SettingsRow {
      anchor: "advanced.search"
      title: page.query ? page.shown.length + " matching" : Object.keys(page.changed).length + " changed"
      resettable: false
      TextField {
        Layout.preferredWidth: 320
        placeholder: "Search options (e.g. vrr, blur, cursor)…"
        onTextChanged: page.query = text
      }
    }

    Repeater {
      model: page.shown

      SettingsRow {
        id: optRow
        required property var modelData
        readonly property var value: page.valueOf(modelData)
        readonly property bool mine: modelData.name in page.changed
        title: modelData.name
        subtitle: modelData.description
        resettable: false

        Glyph {
          visible: optRow.mine
          text: "󰑓"
          size: Theme.fontMd
          color: Theme.textMuted
          MouseArea { anchors.fill: parent; anchors.margins: -5; cursorShape: Qt.PointingHandCursor; onClicked: page.setOption(optRow.modelData.name, null) }
        }
        StyledSwitch {
          visible: optRow.modelData.type === "bool"
          checked: !!optRow.value
          onToggled: c => page.setOption(optRow.modelData.name, c)
        }
        Dropdown {
          visible: optRow.modelData.map.length > 0
          options: optRow.modelData.map.map(m => ({ value: m.value, label: m.label + " (" + m.value + ")" }))
          value: optRow.value
          onActivated: v => page.setOption(optRow.modelData.name, v)
        }
        TextField {
          visible: optRow.modelData.type !== "bool" && optRow.modelData.map.length === 0
          Layout.preferredWidth: optRow.modelData.type === "string" ? 220 : 110
          mono: true
          text: optRow.value === undefined || optRow.value === null ? "" : String(optRow.value)
          onCommitted: t => {
            const type = optRow.modelData.type
            if (t === String(optRow.value)) return
            if (type === "string") return page.setOption(optRow.modelData.name, t)
            const n = type === "int" ? parseInt(t) : parseFloat(t)
            const lo = optRow.modelData.min, hi = optRow.modelData.max
            if (isNaN(n) || (lo !== null && lo !== undefined && n < lo) || (hi !== null && hi !== undefined && n > hi)) {
              Settings.error = `${optRow.modelData.name}: enter a number` + (lo !== null && lo !== undefined ? ` from ${lo} to ${hi}` : "")
              text = String(optRow.value)
              return
            }
            page.setOption(optRow.modelData.name, n)
          }
        }
      }
    }
  }

  SettingsGroup {
    title: "Environment variables"
    help: "Named values every app can read at start, e.g. <i>MOZ_ENABLE_WAYLAND=1</i>. Used to turn on app features or work around bugs. They apply at the next login."
    footer: "Exported for the whole session (added to ~/.config/uwsm/env through Settings). Takes effect at the next login."

    Repeater {
      model: Object.keys(page.env)
      SettingsRow {
        required property string modelData
        anchor: "env.extra"
        title: modelData
        subtitle: page.env[modelData]
        resettable: false
        IconButton {
          icon: "󰍴"
          iconColor: Theme.red
          implicitWidth: 28
          implicitHeight: 28
          onClicked: {
            const next = Object.assign({}, page.env)
            delete next[modelData]
            Settings.set("env.extra", Object.keys(next).length ? next : null)
          }
        }
      }
    }
    SettingsRow {
      anchor: "env.add"
      title: "Add a variable"
      resettable: false
      TextField { Layout.preferredWidth: 160; mono: true; placeholder: "NAME"; text: page.newEnvName; onTextChanged: page.newEnvName = text }
      TextField { Layout.preferredWidth: 180; mono: true; placeholder: "value"; text: page.newEnvValue; onTextChanged: page.newEnvValue = text }
      PushButton {
        text: "Add"
        enabled: /^[A-Za-z_][A-Za-z0-9_]*$/.test(page.newEnvName)
        onClicked: {
          const next = Object.assign({}, page.env)
          next[page.newEnvName] = page.newEnvValue
          Settings.set("env.extra", next)
          page.newEnvName = ""
          page.newEnvValue = ""
        }
      }
    }
  }

  SettingsGroup {
    title: "Your files"

    ButtonRow {
      title: "Hyprland config"
      subtitle: "~/.config/hypr — your own files load after Settings and win"
      buttonText: "Open folder"
      onPressed: Quickshell.execDetached(["xdg-open", Paths.home + "/.config/hypr"])
    }
    ButtonRow {
      title: "Settings file"
      subtitle: "~/.config/hyprazur/settings.json — only what you changed"
      buttonText: "Show"
      onPressed: Quickshell.execDetached(["xdg-open", Paths.config])
    }
    ButtonRow {
      anchor: "advanced.reset"
      title: "Reset all settings"
      subtitle: page.confirmReset ? "Click again to reset everything to the HyprAzur defaults" : "A backup of the current file is kept in ~/.local/state/hyprazur/settings/backups"
      buttonText: page.confirmReset ? "Reset everything" : "Reset…"
      destructive: true
      onPressed: if (resetArm.confirm("reset")) resetCli.run()
    }
  }
}
