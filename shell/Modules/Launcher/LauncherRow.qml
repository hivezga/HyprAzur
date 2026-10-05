import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.Commons
import qs.Components

// One row in the launcher list: icon / app image / emoji, title, subtitle.
HoverButton {
  id: row

  required property var modelData
  required property int index
  property bool selected: false

  implicitHeight: modelData.subtitle ? 52 : 44
  radius: Theme.radius
  active: selected
  activeColor: modelData.danger ? Theme.alpha(Theme.red, 0.2) : Theme.alpha(Theme.accent, 0.16)

  // Accent bar on the selected row.
  Rectangle {
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter
    width: 3
    height: row.selected ? parent.height - 18 : 0
    radius: 2
    color: row.modelData.danger ? Theme.red : Theme.accent
    Behavior on height { NumberAnimation { duration: Theme.animFast } }
  }

  RowLayout {
    anchors.fill: parent
    anchors.leftMargin: 14
    anchors.rightMargin: 14
    spacing: 14

    Item {
      Layout.preferredWidth: 30
      Layout.preferredHeight: 30

      IconImage {
        anchors.fill: parent
        visible: !!row.modelData.image
        // Plain paths need file:// (icon-theme URLs from Apps.icon already have a scheme).
        source: !row.modelData.image ? "" : row.modelData.image.startsWith("/") ? "file://" + row.modelData.image : row.modelData.image
        asynchronous: true
      }
      Glyph {
        anchors.centerIn: parent
        visible: !row.modelData.image && !row.modelData.emoji
        text: row.modelData.icon || ""
        size: 20
        color: row.modelData.danger ? Theme.red : row.selected ? Theme.accent : Theme.foregroundDim
      }
      Text {
        anchors.centerIn: parent
        visible: !!row.modelData.emoji
        text: row.modelData.emoji || ""
        font.family: "Noto Color Emoji"
        font.pixelSize: 22
      }
    }

    ColumnLayout {
      Layout.fillWidth: true
      spacing: 1
      StyledText {
        Layout.fillWidth: true
        text: row.modelData.title
        font.weight: row.selected ? Font.DemiBold : Font.Normal
        color: row.modelData.danger ? Theme.red : Theme.foreground
        textFormat: Text.PlainText
        maximumLineCount: 1
      }
      StyledText {
        Layout.fillWidth: true
        visible: !!row.modelData.subtitle
        text: row.modelData.subtitle || ""
        font.pixelSize: Theme.fontSm
        color: Theme.foregroundDim
        textFormat: Text.PlainText
        maximumLineCount: 1
      }
    }

    Glyph {
      visible: !!row.modelData.to
      text: "󰅂"
      size: Theme.fontMd
      color: Theme.foregroundDim
    }
  }
}
