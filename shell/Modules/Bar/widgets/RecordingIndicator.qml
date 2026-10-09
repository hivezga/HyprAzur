import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Components
import qs.Services
import ".."

// While the screen is being recorded: a pulsing dot and the elapsed time; click stops it.
HoverButton {
  id: root
  property var bar: null
  readonly property bool vertical: bar ? bar.vertical : false
  readonly property bool shown: Recorder.recording
  property string elapsed: "0:00"

  implicitWidth: vertical ? (bar ? bar.inner : 28) + 2 : grid.implicitWidth + 16
  implicitHeight: vertical ? grid.implicitHeight + 10 : (bar ? bar.inner : 28)
  color: Theme.alpha(Theme.red, 0.16)
  onClicked: Recorder.stop()

  Component.onCompleted: Recorder.users++
  Component.onDestruction: Recorder.users--

  Timer {
    interval: 1000
    repeat: true
    running: Recorder.recording
    triggeredOnStart: true
    onTriggered: {
      const s = Math.max(0, Math.floor((Date.now() - Recorder.since) / 1000))
      root.elapsed = Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0")
    }
  }

  GridLayout {
    id: grid
    anchors.centerIn: parent
    flow: root.vertical ? GridLayout.LeftToRight : GridLayout.TopToBottom
    columns: root.vertical ? 1 : -1
    rows: root.vertical ? -1 : 1
    columnSpacing: 6
    rowSpacing: 2
    Rectangle {
      Layout.alignment: Qt.AlignHCenter
      width: 8; height: 8; radius: 4
      color: Theme.red
      SequentialAnimation on opacity {
        running: Recorder.recording && !Theme.reduceMotion
        loops: Animation.Infinite
        NumberAnimation { to: 0.3; duration: 700 }
        NumberAnimation { to: 1; duration: 700 }
      }
    }
    StyledText { Layout.alignment: Qt.AlignHCenter; text: root.elapsed; font.pixelSize: root.vertical ? Theme.fontXs : Theme.fontSm; color: Theme.red }
  }
  BarTooltip { bar: root.bar; title: "Recording the screen"; text: "Click to stop (or ALT + PRINT)" }
}
