import QtQuick
import qs.Commons

// Horizontal slider (0..1). Emits moved(value) while dragging or scrolling.
Item {
  id: root

  property real value: 0
  property color fill: Theme.accent
  signal moved(real value)
  signal released()          // after a drag or a wheel step (for slow settings like DDC brightness)

  implicitHeight: 22
  implicitWidth: 200

  Rectangle {
    id: track
    anchors.verticalCenter: parent.verticalCenter
    width: parent.width
    height: 6
    radius: 3
    color: Theme.alpha(Theme.foreground, 0.12)

    Rectangle {
      width: Math.max(height, track.width * Math.max(0, Math.min(1, root.value)))
      height: parent.height
      radius: parent.radius
      color: root.fill
      Behavior on width { enabled: !drag.pressed; NumberAnimation { duration: Theme.animFast } }
    }
  }

  Rectangle {
    x: Math.max(0, Math.min(root.width - width, track.width * root.value - width / 2))
    anchors.verticalCenter: parent.verticalCenter
    width: 14
    height: 14
    radius: 7
    color: Theme.foreground
    border.width: 2
    border.color: root.fill
    scale: drag.pressed || drag.containsMouse ? 1.15 : 1
    Behavior on scale { NumberAnimation { duration: Theme.animFast } }
  }

  MouseArea {
    id: drag
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    function update(x) { root.moved(Math.max(0, Math.min(1, x / width))) }
    onPressed: m => update(m.x)
    onPositionChanged: m => { if (pressed) update(m.x) }
    onReleased: root.released()
    onCanceled: root.released()       // the page took over the drag: keep what was set
    onWheel: w => {
      const n = notches.take(w.angleDelta.y)
      if (n) { root.moved(Math.max(0, Math.min(1, root.value + n * 0.05))); wheelDone.restart() }
    }
  }
  WheelSteps { id: notches }
  Timer { id: wheelDone; interval: 400; onTriggered: root.released() }
}
