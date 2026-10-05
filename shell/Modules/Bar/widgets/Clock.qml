import QtQuick
import Quickshell
import qs.Commons
import qs.Components
import qs.Services

// Date & time; click for the calendar.
HoverButton {
  implicitWidth: label.implicitWidth + 24
  implicitHeight: 28
  active: ShellState.panel === "calendar"
  onClicked: ShellState.togglePanel("calendar")

  SystemClock { id: clock; precision: SystemClock.Minutes }

  StyledText {
    id: label
    anchors.centerIn: parent
    text: Qt.formatDateTime(clock.date, Config.bar.clockFormat)
    font.weight: Font.DemiBold
  }
}
