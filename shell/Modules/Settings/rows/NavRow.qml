import QtQuick
import qs.Commons
import qs.Components

// Opens another page or a sub-page: [chip] title ......... value  ›
SettingsRow {
  id: row
  property string value: ""
  resettable: false
  clickable: true

  Text {
    textFormat: Text.PlainText
    visible: row.value !== ""
    text: row.value
    color: Theme.foregroundDim
    font.family: Theme.fontFamilyUi
    font.pixelSize: Theme.fontSm + 1
  }
  Glyph { text: "󰅂"; size: Theme.fontMd; color: Theme.foregroundDim }
}
