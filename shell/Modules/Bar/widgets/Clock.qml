import QtQuick
import Quickshell
import qs.Commons
import qs.Components
import qs.Services
import ".."

// Date & time; click for the calendar. A vertical bar stacks hours over minutes.
HoverButton {
  id: root
  property var bar: null
  readonly property bool vertical: bar ? bar.vertical : false
  readonly property bool twelve: /h/.test(Config.bar.clockFormat) && !/H/.test(Config.bar.clockFormat)

  implicitWidth: vertical ? (bar ? bar.inner : 28) + 2 : label.implicitWidth + 24
  implicitHeight: vertical ? label.implicitHeight + 12 : (bar ? bar.inner : 28)
  active: ShellState.panel === "calendar"
  onClicked: ShellState.togglePanel("calendar")

  SystemClock { id: clock; precision: SystemClock.Minutes }

  StyledText {
    id: label
    anchors.centerIn: parent
    horizontalAlignment: Text.AlignHCenter
    lineHeight: 0.9
    text: root.vertical ? Qt.formatDateTime(clock.date, root.twelve ? "h\nmm" : "HH\nmm") : Qt.formatDateTime(clock.date, Config.bar.clockFormat)
    font.weight: Font.DemiBold
  }
  BarTooltip { bar: root.bar; active: root.vertical; text: Qt.formatDateTime(clock.date, "dddd d MMMM yyyy") }
}
