import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Components
import qs.Services
import "../../Bar/modules.js" as Modules

// Drag the bar's modules between its zones (start / middle / end) and the
// "not in the bar" tray below. × removes a module, + adds it at the end.
Item {
  id: editor

  readonly property bool isRow: true
  property string anchor: "bar.layout"

  readonly property var layout: Modules.clean(Settings.get("bar.layout"))
  readonly property var unused: Modules.unused(Settings.get("bar.layout"))
  readonly property bool vertical: ["left", "right"].indexOf(Settings.get("bar.position")) >= 0
  readonly property var zoneTitles: vertical ? { start: "Top", center: "Middle", end: "Bottom" } : { start: "Left", center: "Middle", end: "Right" }

  // Drag state.
  property string dragId: ""
  property point dragPos: Qt.point(0, 0)
  property string hoverId: ""
  property var zoneItems: ({})

  Layout.fillWidth: true
  implicitHeight: col.implicitHeight + 28

  // The island shows it, so the bar doesn't, wherever it is placed (System Settings > Bar > Shown by).
  function onIsland(id) {
    const mode = Settings.get("bar.mode")
    const feature = { media: "media", clock: "clock" }[id]
    return !!feature && (mode === "island" || mode === "both" && Settings.get("bar.shared." + feature) !== "bar")
  }

  function info(id) { return Modules.modules[id] || { label: id, icon: "?" } }

  function move(id, zone, index) {
    const l = Modules.clean(Settings.get("bar.layout"))
    for (const z of Modules.zones) l[z] = l[z].filter(m => m !== id)
    if (zone !== "unused") l[zone].splice(Math.max(0, Math.min(index, l[zone].length)), 0, id)
    Settings.set("bar.layout", l)
  }

  // Where would a drop at `pos` (editor coordinates) land? -> { zone, index } or null
  function target(pos) {
    for (const zone in zoneItems) {
      const box = zoneItems[zone]
      const p = box.mapFromItem(editor, pos.x, pos.y)
      if (p.x < 0 || p.y < 0 || p.x > box.width || p.y > box.height) continue
      if (zone === "unused") return { zone: zone, index: 0 }
      let index = 0
      for (const chip of box.chips()) {
        if (chip.moduleId === dragId) continue
        const c = chip.mapToItem(box, 0, 0)
        if (c.y + chip.height / 2 < p.y) index++
      }
      return { zone: zone, index: index }
    }
    return null
  }

  ColumnLayout {
    id: col
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.margins: 14
    spacing: 10

    RowLayout {
      Layout.fillWidth: true
      spacing: 10

      Repeater {
        model: Modules.zones
        Zone {
          required property string modelData
          zone: modelData
          title: editor.zoneTitles[modelData]
          ids: editor.layout[modelData]
          Layout.fillWidth: true
          Layout.preferredWidth: 1
          Layout.alignment: Qt.AlignTop
        }
      }
    }

    Zone {
      zone: "unused"
      title: "Not in the bar"
      ids: editor.unused
      Layout.fillWidth: true
      flowing: true
    }

    Text {
      Layout.fillWidth: true
      text: editor.hoverId ? "<b>" + editor.info(editor.hoverId).label + ":</b> " + editor.info(editor.hoverId).description
                             + (editor.onIsland(editor.hoverId) ? " <b>The island shows this now</b>, so it isn't in the bar" + (Island.fixed.length > 0 && Island.fixed.length < Quickshell.screens.length ? " on " + Island.fixed.join(" and ") : "") + "." : "")
                             + (editor.info(editor.hoverId).auto ? " <i>(only shows while it has something to show)</i>" : "")
                           : "Drag modules to arrange them. Hover one to see what it does."
      textFormat: Text.StyledText
      wrapMode: Text.Wrap
      color: Theme.foregroundDim
      font.family: Theme.fontFamilyUi
      font.pixelSize: Theme.fontSm
    }
  }

  // The chip being dragged.
  Rectangle {
    visible: editor.dragId !== ""
    x: editor.dragPos.x - width / 2
    y: editor.dragPos.y - height / 2
    z: 10
    width: ghostRow.implicitWidth + 20
    height: 30
    radius: Theme.radiusSm + 2
    color: Theme.accent
    opacity: 0.92
    Row {
      id: ghostRow
      anchors.centerIn: parent
      spacing: 6
      Glyph { text: editor.dragId ? editor.info(editor.dragId).icon : ""; size: Theme.fontMd; color: Theme.onAccent }
      Text { textFormat: Text.PlainText; text: editor.dragId ? editor.info(editor.dragId).label : ""; color: Theme.onAccent; font.family: Theme.fontFamilyUi; font.pixelSize: Theme.fontSm + 1; font.weight: Font.DemiBold }
    }
  }

  // One drop zone with its chips (a column, or flowing chips for "not in the bar").
  component Zone: Rectangle {
    id: zoneBox
    property string zone: ""
    property string title: ""
    property var ids: []
    property bool flowing: false
    readonly property var drop: editor.dragId !== "" ? editor.target(editor.dragPos) : null
    readonly property bool hot: drop !== null && drop.zone === zone

    function chips() {
      const out = []
      const holder = flowing ? flowBox : columnBox
      for (let i = 0; i < holder.children.length; i++) if (holder.children[i].moduleId) out.push(holder.children[i])
      return out
    }

    Component.onCompleted: { const z = editor.zoneItems; z[zone] = zoneBox; editor.zoneItems = z }
    implicitHeight: inner.implicitHeight + 20
    radius: Theme.radius
    color: hot ? Theme.alpha(Theme.accent, 0.12) : Theme.alpha(Theme.backgroundDarker, 0.35)
    border.width: 1
    border.color: hot ? Theme.borderStrong : Theme.border

    ColumnLayout {
      id: inner
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.margins: 10
      spacing: 6

      Text {
        textFormat: Text.PlainText
        text: zoneBox.title
        color: Theme.foregroundDim
        font.family: Theme.fontFamilyUi
        font.pixelSize: Theme.fontXs + 1
        font.weight: Font.DemiBold
        font.capitalization: Font.AllUppercase
        font.letterSpacing: 0.8
      }
      Column {
        id: columnBox
        visible: !zoneBox.flowing
        Layout.fillWidth: true
        spacing: 4
        Repeater { model: zoneBox.flowing ? [] : zoneBox.ids; Chip { width: columnBox.width; inBar: true } }
      }
      Flow {
        id: flowBox
        visible: zoneBox.flowing
        Layout.fillWidth: true
        spacing: 6
        Repeater { model: zoneBox.flowing ? zoneBox.ids : []; Chip { inBar: false } }
      }
      Text {
        textFormat: Text.PlainText
        visible: zoneBox.ids.length === 0
        text: zoneBox.flowing ? "Every module is in the bar." : "Drop modules here"
        color: Theme.textMuted
        font.family: Theme.fontFamilyUi
        font.pixelSize: Theme.fontSm
      }
    }
  }

  component Chip: Rectangle {
    id: chip
    required property string modelData
    readonly property string moduleId: modelData
    property bool inBar: true
    readonly property var meta: editor.info(modelData)
    readonly property bool away: inBar && editor.onIsland(modelData)

    implicitWidth: chipRow.implicitWidth + 16
    height: 30
    radius: Theme.radiusSm + 2
    opacity: editor.dragId === modelData ? 0.35 : away ? 0.55 : 1
    color: mouse.containsMouse ? Theme.alpha(Theme.foreground, 0.13) : Theme.alpha(Theme.foreground, 0.07)

    RowLayout {
      id: chipRow
      anchors.fill: parent
      anchors.leftMargin: 8
      anchors.rightMargin: 4
      spacing: 6
      Glyph { text: chip.meta.icon; size: Theme.fontMd; color: Theme.accent }
      Text {
        textFormat: Text.PlainText
        Layout.fillWidth: true
        text: chip.meta.label
        elide: Text.ElideRight
        color: Theme.foreground
        font.family: Theme.fontFamilyUi
        font.pixelSize: Theme.fontSm + 1
      }
      Text {
        visible: chip.away
        text: "on the island"
        color: Theme.textMuted
        font.family: Theme.fontFamilyUi
        font.pixelSize: Theme.fontXs + 1
      }
      // × removes from the bar, + adds to the end.
      Rectangle {
        implicitWidth: 22
        implicitHeight: 22
        radius: 11
        color: action.containsMouse ? Theme.alpha(chip.inBar ? Theme.red : Theme.green, 0.25) : "transparent"
        Glyph { anchors.centerIn: parent; text: chip.inBar ? "󰅖" : "󰐕"; size: Theme.fontSm; color: chip.inBar ? Theme.red : Theme.green }
        MouseArea {
          id: action
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: editor.move(chip.modelData, chip.inBar ? "unused" : "end", 999)
        }
      }
    }

    MouseArea {
      id: mouse
      anchors.fill: parent
      anchors.rightMargin: 28
      hoverEnabled: true
      cursorShape: editor.dragId ? Qt.ClosedHandCursor : Qt.OpenHandCursor
      preventStealing: true
      property point start
      onEntered: editor.hoverId = chip.modelData
      onExited: if (editor.hoverId === chip.modelData) editor.hoverId = ""
      onPressed: m => start = Qt.point(m.x, m.y)
      onPositionChanged: m => {
        if (!pressed) return
        if (!editor.dragId && Math.abs(m.x - start.x) + Math.abs(m.y - start.y) > 5) editor.dragId = chip.modelData
        if (editor.dragId) editor.dragPos = chip.mapToItem(editor, m.x, m.y)
      }
      onReleased: {
        if (!editor.dragId) return
        // Clear the drag first: moving the module rebuilds the lists and destroys this chip.
        const id = editor.dragId
        const t = editor.target(editor.dragPos)
        editor.dragId = ""
        if (t) editor.move(id, t.zone, t.index)
      }
      onCanceled: editor.dragId = ""
    }
  }
}
