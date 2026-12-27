import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// Every keyboard shortcut: search, rebind (press the new keys), turn off, reset,
// and add your own. Defaults come from default/hypr/bindings (az.def ids);
// changes are stored as overrides in settings.json.
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  property var bindings: []        // keybinds.json (written by Hyprland on every load)
  property var userBinds: []
  property string query: ""
  property string dumpError: ""     // keybinds.json couldn't be read

  readonly property var overrides: Settings.get("keybinds.overrides") || ({})
  readonly property var custom: Settings.get("keybinds.custom") || []
  readonly property var sectionOrder: ["Apps", "Windows", "Workspaces", "Window groups", "Menus & panels", "Notifications",
                                       "Screenshots & recording", "Clipboard", "Media & volume", "System", "Custom"]
  // Shortcuts that would be hard to get back without (ask before turning them off).
  readonly property var essential: ["shell.settings", "shell.launcher", "shell.power", "sys.lock", "shell.cheatsheet"]

  FileView {
    id: dump
    path: Paths.state + "/keybinds.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try {
        const d = JSON.parse(text())
        page.bindings = d.bindings || []
        page.userBinds = d.user || []
        page.dumpError = ""
      } catch (e) {
        console.warn("ShortcutsPage: couldn't read keybinds.json:", e)
        page.dumpError = "Couldn't read the shortcut list (" + Paths.state + "/keybinds.json): " + e
      }
    }
  }
  Connections {
    target: Settings
    function onRevisionChanged() { reloadTimer.restart() }
  }
  Timer { id: reloadTimer; interval: 300; onTriggered: dump.reload() }
  Banner {
    Layout.fillWidth: true
    visible: page.dumpError !== ""
    icon: "󰀦"
    tint: Theme.red
    text: page.dumpError
    onDismissed: page.dumpError = ""
  }

  // ---- model -------------------------------------------------------------------
  // Workspace number rows (ws.goto.1 … ws.goto.10) collapse into one "family" row.
  function family(id) {
    const m = id.match(/^(ws\.[a-z-]+)\.(\d+)$/)
    return m ? m[1] : ""
  }
  function familyMods(keys) {
    return keys.split(/\s*\+\s*/).slice(0, -1).join(" + ")
  }
  readonly property var rows: {
    const out = []
    const seen = {}
    for (const b of bindings) {
      const fam = family(b.id)
      if (fam) {
        if (seen[fam]) continue
        seen[fam] = true
        const members = bindings.filter(x => family(x.id) === fam)
        out.push({
          id: fam, family: true, members: members, section: b.section, source: members.some(m => m.source !== "default") ? "settings" : "default",
          desc: b.desc.replace(/ \d+$/, "") + " 1–10", keys: familyMods(b.keys) + " + 1…0", default_keys: familyMods(b.default_keys) + " + 1…0",
          disabled: members.every(m => m.disabled)
        })
      } else {
        out.push(Object.assign({ family: false }, b))
      }
    }
    return out
  }
  readonly property var filtered: {
    const q = query.trim().toLowerCase()
    return q ? rows.filter(r => (r.desc + " " + r.keys + " " + r.section).toLowerCase().includes(q)) : rows
  }
  readonly property var sections: sectionOrder.filter(s => filtered.some(r => r.section === s))
    .concat([...new Set(filtered.map(r => r.section))].filter(s => sectionOrder.indexOf(s) < 0))

  // ---- conflicts ----------------------------------------------------------------
  function norm(combo) {
    const parts = combo.split(/\s*\+\s*/).filter(k => k)
    const order = ["SUPER", "CTRL", "ALT", "SHIFT"]
    const mods = parts.slice(0, -1).map(m => m.toUpperCase()).sort((a, b) => order.indexOf(a) - order.indexOf(b))
    let key = (parts[parts.length - 1] || "").toLowerCase()
    const digit = key.match(/^[0-9]$/)
    if (digit) key = "code:" + (key === "0" ? 19 : parseInt(key) + 9)
    return mods.concat([key]).join("+")
  }
  // Who else uses this combo? -> { id?, desc, user: bool } or null
  function conflict(combo, exceptIds) {
    const n = norm(combo)
    for (const b of bindings) {
      if (b.disabled || exceptIds.indexOf(b.id) >= 0) continue
      if (norm(b.keys) === n) return { id: b.id, desc: b.desc, user: false }
    }
    for (const u of userBinds) if (norm(u.keys) === n) return { desc: u.desc, user: true }
    return null
  }

  // ---- edits ----------------------------------------------------------------------
  function setOverride(id, value) {
    const next = Object.assign({}, overrides)
    if (value === null) delete next[id]
    else next[id] = value
    return next
  }
  function save(next) {
    Settings.set("keybinds.overrides", Object.keys(next).length ? next : null)
  }
  function entry(id) {
    return bindings.find(b => b.id === id)
  }
  function rebind(row, combo, replaceId) {
    let next = Object.assign({}, overrides)
    if (replaceId) next[replaceId] = { disabled: true }
    const apply = (id, keys) => {
      const e = entry(id)
      if (e && keys === e.default_keys) delete next[id]
      else next[id] = { keys: keys }
    }
    if (row.family) {
      const mods = familyMods(combo)
      for (const m of row.members) apply(m.id, (mods ? mods + " + " : "") + m.default_keys.split(/\s*\+\s*/).pop())
    } else if (row.source === "custom") {
      Settings.set("keybinds.custom", custom.map(c => c.id === row.id ? Object.assign({}, c, { keys: combo }) : c))
      if (replaceId) save(next)
      return
    } else {
      apply(row.id, combo)
    }
    save(next)
  }
  function setDisabled(row, off) {
    let next = Object.assign({}, overrides)
    for (const id of row.family ? row.members.map(m => m.id) : [row.id]) {
      const cur = next[id] || {}
      if (off) next[id] = { disabled: true }
      else if (cur.keys) next[id] = { keys: cur.keys }
      else delete next[id]
    }
    save(next)
  }
  function resetRow(row) {
    let next = Object.assign({}, overrides)
    for (const id of row.family ? row.members.map(m => m.id) : [row.id]) delete next[id]
    save(next)
  }
  function removeCustom(id) {
    const list = custom.filter(c => c.id !== id)
    Settings.set("keybinds.custom", list.length ? list : null)
  }

  // ---- UI ------------------------------------------------------------------------------
  SettingsGroup {
    footer: "Click a shortcut to change it, then press the new keys. Shortcuts from your own ~/.config/hypr/bindings.lua are listed at the end and can only be changed there."
    SettingsRow {
      anchor: "shortcuts.search"
      icon: "󰌌"
      iconTint: Theme.blue
      title: page.rows.length + " shortcuts"
      subtitle: Object.keys(page.overrides).length ? Object.keys(page.overrides).length + " changed" : ""
      resettable: false
      TextField {
        Layout.preferredWidth: 280
        placeholder: "Search shortcuts…"
        onTextChanged: page.query = text
      }
      PushButton {
        visible: Object.keys(page.overrides).length > 0
        text: "Restore defaults"
        onClicked: Settings.set("keybinds.overrides", null)
      }
    }
  }

  Repeater {
    model: page.sections

    SettingsGroup {
      id: sectionGroup
      required property string modelData
      title: modelData

      Repeater {
        model: page.filtered.filter(r => r.section === sectionGroup.modelData)

        SettingsRow {
          id: row
          required property var modelData
          readonly property bool changed: modelData.source === "settings"
          anchor: "shortcut." + modelData.id
          title: modelData.desc
          subtitle: modelData.disabled ? "Turned off" : changed && modelData.default_keys ? "Default: " + modelData.default_keys.replace(/code:1([0-9])/, (m, d) => String((parseInt(d) + 1) % 10)) : ""
          resettable: false
          clickable: true
          onClicked: recorder.start(modelData)

          KeyCombo { combo: row.modelData.keys; dim: row.modelData.disabled }
          StyledSwitch {
            visible: row.modelData.source !== "custom"
            checked: !row.modelData.disabled
            scale: 0.85
            onToggled: on => {
              if (!on && page.essential.indexOf(row.modelData.id) >= 0 && !row.confirmOff) { row.confirmOff = true; return }
              row.confirmOff = false
              page.setDisabled(row.modelData, !on)
            }
          }
          property bool confirmOff: false
          Text {
            visible: row.confirmOff
            text: "Click again to turn off"
            color: Theme.orange
            font.family: Theme.fontFamilyUi
            font.pixelSize: Theme.fontXs + 1
          }
          IconButton {
            visible: row.changed && row.modelData.source !== "custom"
            icon: "󰑓"
            iconSize: Theme.fontMd
            iconColor: Theme.foregroundDim
            implicitWidth: 26
            implicitHeight: 26
            onClicked: page.resetRow(row.modelData)
          }
          IconButton {
            visible: row.modelData.source === "custom"
            icon: "󰍴"
            iconColor: Theme.red
            implicitWidth: 26
            implicitHeight: 26
            onClicked: page.removeCustom(row.modelData.id)
          }
        }
      }
    }
  }

  SettingsGroup {
    title: "Your own shortcuts"
    footer: "Run an app or command, trigger a HyprAzur action, or jump to a workspace."

    ButtonRow {
      anchor: "shortcuts.add"
      icon: "󰐕"
      iconTint: Theme.green
      title: "Add a shortcut"
      buttonText: "Add…"
      onPressed: addSheet.open()
    }
  }

  SettingsGroup {
    visible: page.userBinds.length > 0
    title: "From your bindings.lua"

    Repeater {
      model: page.userBinds
      SettingsRow {
        required property var modelData
        title: modelData.desc || modelData.keys
        subtitle: "~/.config/hypr/bindings.lua"
        resettable: false
        KeyCombo { combo: modelData.keys }
      }
    }
  }

  // ---- add a custom shortcut ----------------------------------------------------------
  C.Popup {
    id: addSheet
    parent: C.Overlay.overlay
    anchors.centerIn: parent
    width: 460
    modal: true
    focus: true
    padding: 20
    closePolicy: C.Popup.CloseOnEscape | C.Popup.CloseOnPressOutside

    property string type: "launch"
    property string value: ""
    property string desc: ""

    onOpened: { type = "launch"; value = ""; desc = "" }
    background: Rectangle { color: Theme.surfaceStrong; radius: Theme.radiusLg; border.width: 1; border.color: Theme.border }
    C.Overlay.modal: Rectangle { color: Theme.alpha(Theme.backgroundDarker, 0.5) }

    contentItem: ColumnLayout {
      spacing: 12

      Text { text: "New shortcut"; color: Theme.foreground; font.family: Theme.fontFamilyUi; font.pixelSize: Theme.fontLg; font.weight: Font.Bold }
      Segmented {
        options: [{ value: "launch", label: "App" }, { value: "exec", label: "Command" }, { value: "shell", label: "HyprAzur" }, { value: "workspace", label: "Workspace" }]
        value: addSheet.type
        onActivated: v => { addSheet.type = v; addSheet.value = "" }
      }
      Dropdown {
        visible: addSheet.type === "launch"
        Layout.fillWidth: true
        searchable: true
        popupWidth: 420
        placeholder: "Choose an app…"
        options: Apps.all.map(a => ({ value: a.id, label: a.name, sublabel: a.genericName || a.comment || "" }))
        value: addSheet.value
        onActivated: v => {
          addSheet.value = v
          const app = Apps.all.find(a => a.id === v)
          if (app && !addSheet.desc) addSheet.desc = app.name
        }
      }
      TextField {
        visible: addSheet.type === "exec"
        Layout.fillWidth: true
        mono: true
        placeholder: "e.g. playerctl play-pause"
        text: addSheet.type === "exec" ? addSheet.value : ""
        onTextChanged: if (addSheet.type === "exec") addSheet.value = text
      }
      Dropdown {
        visible: addSheet.type === "shell"
        Layout.fillWidth: true
        popupWidth: 420
        placeholder: "Choose an action…"
        options: ShellState.shortcuts.map(s => ({ value: s.name, label: s.description }))
        value: addSheet.value
        onActivated: v => {
          addSheet.value = v
          const s = ShellState.shortcuts.find(x => x.name === v)
          if (s && !addSheet.desc) addSheet.desc = s.description
        }
      }
      Dropdown {
        visible: addSheet.type === "workspace"
        Layout.fillWidth: true
        placeholder: "Workspace…"
        options: Array.from({ length: 10 }, (_, i) => ({ value: String(i + 1), label: "Workspace " + (i + 1) }))
        value: addSheet.value
        onActivated: v => { addSheet.value = v; if (!addSheet.desc) addSheet.desc = "Go to workspace " + v }
      }
      TextField {
        Layout.fillWidth: true
        placeholder: "Name (shown in the cheatsheet)"
        text: addSheet.desc
        onTextChanged: addSheet.desc = text
      }
      RowLayout {
        Layout.fillWidth: true
        Item { Layout.fillWidth: true }
        PushButton { text: "Cancel"; onClicked: addSheet.close() }
        PushButton {
          text: "Choose keys…"
          primary: true
          enabled: addSheet.value !== ""
          onClicked: {
            // launch: the app's desktop entry (app2unit starts it); the rest keep their value.
            let value = addSheet.value
            if (addSheet.type === "launch" && !value.endsWith(".desktop")) value += ".desktop"
            const item = { id: "custom." + Date.now().toString(36), keys: "", desc: addSheet.desc || value,
                           action: { type: addSheet.type, value: value }, source: "custom", family: false }
            addSheet.close()
            recorder.start(item)
          }
        }
      }
    }
  }

  // ---- the recorder ---------------------------------------------------------------------
  C.Popup {
    id: recorder
    parent: C.Overlay.overlay
    anchors.centerIn: parent
    width: 460
    modal: true
    focus: true
    padding: 22
    closePolicy: C.Popup.NoAutoClose

    property var row: null
    property string mods: ""
    property string combo: ""
    readonly property bool isNew: row !== null && row.source === "custom" && !page.custom.some(c => c.id === row.id)
    readonly property var clash: combo ? page.conflict(combo, row ? (row.family ? row.members.map(m => m.id) : [row.id]) : []) : null

    function start(r) {
      row = r
      mods = ""
      combo = ""
      open()
    }
    function finish(save, replace) {
      if (save && combo) {
        if (isNew) {
          const item = { id: row.id, keys: combo, desc: row.desc, action: row.action }
          if (replace && clash && clash.id) {
            const next = page.setOverride(clash.id, { disabled: true })
            page.save(next)
          }
          Settings.set("keybinds.custom", page.custom.concat([item]))
        } else {
          page.rebind(row, combo, replace && clash && clash.id ? clash.id : "")
        }
      }
      close()
    }

    onOpened: { Quickshell.execDetached(["hyprctl", "eval", "az.keyrecord_start()"]); catcher.forceActiveFocus(); safety.restart() }
    onClosed: { safety.stop(); Quickshell.execDetached(["hyprctl", "eval", "az.keyrecord_stop()"]) }
    // Hyprland gives up after 15 s anyway; close the dialog with it.
    Timer { id: safety; interval: 14500; onTriggered: if (!recorder.combo) recorder.close() }

    background: Rectangle { color: Theme.surfaceStrong; radius: Theme.radiusLg; border.width: 1; border.color: Theme.border }
    C.Overlay.modal: Rectangle { color: Theme.alpha(Theme.backgroundDarker, 0.5) }

    contentItem: ColumnLayout {
      spacing: 14

      Item {
        id: catcher
        Layout.preferredWidth: 1
        Layout.preferredHeight: 1
        focus: true

        readonly property var named: ({
          [Qt.Key_Return]: "RETURN", [Qt.Key_Enter]: "KP_Enter", [Qt.Key_Space]: "SPACE", [Qt.Key_Tab]: "TAB",
          [Qt.Key_Backtab]: "TAB", [Qt.Key_Backspace]: "BACKSPACE", [Qt.Key_Delete]: "DELETE",
          [Qt.Key_Insert]: "INSERT", [Qt.Key_Home]: "HOME", [Qt.Key_End]: "END", [Qt.Key_PageUp]: "PRIOR",
          [Qt.Key_PageDown]: "NEXT", [Qt.Key_Left]: "LEFT", [Qt.Key_Right]: "RIGHT", [Qt.Key_Up]: "UP",
          [Qt.Key_Down]: "DOWN", [Qt.Key_Print]: "PRINT", [Qt.Key_Comma]: "comma", [Qt.Key_Period]: "period",
          [Qt.Key_Slash]: "slash", [Qt.Key_Semicolon]: "semicolon", [Qt.Key_Apostrophe]: "apostrophe",
          [Qt.Key_BracketLeft]: "bracketleft", [Qt.Key_BracketRight]: "bracketright", [Qt.Key_Backslash]: "backslash",
          [Qt.Key_QuoteLeft]: "grave", [Qt.Key_VolumeUp]: "XF86AudioRaiseVolume", [Qt.Key_VolumeDown]: "XF86AudioLowerVolume",
          [Qt.Key_VolumeMute]: "XF86AudioMute", [Qt.Key_MicMute]: "XF86AudioMicMute", [Qt.Key_MediaPlay]: "XF86AudioPlay",
          [Qt.Key_MediaTogglePlayPause]: "XF86AudioPlay", [Qt.Key_MediaPause]: "XF86AudioPause",
          [Qt.Key_MediaNext]: "XF86AudioNext", [Qt.Key_MediaPrevious]: "XF86AudioPrev",
          [Qt.Key_MonBrightnessUp]: "XF86MonBrightnessUp", [Qt.Key_MonBrightnessDown]: "XF86MonBrightnessDown"
        })
        readonly property var modifierKeys: [Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_Meta, Qt.Key_Super_L, Qt.Key_Super_R, Qt.Key_AltGr, Qt.Key_Hyper_L, Qt.Key_Hyper_R]

        function modsOf(e) {
          const m = []
          if (e.modifiers & Qt.MetaModifier) m.push("SUPER")
          if (e.modifiers & Qt.ControlModifier) m.push("CTRL")
          if (e.modifiers & Qt.AltModifier) m.push("ALT")
          if (e.modifiers & Qt.ShiftModifier) m.push("SHIFT")
          return m
        }
        function keyName(e) {
          if (named[e.key] !== undefined) return named[e.key]
          if (e.key >= Qt.Key_A && e.key <= Qt.Key_Z) return String.fromCharCode(e.key)
          if (e.key >= Qt.Key_F1 && e.key <= Qt.Key_F35) return "F" + (e.key - Qt.Key_F1 + 1)
          // Digits, - and = and anything layout-dependent: the keycode, like the defaults use.
          return e.nativeScanCode ? "code:" + e.nativeScanCode : ""
        }

        Keys.onPressed: e => {
          e.accepted = true
          if (e.key === Qt.Key_Escape && !e.modifiers) { recorder.finish(false); return }
          const mods = modsOf(e)
          if (modifierKeys.indexOf(e.key) >= 0) {
            // Super pressed alone reports itself as a modifier key too.
            const self = e.key === Qt.Key_Meta || e.key === Qt.Key_Super_L || e.key === Qt.Key_Super_R ? "SUPER" : ""
            recorder.mods = mods.concat(self && mods.indexOf(self) < 0 ? [self] : []).join(" + ")
            return
          }
          const key = keyName(e)
          if (!key) return
          recorder.combo = mods.concat([key]).join(" + ")
          recorder.mods = mods.join(" + ")
        }
        Keys.onReleased: e => {
          e.accepted = true
          if (!recorder.combo) recorder.mods = modsOf(e).join(" + ")
        }
      }

      Text {
        textFormat: Text.PlainText
        Layout.fillWidth: true
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        text: recorder.row ? "New shortcut for “" + recorder.row.desc + "”" : ""
        color: Theme.foreground
        font.family: Theme.fontFamilyUi
        font.pixelSize: Theme.fontLg
        font.weight: Font.Bold
      }
      Text {
        textFormat: Text.PlainText
        Layout.fillWidth: true
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        text: recorder.row && recorder.row.family ? "Press the modifier keys with any number key, e.g. Super + Shift + 1."
              : "Press the keys together. Esc cancels."
        color: Theme.foregroundDim
        font.family: Theme.fontFamilyUi
        font.pixelSize: Theme.fontSm + 1
      }

      Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 64
        radius: Theme.radius
        color: Theme.alpha(Theme.foreground, 0.05)
        border.width: 1
        border.color: recorder.combo ? Theme.borderStrong : Theme.border

        KeyCombo {
          anchors.centerIn: parent
          visible: recorder.combo !== "" || recorder.mods !== ""
          combo: recorder.combo || recorder.mods
          scale: 1.25
        }
        Text {
          anchors.centerIn: parent
          visible: !recorder.combo && !recorder.mods
          text: "Waiting for keys…"
          color: Theme.textMuted
          font.family: Theme.fontFamilyUi
          font.pixelSize: Theme.fontMd
        }
      }

      Text {
        textFormat: Text.PlainText
        Layout.fillWidth: true
        visible: recorder.clash !== null
        wrapMode: Text.Wrap
        horizontalAlignment: Text.AlignHCenter
        text: recorder.clash ? (recorder.clash.user
          ? "Already used by “" + recorder.clash.desc + "” in your bindings.lua. Both would run."
          : "Already used by “" + recorder.clash.desc + "”.") : ""
        color: Theme.orange
        font.family: Theme.fontFamilyUi
        font.pixelSize: Theme.fontSm + 1
      }

      RowLayout {
        Layout.fillWidth: true
        spacing: 8
        PushButton { text: "Try again"; visible: recorder.combo !== ""; onClicked: { recorder.combo = ""; recorder.mods = ""; catcher.forceActiveFocus() } }
        Item { Layout.fillWidth: true }
        PushButton { text: "Cancel"; onClicked: recorder.finish(false) }
        PushButton {
          visible: recorder.clash !== null && !recorder.clash.user
          text: "Replace"
          primary: true
          onClicked: recorder.finish(true, true)
        }
        PushButton {
          visible: recorder.clash === null || recorder.clash.user
          text: "Save"
          primary: true
          enabled: recorder.combo !== ""
          onClicked: recorder.finish(true, false)
        }
      }
    }
  }
}
