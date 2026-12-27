import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import qs.Commons
import qs.Components

// Workspace pills for one monitor: active = long accent pill, occupied = filled dot.
// With "numbers" (System Settings > Bar) each pill shows its workspace number.
// Lies along the bar: a row in a horizontal bar, a column in a vertical one.
Rectangle {
  id: root

  property var bar: null
  readonly property bool vertical: bar ? bar.vertical : false
  readonly property string monitorName: bar ? bar.monitorName : ""
  readonly property var monitor: Hyprland.monitors.values.find(m => m.name === monitorName) || null
  readonly property int activeId: monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1
  readonly property bool numbers: Config.bar.workspaceStyle === "numbers"
  readonly property var workspaces: Hyprland.workspaces.values
    .filter(w => w.id > 0 && w.monitor && w.monitor.name === monitorName)
    .sort((a, b) => a.id - b.id)

  implicitWidth: vertical ? (bar ? bar.inner : 28) : grid.implicitWidth + 16
  implicitHeight: vertical ? grid.implicitHeight + 16 : (bar ? bar.inner : 28)
  radius: Math.min(width, height) / 2
  color: Theme.alpha(Theme.backgroundDarker, 0.45)

  GridLayout {
    id: grid
    anchors.centerIn: parent
    flow: root.vertical ? GridLayout.LeftToRight : GridLayout.TopToBottom
    columns: root.vertical ? 1 : -1
    rows: root.vertical ? -1 : 1
    rowSpacing: 6
    columnSpacing: 6

    Repeater {
      // Created/removed workspaces animate in and out instead of rebuilding every pill.
      model: ScriptModel { values: root.workspaces }

      Rectangle {
        id: pill
        required property var modelData
        readonly property bool isActive: modelData.id === root.activeId
        readonly property bool occupied: modelData.toplevels.values.length > 0
        readonly property bool urgent: modelData.urgent
        // Length along the bar, thickness across it.
        readonly property real len: root.numbers ? (isActive ? 30 : 18) : (isActive ? 26 : 10)
        readonly property real thick: root.numbers ? 18 : 10

        Layout.preferredWidth: root.vertical ? thick : len
        Layout.preferredHeight: root.vertical ? len : thick
        radius: thick / 2
        color: urgent ? Theme.red : isActive ? Theme.accent : occupied ? Theme.foregroundDim : Theme.alpha(Theme.foreground, 0.22)
        Behavior on Layout.preferredWidth { NumberAnimation { duration: Theme.anim; easing.type: Theme.easing } }
        Behavior on Layout.preferredHeight { NumberAnimation { duration: Theme.anim; easing.type: Theme.easing } }
        Behavior on color { ColorAnimation { duration: Theme.anim } }

        Text {
          textFormat: Text.PlainText
          visible: root.numbers
          anchors.centerIn: parent
          text: pill.modelData.id
          color: pill.isActive || pill.urgent || pill.occupied ? Theme.onAccent : Theme.foreground
          font.family: Theme.fontFamilyUi
          font.pixelSize: Theme.fontXs
          font.weight: Font.Bold
        }

        MouseArea {
          anchors.fill: parent
          anchors.margins: -4
          cursorShape: Qt.PointingHandCursor
          onClicked: pill.modelData.activate()
        }
      }
    }
  }

  MouseArea {
    anchors.fill: parent
    acceptedButtons: Qt.NoButton
    onWheel: w => {
      const n = notches.take(w.angleDelta.y)
      if (n) Hyprland.dispatch(`hl.dsp.focus({ workspace = "${n > 0 ? "m-1" : "m+1"}" })`)
    }
  }
  WheelSteps { id: notches }
}
