import QtQuick
import QtQuick.Layouts
import qs.Commons

// Read-only "label ...... value" row.
SettingsRow {
  id: row
  property string value: ""
  property bool mono: false
  resettable: false

  Text {
    textFormat: Text.PlainText
    text: row.value
    color: Theme.foregroundDim
    elide: Text.ElideMiddle
    horizontalAlignment: Text.AlignRight
    Layout.maximumWidth: 380
    font.family: row.mono ? Theme.fontFamily : Theme.fontFamilyUi
    font.pixelSize: Theme.fontSm + 1
  }
}
