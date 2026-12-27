import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// App rules: where an app's windows open (workspace, display) and how
// (floating at a size, maximized, fullscreen, opacity, hidden from screen sharing).
// Stored in apps.rules; the backend (core/src/generate.rs) turns them into hl.window_rule calls.
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  readonly property var rules: Settings.get("apps.rules") || []
  property string editing: ""
  property var openWindows: []          // [{ class, title }]
  property var monitors: []

  Component.onCompleted: { clientsCli.run(); monCli.run() }

  CliJson {
    id: clientsCli
    command: ["hyprctl", "clients", "-j"]
    onLoaded: data => {
      const seen = {}
      page.openWindows = data.filter(c => c.class && c.class !== "org.quickshell" && !seen[c.class] && (seen[c.class] = true))
        .map(c => ({ cls: c.class, title: c.title })).sort((a, b) => a.cls.localeCompare(b.cls))
    }
  }
  CliJson { id: monCli; command: ["hyprctl", "monitors", "-j"]; onLoaded: data => page.monitors = data.map(m => m.name) }
  CliErrorBanner { sources: [clientsCli, monCli]; prefix: "Couldn't ask Hyprland about windows and screens: " }

  function esc(c) { return c.replace(/[.*+?^${}()|[\]\\]/g, "\\$&") }
  function entryFor(rule) {
    const cls = String(rule.match || "").replace(/^\^\(|\)\$$/g, "").replace(/\\/g, "")
    return DesktopEntries.heuristicLookup(cls)
  }
  function add(cls, name) {
    const id = "rule-" + Date.now().toString(36)
    Settings.set("apps.rules", rules.concat([{ id: id, name: name || cls, match: "^(" + esc(cls) + ")$", workspace: "", silent: false }]))
    editing = id
  }
  function update(id, changes) {
    Settings.set("apps.rules", rules.map(r => r.id === id ? Object.assign({}, r, changes) : r))
  }
  function remove(id) {
    Settings.set("apps.rules", rules.filter(r => r.id !== id))
    if (editing === id) editing = ""
  }
  function summary(r) {
    const parts = []
    if (r.workspace) parts.push("Workspace " + r.workspace.replace(/^special:?/, "scratchpad ") + (r.silent ? " (in the background)" : ""))
    if (r.monitor) parts.push("on " + r.monitor)
    if (r.float) parts.push("floating" + (r.size ? " " + r.size.replace("x", "×") : "") + (r.center ? ", centered" : "") + (r.pin ? ", on every workspace" : ""))
    if (r.state === "maximize") parts.push("maximized")
    if (r.state === "fullscreen") parts.push("fullscreen")
    if (r.opacity !== undefined && r.opacity < 1) parts.push(Math.round(r.opacity * 100) + "% opacity")
    if (r.noScreenShare) parts.push("hidden from screen sharing")
    return parts.length ? parts.join(" · ") : "No changes yet — click to set them"
  }

  SettingsGroup {
    title: "Rules"
    help: "Each rule matches an app by its <b>window class</b> (the name Hyprland knows it by) and applies when its windows open. Already-open windows aren't moved.<br>Games have their own workspace option under Gaming."
    InfoRow { visible: page.rules.length === 0; title: "No rules yet"; value: "" }

    Repeater {
      // By place, not by content: a change (dragging the opacity) must not rebuild the row.
      model: page.rules.length
      ColumnLayout {
        id: block
        required property int index
        readonly property var modelData: page.rules[index] || ({})
        readonly property bool isRow: true
        readonly property bool open: page.editing === modelData.id
        readonly property var entry: page.entryFor(modelData)
        Layout.fillWidth: true
        spacing: 0

        SettingsRow {
          anchor: "apps.rules"
          separator: block.index > 0
          title: block.modelData.name || block.modelData.match || ""
          subtitle: page.summary(block.modelData)
          resettable: false
          clickable: true
          onClicked: page.editing = block.open ? "" : block.modelData.id
          IconImage {
            Layout.preferredWidth: 22
            Layout.preferredHeight: 22
            implicitSize: 22
            source: block.entry ? Quickshell.iconPath(block.entry.icon, true) : ""
            visible: source != ""
          }
          IconButton { icon: "󰆴"; iconColor: Theme.red; iconSize: Theme.fontMd; implicitWidth: 28; implicitHeight: 28; onClicked: page.remove(block.modelData.id) }
          Glyph { text: block.open ? "󰅃" : "󰅀"; size: Theme.fontMd; color: Theme.foregroundDim }
        }

        // ---- editor ----
        ColumnLayout {
          visible: block.open
          Layout.fillWidth: true
          spacing: 0

          ChoiceRow {
            separator: true
            title: "Open on workspace"
            help: "Every new window of this app opens on that workspace."
            value: block.modelData.workspace || ""
            options: [{ value: "", label: "Wherever I am" }].concat([1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map(n => ({ value: String(n), label: "Workspace " + n })),
                     [{ value: "special:scratch", label: "Scratchpad (SUPER + S)" }])
            onChosen: v => page.update(block.modelData.id, { workspace: v })
          }
          SwitchRow {
            separator: true
            visible: !!block.modelData.workspace
            title: "Open in the background"
            help: "The window goes to its workspace without taking you there (Hyprland's <i>silent</i>)."
            checked: !!block.modelData.silent
            onToggled: c => page.update(block.modelData.id, { silent: c })
          }
          ChoiceRow {
            separator: true
            title: "Open on display"
            value: block.modelData.monitor || ""
            options: [{ value: "", label: "Any display" }].concat(page.monitors.map(m => ({ value: m, label: m })))
            onChosen: v => page.update(block.modelData.id, { monitor: v })
          }
          SegmentedRow {
            separator: true
            title: "Window"
            value: block.modelData.float ? "float" : block.modelData.state || "tile"
            options: [{ value: "tile", label: "Tiled" }, { value: "float", label: "Floating" }, { value: "maximize", label: "Maximized" }, { value: "fullscreen", label: "Fullscreen" }]
            onChosen: v => page.update(block.modelData.id, { float: v === "float", state: v === "maximize" || v === "fullscreen" ? v : "" })
          }
          TextRow {
            separator: true
            visible: !!block.modelData.float
            title: "Size"
            subtitle: "Width × height in pixels, e.g. 1200x800 (empty = the app's own size)"
            value: block.modelData.size || ""
            fieldWidth: 120
            mono: true
            onCommitted: t => page.update(block.modelData.id, { size: t.replace(/\s|×/g, "x").replace(/x+/g, "x") })
          }
          SwitchRow { separator: true; visible: !!block.modelData.float; title: "Center on the screen"; checked: !!block.modelData.center; onToggled: c => page.update(block.modelData.id, { center: c }) }
          SwitchRow {
            separator: true
            visible: !!block.modelData.float
            title: "Show on every workspace"
            help: "Pins the window so it follows you to every workspace — handy for a music player or video call."
            checked: !!block.modelData.pin
            onToggled: c => page.update(block.modelData.id, { pin: c })
          }
          SettingsRow {
            separator: true
            title: "Opacity"
            resettable: false
            StyledSlider {
              Layout.preferredWidth: 200
              value: ((block.modelData.opacity === undefined ? 1 : block.modelData.opacity) - 0.3) / 0.7
              onMoved: t => page.update(block.modelData.id, { opacity: Math.round((0.3 + t * 0.7) * 100) / 100 })
            }
            Text {
              textFormat: Text.PlainText
              text: Math.round((block.modelData.opacity === undefined ? 1 : block.modelData.opacity) * 100) + "%"
              color: Theme.foregroundDim
              font.family: Theme.fontFamilyUi
              font.pixelSize: Theme.fontSm + 1
              Layout.preferredWidth: 44
              horizontalAlignment: Text.AlignRight
            }
          }
          SwitchRow {
            separator: true
            title: "Hide from screen sharing"
            help: "When you share your screen, this app's windows show up as black boxes — e.g. for a password manager or chat."
            checked: !!block.modelData.noScreenShare
            onToggled: c => page.update(block.modelData.id, { noScreenShare: c })
          }
          TextRow {
            separator: true
            title: "Window class"
            help: "A regular expression for the app's window class. ^(firefox)$ matches exactly “firefox”."
            value: block.modelData.match || ""
            mono: true
            fieldWidth: 260
            onCommitted: t => { if (t.trim()) page.update(block.modelData.id, { match: t.trim() }) }
          }
        }
      }
    }
  }

  SettingsGroup {
    title: "Add a rule"
    footer: "Pick an app that's open right now (most reliable), or any installed app."
    SettingsRow {
      anchor: "apps.rules.add"
      title: "Open window"
      resettable: false
      Dropdown {
        popupWidth: 340
        placeholder: page.openWindows.length ? "Choose…" : "No windows open"
        options: page.openWindows.map(w => ({ value: w.cls, label: w.cls, sublabel: w.title }))
        onActivated: v => { const w = page.openWindows.find(x => x.cls === v); const e = DesktopEntries.heuristicLookup(v); page.add(v, e ? e.name : v) }
      }
    }
    SettingsRow {
      title: "Installed app"
      resettable: false
      Dropdown {
        popupWidth: 340
        searchable: true
        placeholder: "Choose…"
        options: Apps.all.map(e => ({ value: e.id, label: e.name, sublabel: e.startupClass || e.id }))
        onActivated: v => { const e = Apps.all.find(x => x.id === v); if (e) page.add(e.startupClass || e.id.replace(/\.desktop$/, ""), e.name) }
      }
    }
  }
}
