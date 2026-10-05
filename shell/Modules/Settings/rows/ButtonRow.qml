import QtQuick
import qs.Components

// A row whose control is a button.
SettingsRow {
  id: row
  property string buttonText: ""
  property string buttonIcon: ""
  property bool primary: false
  property bool destructive: false
  signal pressed()
  resettable: false

  PushButton {
    text: row.buttonText
    icon: row.buttonIcon
    primary: row.primary
    destructive: row.destructive
    onClicked: row.pressed()
  }
}
