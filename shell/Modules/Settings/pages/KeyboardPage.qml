import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// Layouts (input sources), Caps Lock behavior and key repeat.
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  property var xkb: ({ layouts: [], options: [] })
  readonly property var layouts: Settings.get("keyboard.layouts") || []
  property string addLayout: ""
  property string addVariant: ""

  Process {
    running: true
    command: [Paths.cli, "settings", "xkb"]
    stdout: StdioCollector { onStreamFinished: { try { page.xkb = JSON.parse(text) } catch (e) {} } }
  }

  function layoutInfo(name) {
    return xkb.layouts.find(l => l.name === name) || { name: name, desc: name.toUpperCase(), variants: [] }
  }
  function label(entry) {
    const info = layoutInfo(entry.layout)
    if (!entry.variant) return info.desc
    const v = info.variants.find(x => x.name === entry.variant)
    return v ? v.desc : `${info.desc} (${entry.variant})`
  }
  function move(i, dir) {
    const list = layouts.slice()
    const j = i + dir
    if (j < 0 || j >= list.length) return
    const tmp = list[i]; list[i] = list[j]; list[j] = tmp
    Settings.set("keyboard.layouts", list)
  }
  function remove(i) {
    if (layouts.length <= 1) return
    Settings.set("keyboard.layouts", layouts.filter((_, k) => k !== i))
  }
  function add() {
    if (!addLayout) return
    Settings.set("keyboard.layouts", layouts.concat([{ layout: addLayout, variant: addVariant }]))
    addLayout = ""
    addVariant = ""
  }

  SettingsGroup {
    title: "Input sources"
    footer: layouts.length > 1
      ? "The first layout is the default — and the one the lock screen uses for your password. Switch layouts with the shortcut below."
      : "Add a second layout to switch between them."

    Repeater {
      model: page.layouts
      SettingsRow {
        required property var modelData
        required property int index
        anchor: "keyboard.layouts"
        icon: "󰌌"
        iconTint: Theme.blue
        title: page.label(modelData)
        subtitle: index === 0 ? "Default" : ""
        resettable: false

        IconButton { icon: "󰁝"; implicitWidth: 28; implicitHeight: 28; visible: index > 0; onClicked: page.move(index, -1) }
        IconButton { icon: "󰁅"; implicitWidth: 28; implicitHeight: 28; visible: index < page.layouts.length - 1; onClicked: page.move(index, 1) }
        IconButton { icon: "󰍴"; iconColor: Theme.red; implicitWidth: 28; implicitHeight: 28; visible: page.layouts.length > 1; onClicked: page.remove(index) }
      }
    }

    SettingsRow {
      anchor: "keyboard.add"
      title: "Add a layout"
      resettable: false
      Dropdown {
        options: page.xkb.layouts.map(l => ({ value: l.name, label: l.desc, sublabel: l.name }))
        value: page.addLayout
        placeholder: "Layout…"
        searchable: true
        popupWidth: 300
        onActivated: v => { page.addLayout = v; page.addVariant = "" }
      }
      Dropdown {
        visible: page.addLayout !== "" && page.layoutInfo(page.addLayout).variants.length > 0
        options: [{ value: "", label: "Standard" }].concat(page.layoutInfo(page.addLayout).variants.map(v => ({ value: v.name, label: v.desc })))
        value: page.addVariant
        searchable: true
        popupWidth: 320
        onActivated: v => page.addVariant = v
      }
      PushButton { text: "Add"; primary: true; enabled: page.addLayout !== ""; onClicked: page.add() }
    }
  }

  SettingsGroup {
    title: "Keys"

    ChoiceRow {
      key: "keyboard.switchCombo"
      title: "Switch layouts with"
      options: [
        { value: "", label: "No shortcut" },
        { value: "grp:win_space_toggle", label: "Super + Space" },
        { value: "grp:alt_shift_toggle", label: "Alt + Shift" },
        { value: "grp:ctrl_shift_toggle", label: "Ctrl + Shift" },
        { value: "grp:alts_toggle", label: "Both Alt keys" },
        { value: "grp:ctrl_space_toggle", label: "Ctrl + Space" },
        { value: "grp:caps_toggle", label: "Caps Lock" }
      ]
      subtitle: Settings.get("keyboard.switchCombo") === "grp:win_space_toggle" ? "Super + Space also opens the launcher; pick another combination." : ""
    }
    ChoiceRow {
      key: "keyboard.capsLock"
      title: "Caps Lock key"
      options: [
        { value: "", label: "Caps Lock" },
        { value: "compose:caps", label: "Compose (é, ñ, ©…)" },
        { value: "ctrl:nocaps", label: "Control" },
        { value: "caps:escape", label: "Escape" },
        { value: "caps:swapescape", label: "Swap with Escape" },
        { value: "caps:backspace", label: "Backspace" },
        { value: "caps:none", label: "Nothing" }
      ]
    }
    TextRow {
      key: "keyboard.extraOptions"
      title: "Other XKB options"
      help: "XKB is the system that turns key presses into characters. Its options remap keys, e.g. <i>altwin:swap_lalt_lwin</i> swaps Alt and the Super key. Full list: <i>man xkeyboard-config</i>."
      subtitle: "Comma-separated, e.g. altwin:swap_lalt_lwin"
      placeholder: "none"
      mono: true
    }
    SwitchRow { key: "keyboard.numlock"; title: "Num Lock on at startup" }
  }

  SettingsGroup {
    NavRow {
      icon: "󰌌"
      iconTint: Theme.magenta
      title: "Keyboard shortcuts"
      subtitle: "Change, turn off or add shortcuts"
      onClicked: page.nav.open("shortcuts", "")
    }
  }

  SettingsGroup {
    title: "Key repeat"

    SliderRow { key: "keyboard.repeatDelay"; title: "Delay until repeat"; format: v => v + " ms" }
    SliderRow { key: "keyboard.repeatRate"; title: "Repeat rate"; format: v => v + " / s" }
    SettingsRow {
      title: "Try it here"
      resettable: false
      TextField { Layout.preferredWidth: 240; placeholder: "Hold a key…" }
    }
  }
}
