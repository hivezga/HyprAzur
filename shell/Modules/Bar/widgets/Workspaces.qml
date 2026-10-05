import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import qs.Commons
import qs.Components

// Workspace pills for one monitor: active = wide accent pill, occupied = filled dot.
Rectangle {
  id: root

  required property string monitorName
  readonly property var monitor: Hyprland.monitors.values.find(m => m.name === monitorName) || null
  readonly property int activeId: monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1
  readonly property var workspaces: Hyprland.workspaces.values
    .filter(w => w.id > 0 && w.monitor && w.monitor.name === monitorName)
    .sort((a, b) => a.id - b.id)

  implicitWidth: row.implicitWidth + 16
  implicitHeight: 28
  radius: height / 2
  color: Theme.alpha(Theme.backgroundDarker, 0.45)

  RowLayout {
    id: row
    anchors.centerIn: parent
    spacing: 6

    Repeater {
      model: root.workspaces

      Rectangle {
        id: pill
        required property var modelData
        readonly property bool isActive: modelData.id === root.activeId
        readonly property bool occupied: modelData.toplevels.values.length > 0
        readonly property bool urgent: modelData.urgent

        Layout.preferredWidth: isActive ? 26 : 10
        Layout.preferredHeight: 10
        radius: 5
        color: urgent ? Theme.red : isActive ? Theme.accent : occupied ? Theme.foregroundDim : Theme.alpha(Theme.foreground, 0.22)
        Behavior on Layout.preferredWidth { NumberAnimation { duration: Theme.anim; easing.type: Theme.easing } }
        Behavior on color { ColorAnimation { duration: Theme.anim } }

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
    onWheel: w => Hyprland.dispatch(`hl.dsp.focus({ workspace = "${w.angleDelta.y > 0 ? "m-1" : "m+1"}" })`)
  }
}
