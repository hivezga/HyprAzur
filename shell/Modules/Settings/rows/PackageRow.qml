import QtQuick
import QtQuick.Layouts
import qs.Commons

// A package in a list: name · detail (versions) on the first line, its description below, a badge on the right.
SettingsRow {
  id: row
  property string name: ""
  property string detail: ""
  property string description: ""
  property string badge: ""
  property color badgeTint: Theme.blue

  title: name + (detail ? "    " + detail : "")
  subtitle: description
  resettable: false
  implicitHeight: description ? 46 : 36

  Rectangle {
    visible: row.badge !== ""
    implicitWidth: badgeText.implicitWidth + 12
    implicitHeight: 18
    radius: 9
    color: Theme.alpha(row.badgeTint, 0.2)
    Text {
      textFormat: Text.PlainText
      id: badgeText
      anchors.centerIn: parent
      text: row.badge
      color: row.badgeTint
      font.family: Theme.fontFamilyUi
      font.pixelSize: Theme.fontXs
    }
  }
}
