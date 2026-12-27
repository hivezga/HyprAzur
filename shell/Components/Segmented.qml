import QtQuick
import QtQuick.Layouts
import qs.Commons

// Segmented control. options: [{ value, label, icon? }]; emits activated(value).
Rectangle {
  id: root

  property var options: []
  property var value
  signal activated(var value)

  implicitHeight: 30
  implicitWidth: row.implicitWidth + 6
  radius: Theme.radiusSm + 2
  color: Theme.alpha(Theme.foreground, 0.07)

  readonly property int current: options.findIndex(o => o.value === value)

  // Tab focuses it; Left/Right pick the neighbouring segment.
  function step(d) {
    const n = Math.max(0, Math.min(options.length - 1, current + d))
    if (options[n] && n !== current) activated(options[n].value)
  }
  activeFocusOnTab: enabled && visible
  Keys.onLeftPressed: step(-1)
  Keys.onRightPressed: step(1)
  Accessible.role: Accessible.PageTabList
  Accessible.name: current >= 0 ? String(options[current].label) : ""
  Accessible.focusable: true

  // Sliding highlight behind the selected segment.
  Rectangle {
    visible: root.current >= 0
    readonly property Item target: repeater.count > root.current && root.current >= 0 ? repeater.itemAt(root.current) : null
    x: target ? row.x + target.x : 0
    y: 3
    width: target ? target.width : 0
    height: parent.height - 6
    radius: Theme.radiusSm
    color: Theme.surfaceRaised
    border.width: 1
    border.color: Theme.border
    Behavior on x { NumberAnimation { duration: Theme.anim; easing.type: Theme.easing } }
    Behavior on width { NumberAnimation { duration: Theme.anim; easing.type: Theme.easing } }
  }

  RowLayout {
    id: row
    anchors.centerIn: parent
    spacing: 0

    Repeater {
      id: repeater
      model: root.options

      Item {
        required property var modelData
        required property int index
        Layout.preferredHeight: root.height - 6
        Layout.preferredWidth: Math.max(56, label.implicitWidth + 24)

        Text {
          textFormat: Text.PlainText
          id: label
          anchors.centerIn: parent
          text: (parent.modelData.icon ? parent.modelData.icon + "  " : "") + parent.modelData.label
          color: parent.index === root.current ? Theme.foreground : Theme.foregroundDim
          font.family: Theme.fontFamilyUi
          font.pixelSize: Theme.fontSm + 1
          font.weight: parent.index === root.current ? Font.DemiBold : Font.Normal
        }

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: root.activated(parent.modelData.value)
        }
      }
    }
  }
  FocusRing {}
}
