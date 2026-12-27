import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// Arrangement, resolution, refresh rate, scale and rotation per display, workspaces,
// VRR, brightness and Night Light. Layout changes ask for confirmation and revert
// on their own after 20 s (a timer the backend sets), in case a mode leaves a screen black.
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  readonly property bool managed: !!Settings.get("displays.managed")
  property var live: []           // hyprctl monitors all -j
  property var draft: []          // edited copy of displays.monitors
  property string selected: ""
  // Brightness.level, or where the slider is while a drag waits to be sent.
  property int brightDrag: -1
  readonly property int brightness: brightDrag >= 0 ? brightDrag : Brightness.level

  readonly property var saved: Settings.get("displays.monitors") || []
  readonly property bool dirty: JSON.stringify(draft) !== JSON.stringify(saved)
  readonly property var current: draft.find(m => m.name === selected) || null
  readonly property var currentLive: live.find(m => m.name === selected) || null

  function refresh() { monProc.running = true }
  Component.onCompleted: { refresh(); Brightness.refresh(true) }
  // Only when it really is another layout: saving any other setting reads all of them again,
  // and changes not applied yet would be lost.
  property string _savedText: ""
  onSavedChanged: {
    const text = JSON.stringify(saved)
    if (text === _savedText) return
    _savedText = text
    Qt.callLater(resetDraft)
  }

  function resetDraft() {
    draft = JSON.parse(JSON.stringify(saved))
    if (!draft.find(m => m.name === selected)) selected = draft.length ? draft[0].name : (live.length ? live[0].name : "")
  }

  function update(name, changes) {
    draft = draft.map(m => m.name === name ? Object.assign({}, m, changes) : m)
  }

  function apply() {
    Settings.set("displays.monitors", draft)
    Settings.flushNow()
  }

  // ---- data -----------------------------------------------------------------
  Process {
    id: monProc
    command: ["hyprctl", "monitors", "all", "-j"]
    stdout: StdioCollector {
      onStreamFinished: {
        try { page.live = JSON.parse(text) } catch (e) { console.warn("DisplaysPage: hyprctl monitors:", e); page.live = [] }
        if (!page.selected && page.live.length) page.selected = page.live[0].name
        page.resetDraft()
      }
    }
  }
  Process {
    id: importProc
    command: [Paths.cli, "settings", "displays-import"]
    onExited: { Config.reloadUser(); page.refresh() }
  }
  Timer { id: refreshLater; interval: 1500; onTriggered: page.refresh() }
  Connections {
    target: Settings
    function onConfirmUntilChanged() { refreshLater.restart() }
  }

  // Modes: "3440x1440@180.00Hz" -> { "3440x1440": [180, 144, ...] }
  function modes(mon) {
    const out = {}
    for (const m of (mon && mon.availableModes) || []) {
      const match = m.match(/^(\d+x\d+)@([\d.]+)Hz$/)
      if (!match) continue
      const rate = Math.round(parseFloat(match[2]) * 100) / 100
      out[match[1]] = (out[match[1]] || []).concat([rate])
    }
    return out
  }
  function splitMode(mode) {
    const match = String(mode || "").match(/^(\d+x\d+)@([\d.]+)/)
    return match ? { res: match[1], rate: parseFloat(match[2]) } : { res: "", rate: 0 }
  }
  // Logical size on the layout (scaled, rotated).
  function logical(m) {
    const live = page.live.find(l => l.name === m.name)
    const sm = splitMode(m.mode)
    const parts = (sm.res || (live ? live.width + "x" + live.height : "1920x1080")).split("x").map(Number)
    let w = parts[0] / (m.scale || 1), h = parts[1] / (m.scale || 1)
    if ((m.transform || 0) % 2 === 1) { const t = w; w = h; h = t }
    return { w: w, h: h }
  }
  function pos(m) {
    const p = String(m.position || "0x0").split("x").map(Number)
    return { x: p[0] || 0, y: p[1] || 0 }
  }

  // ---- not managed yet ---------------------------------------------------------
  SettingsGroup {
    visible: !page.managed
    footer: "Right now your displays are set up in ~/.config/hypr/monitors.lua. Settings can take over: your current layout is copied exactly, and that file's monitor lines stop applying."

    SettingsRow {
      icon: "󰍹"
      iconTint: Theme.green
      title: "Manage displays here"
      help: "Lets Settings own your monitor layout (resolution, position, scale). Off: HyprAzur uses ~/.config/hypr/monitors.lua, which you edit by hand."
      subtitle: page.live.map(m => `${m.name} ${m.width}×${m.height} @ ${Math.round(m.refreshRate)} Hz`).join("   ·   ")
      resettable: false
      PushButton { text: "Manage displays"; primary: true; onClicked: importProc.running = true }
    }
  }

  // ---- arrangement ---------------------------------------------------------------
  SettingsGroup {
    visible: page.managed
    title: "Arrangement"
    footer: page.draft.length > 1 ? "Drag displays to match how they sit on your desk. Edges snap together." : ""

    Item {
      id: canvas
      readonly property bool isRow: true
      readonly property string anchor: "displays.arrangement"
      Layout.fillWidth: true
      implicitHeight: 230

      readonly property var boxes: page.draft.filter(m => m.enabled !== false).map(m => Object.assign({ name: m.name }, page.pos(m), page.logical(m)))
      readonly property real minX: Math.min.apply(null, boxes.map(b => b.x).concat([0]))
      readonly property real minY: Math.min.apply(null, boxes.map(b => b.y).concat([0]))
      readonly property real spanW: Math.max.apply(null, boxes.map(b => b.x + b.w).concat([1])) - minX
      readonly property real spanH: Math.max.apply(null, boxes.map(b => b.y + b.h).concat([1])) - minY
      readonly property real k: Math.min((width - 60) / spanW, (height - 40) / spanH)
      readonly property real ox: (width - spanW * k) / 2
      readonly property real oy: (height - spanH * k) / 2

      Repeater {
        model: canvas.boxes

        Rectangle {
          id: box
          required property var modelData
          readonly property bool isSelected: modelData.name === page.selected
          x: canvas.ox + (modelData.x - canvas.minX) * canvas.k
          y: canvas.oy + (modelData.y - canvas.minY) * canvas.k
          width: modelData.w * canvas.k
          height: modelData.h * canvas.k
          radius: 6
          color: isSelected ? Theme.alpha(Theme.accent, 0.35) : Theme.surfaceRaised
          border.width: isSelected ? 2 : 1
          border.color: isSelected ? Theme.accent : Theme.borderStrong
          z: drag.drag.active ? 2 : 1

          Column {
            anchors.centerIn: parent
            Text { textFormat: Text.PlainText; anchors.horizontalCenter: parent.horizontalCenter; text: box.modelData.name; color: Theme.foreground; font.family: Theme.fontFamilyUi; font.pixelSize: Theme.fontSm + 1; font.weight: Font.DemiBold }
            Text { textFormat: Text.PlainText; anchors.horizontalCenter: parent.horizontalCenter; text: Math.round(box.modelData.w) + "×" + Math.round(box.modelData.h); color: Theme.foregroundDim; font.family: Theme.fontFamilyUi; font.pixelSize: Theme.fontXs }
          }

          MouseArea {
            id: drag
            anchors.fill: parent
            cursorShape: Qt.OpenHandCursor
            drag.target: page.draft.length > 1 ? box : null
            onPressed: page.selected = box.modelData.name
            onReleased: {
              if (!drag.drag.active && box.x === canvas.ox + (box.modelData.x - canvas.minX) * canvas.k) return
              // Back to layout coordinates, then snap to the nearest edges of the other displays.
              let nx = (box.x - canvas.ox) / canvas.k + canvas.minX
              let ny = (box.y - canvas.oy) / canvas.k + canvas.minY
              const me = box.modelData
              const snap = 120
              for (const o of canvas.boxes) {
                if (o.name === me.name) continue
                for (const cx of [o.x + o.w, o.x - me.w, o.x, o.x + o.w - me.w]) if (Math.abs(nx - cx) < snap) { nx = cx; break }
                for (const cy of [o.y, o.y + o.h, o.y - me.h, o.y + o.h - me.h]) if (Math.abs(ny - cy) < snap) { ny = cy; break }
              }
              page.update(me.name, { position: Math.round(nx) + "x" + Math.round(ny) })
              // Re-anchor the binding-free position to the model.
              box.x = Qt.binding(() => canvas.ox + (box.modelData.x - canvas.minX) * canvas.k)
              box.y = Qt.binding(() => canvas.oy + (box.modelData.y - canvas.minY) * canvas.k)
            }
          }
        }
      }
    }
  }

  // ---- the selected display ---------------------------------------------------------
  SettingsGroup {
    visible: page.managed && page.current !== null
    title: page.current ? page.current.name + (page.current.description ? "  ·  " + page.current.description.replace(/\s+\S+$/, "") : "") : ""

    headerExtra: Segmented {
      visible: page.draft.length > 1
      options: page.draft.map(m => ({ value: m.name, label: m.name }))
      value: page.selected
      onActivated: v => page.selected = v
    }

    SwitchRow {
      anchor: "displays.enabled"
      title: "Use this display"
      checked: page.current ? page.current.enabled !== false : false
      onToggled: c => {
        if (!c && page.draft.filter(m => m.enabled !== false).length <= 1) return
        page.update(page.selected, { enabled: c })
      }
    }
    ChoiceRow {
      anchor: "displays.resolution"
      title: "Resolution"
      readonly property var table: page.modes(page.currentLive)
      options: Object.keys(table).sort((a, b) => b.split("x")[0] * b.split("x")[1] - a.split("x")[0] * a.split("x")[1]).map(r => ({ value: r, label: r.replace("x", " × ") }))
      value: page.current ? page.splitMode(page.current.mode).res : ""
      onChosen: v => {
        const rates = table[v] || [60]
        page.update(page.selected, { mode: v + "@" + Math.max.apply(null, rates) })
      }
    }
    ChoiceRow {
      anchor: "displays.refresh"
      title: "Refresh rate"
      help: "How many times per second the screen redraws. Higher is smoother (mouse, scrolling, games) and uses slightly more power. Pick the highest your monitor offers."
      readonly property var res: page.current ? page.splitMode(page.current.mode).res : ""
      options: ((page.modes(page.currentLive))[res] || []).sort((a, b) => b - a).map(r => ({ value: r, label: (Math.round(r * 100) / 100) + " Hz" }))
      value: page.current ? page.splitMode(page.current.mode).rate : 0
      onChosen: v => page.update(page.selected, { mode: res + "@" + v })
    }
    ChoiceRow {
      anchor: "displays.scale"
      title: "Scale"
      help: "Makes everything bigger without lowering the resolution: 125% shows text and controls a quarter larger. Pick fractional values (125%, 150%) only if 100% or 200% look wrong — some older (XWayland) apps get blurry at fractional scales."
      subtitle: "Bigger text and controls on high-resolution screens"
      options: [1, 1.25, 1.333333, 1.5, 1.6, 1.666667, 1.75, 2, 2.5, 3].map(s => ({ value: s, label: Math.round(s * 100) + "%" }))
      value: page.current ? page.current.scale : 1
      onChosen: v => page.update(page.selected, { scale: v })
    }
    ChoiceRow {
      anchor: "displays.rotation"
      title: "Rotation"
      options: [{ value: 0, label: "Standard" }, { value: 1, label: "90°" }, { value: 2, label: "180°" }, { value: 3, label: "270°" }]
      value: page.current ? (page.current.transform || 0) : 0
      onChosen: v => page.update(page.selected, { transform: v })
    }
    SwitchRow {
      anchor: "displays.hdr"
      visible: !!(page.currentLive && page.currentLive.hardwareDetails && page.currentLive.hardwareDetails.hdr)
      title: "HDR"
      help: "Keeps this display in HDR all the time, desktop included, so HDR games and videos show their full brightness and color. Ordinary (SDR) windows are mapped into HDR and can look a little duller than in SDR mode. Turns on 10-bit color. Experimental in Hyprland."
      subtitle: "Always on, desktop included"
      checked: page.current ? !!page.current.hdr : false
      onToggled: c => page.update(page.selected, { hdr: c })
    }
    SwitchRow {
      anchor: "displays.bitdepth"
      title: "10-bit color"
      help: "Sends 1024 shades per color channel to the monitor instead of 256, which removes visible banding in gradients. Needs a 10-bit capable monitor and cable; some screen recorders and older apps show wrong colors with it."
      subtitle: "Smoother gradients; some apps and screen recorders don't support it"
      enabled: !(page.current && page.current.hdr)
      checked: page.current ? (page.current.bitdepth === 10 || !!page.current.hdr) : false
      onToggled: c => page.update(page.selected, { bitdepth: c ? 10 : 8 })
    }
  }

  RowLayout {
    visible: page.managed
    Layout.fillWidth: true
    spacing: 10
    Item { Layout.fillWidth: true }
    PushButton { text: "Undo changes"; enabled: page.dirty; onClicked: page.resetDraft() }
    PushButton { text: "Apply"; primary: true; enabled: page.dirty && !Settings.busy; onClicked: page.apply() }
  }

  // ---- everywhere ---------------------------------------------------------------------
  SettingsGroup {
    title: "All displays"

    ChoiceRow {
      key: "displays.vrr"
      title: "Variable refresh rate"
      subtitle: "Adaptive sync (FreeSync / G-Sync). On NVIDIA, “games only” avoids desktop flicker."
      options: [{ value: 0, label: "Off" }, { value: 1, label: "Always" }, { value: 2, label: "Fullscreen apps" }, { value: 3, label: "Fullscreen games" }]
    }
    ChoiceRow {
      key: "displays.autoHdr"
      visible: page.live.some(m => m.hardwareDetails && m.hardwareDetails.hdr)
      title: "HDR in fullscreen"
      subtitle: "Switch an SDR display to HDR while a fullscreen game or video asks for it"
      options: [{ value: 0, label: "Off" }, { value: 1, label: "When asked" }]
    }
    SettingsRow {
      anchor: "displays.brightness"
      title: "Brightness"
      help: "Changes the monitor's own backlight over the cable (DDC/CI), like its physical buttons. Needs DDC/CI turned on in the monitor's menu."
      subtitle: page.brightness < 0 ? "Needs monitors with DDC/CI and access to /dev/i2c-*" : "External monitors (DDC/CI); changes take a moment"
      resettable: false
      enabled: page.brightness >= 0
      StyledSlider {
        Layout.preferredWidth: 200
        value: Math.max(0, page.brightness) / 100
        onMoved: v => { page.brightDrag = Math.round(v * 100); brightTimer.restart() }
      }
      Text { textFormat: Text.PlainText; Layout.preferredWidth: 58; horizontalAlignment: Text.AlignRight; text: page.brightness >= 0 ? page.brightness + "%" : "—"; color: Theme.foregroundDim; font.family: Theme.fontFamilyUi; font.pixelSize: Theme.fontSm + 1 }
      Timer { id: brightTimer; interval: 350; onTriggered: { Brightness.set(page.brightDrag); page.brightDrag = -1 } }
    }
    NavRow {
      anchor: "displays.nightlight"
      icon: "󰖔"
      iconTint: Theme.orange
      title: "Night Light"
      value: ({ off: "Off", schedule: "Scheduled", always: "On" })[Settings.get("nightlight.mode")] || ""
      onClicked: page.nav.open("nightlight", "")
    }
  }

  // ---- workspaces ------------------------------------------------------------------------
  SettingsGroup {
    visible: page.managed && page.draft.length > 1
    title: "Workspaces"
    help: "Workspaces are separate desktops (SUPER + 1…0). Each can be tied to one display, so SUPER + 6 always shows up on your right monitor, say. “Any display” opens it on whichever display has focus."
    footer: "Which display each workspace opens on."

    readonly property var rules: Settings.get("displays.workspaces") || []

    Repeater {
      model: 10
      ChoiceRow {
        required property int index
        readonly property string ws: String(index + 1)
        readonly property var rule: (Settings.get("displays.workspaces") || []).find(r => String(r.workspace) === ws)
        anchor: "displays.workspaces"
        title: "Workspace " + ws
        options: [{ value: "", label: "Any display" }].concat(page.draft.map(m => ({ value: m.name, label: m.name })))
        value: rule ? rule.monitor : ""
        onChosen: v => {
          const list = (Settings.get("displays.workspaces") || []).filter(r => String(r.workspace) !== ws)
          if (v) list.push({ workspace: ws, monitor: v, default: false, persistent: rule ? !!rule.persistent : false })
          list.sort((a, b) => Number(a.workspace) - Number(b.workspace))
          // A display starts on the first of its workspaces.
          const first = {}
          for (const r of list) { r.default = !(r.monitor in first); first[r.monitor] = true }
          Settings.set("displays.workspaces", list)
        }
      }
    }
  }

  SettingsGroup {
    NavRow {
      icon: "󰕰"
      iconTint: Theme.cyan
      title: "Apps that always open on a workspace"
      subtitle: "Send an app to a workspace or display every time it opens"
      value: (Settings.get("apps.rules") || []).length ? (Settings.get("apps.rules") || []).length + " rules" : ""
      onClicked: page.nav.open("apprules", "")
    }
  }

  SettingsGroup {
    visible: page.managed
    ButtonRow {
      title: "Stop managing displays"
      subtitle: "Go back to ~/.config/hypr/monitors.lua"
      buttonText: "Stop"
      destructive: true
      onPressed: { Settings.set("displays.managed", false); Settings.flushNow() }
    }
  }
}
