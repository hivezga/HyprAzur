import QtQuick
import QtQuick.Layouts
import qs.Commons

// [ − ] value [ + ] for small integer ranges. Emits changed(newValue).
Rectangle {
  id: root

  property real value: 0
  property real from: 0
  property real to: 100
  property real step: 1
  property string suffix: ""
  property int decimals: 0
  signal changed(real value)

  implicitHeight: 28
  implicitWidth: row.implicitWidth
  radius: Theme.radiusSm + 2
  color: Theme.alpha(Theme.foreground, 0.07)

  function bump(dir) {
    const next = Math.max(from, Math.min(to, Math.round((value + dir * step) / step) * step))
    if (next !== value) changed(Number(next.toFixed(decimals)))
  }

  // Tab focuses it; arrow keys step the value.
  activeFocusOnTab: enabled && visible
  Keys.onLeftPressed: bump(-1)
  Keys.onDownPressed: bump(-1)
  Keys.onRightPressed: bump(1)
  Keys.onUpPressed: bump(1)
  Accessible.role: Accessible.SpinBox
  Accessible.name: value.toFixed(decimals) + suffix
  Accessible.focusable: true
  Accessible.onIncreaseAction: bump(1)
  Accessible.onDecreaseAction: bump(-1)

  RowLayout {
    id: row
    anchors.fill: parent
    spacing: 0

    Repeater {
      model: [-1, 0, 1]

      Item {
        id: cell
        required property int modelData
        Layout.fillHeight: true
        Layout.preferredWidth: modelData === 0 ? Math.max(44, valueText.implicitWidth + 12) : 28

        Text {
          textFormat: Text.PlainText
          id: valueText
          anchors.centerIn: parent
          text: parent.modelData === 0 ? root.value.toFixed(root.decimals) + root.suffix : parent.modelData < 0 ? "−" : "+"
          color: parent.modelData === 0 ? Theme.foreground
               : (parent.modelData < 0 ? root.value > root.from : root.value < root.to) ? Theme.foreground : Theme.muted
          font.family: Theme.fontFamilyUi
          font.pixelSize: parent.modelData === 0 ? Theme.fontSm + 1 : Theme.fontLg
          font.features: { "tnum": 1 }
        }

        MouseArea {
          anchors.fill: parent
          enabled: parent.modelData !== 0
          cursorShape: Qt.PointingHandCursor
          onClicked: root.bump(parent.modelData)
          onPressAndHold: holdTimer.start()
          onReleased: holdTimer.stop()
          onCanceled: holdTimer.stop()      // the page took over the drag
          Timer { id: holdTimer; interval: 80; repeat: true; onTriggered: root.bump(cell.modelData) }
        }
      }
    }
  }

  MouseArea {
    anchors.fill: parent
    acceptedButtons: Qt.NoButton
    onWheel: w => { const n = notches.take(w.angleDelta.y); if (n) root.bump(n > 0 ? 1 : -1) }
  }
  WheelSteps { id: notches }
  FocusRing {}
}
