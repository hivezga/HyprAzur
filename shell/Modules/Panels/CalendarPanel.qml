import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Components

// Month calendar with today highlighted; arrows / scroll change month.
ColumnLayout {
  id: root
  spacing: Theme.pad

  SystemClock { id: clock; precision: SystemClock.Minutes }
  property date shown: new Date(clock.date.getFullYear(), clock.date.getMonth(), 1)

  function shift(months) {
    root.shown = new Date(root.shown.getFullYear(), root.shown.getMonth() + months, 1)
  }

  // Big clock.
  ColumnLayout {
    Layout.fillWidth: true
    spacing: 0
    StyledText {
      Layout.alignment: Qt.AlignHCenter
      // 12- or 24-hour like the bar's clock (System Settings > Bar).
      text: Qt.formatTime(clock.date, /H/.test(Config.bar.clockFormat || "HH") ? "HH:mm" : "h:mm AP")
      font.pixelSize: Math.round(44 * Theme.fontScale)
      font.weight: Font.Bold
      color: Theme.accent
    }
    StyledText {
      Layout.alignment: Qt.AlignHCenter
      text: Qt.formatDate(clock.date, "dddd, d MMMM yyyy")
      color: Theme.foregroundDim
    }
  }

  RowLayout {
    Layout.fillWidth: true
    IconButton { icon: "󰅁"; iconSize: Theme.fontMd; onClicked: root.shift(-1) }
    StyledText {
      Layout.fillWidth: true
      horizontalAlignment: Text.AlignHCenter
      text: Qt.formatDate(root.shown, "MMMM yyyy")
      font.weight: Font.DemiBold
      MouseArea { anchors.fill: parent; onClicked: root.shown = new Date(clock.date.getFullYear(), clock.date.getMonth(), 1) }
    }
    IconButton { icon: "󰅂"; iconSize: Theme.fontMd; onClicked: root.shift(1) }
  }

  GridLayout {
    Layout.fillWidth: true
    columns: 7
    rowSpacing: 2
    columnSpacing: 2

    Repeater {
      model: ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
      StyledText {
        required property string modelData
        Layout.fillWidth: true
        horizontalAlignment: Text.AlignHCenter
        text: modelData
        font.pixelSize: Theme.fontXs
        color: Theme.foregroundDim
      }
    }

    Repeater {
      // 6 weeks starting on the Monday on/before the 1st.
      model: 42
      Rectangle {
        required property int index
        readonly property int lead: (root.shown.getDay() + 6) % 7
        readonly property date day: new Date(root.shown.getFullYear(), root.shown.getMonth(), index - lead + 1)
        readonly property bool inMonth: day.getMonth() === root.shown.getMonth()
        readonly property bool today: day.toDateString() === clock.date.toDateString()

        Layout.fillWidth: true
        implicitHeight: 34
        radius: Theme.radiusSm
        color: today ? Theme.accent : "transparent"

        StyledText {
          anchors.centerIn: parent
          text: parent.day.getDate()
          font.weight: parent.today ? Font.Bold : Font.Normal
          color: parent.today ? Theme.onAccent : parent.inMonth ? Theme.foreground : Theme.alpha(Theme.foregroundDim, 0.45)
        }
      }
    }
  }

  WheelHandler { onWheel: e => { const n = notches.take(e.angleDelta.y); if (n) root.shift(n > 0 ? -1 : 1) } }
  WheelSteps { id: notches }
}
