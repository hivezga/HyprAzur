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

  readonly property bool hasThumb: !!modelData.thumb
  implicitHeight: hasThumb ? 76 : modelData.subtitle ? 52 : 44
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
      Layout.preferredWidth: row.hasThumb ? 104 : 30
      Layout.preferredHeight: row.hasThumb ? 60 : 30

      // A picture from the clipboard history.
      ClippingRectangle {
        anchors.fill: parent
        visible: row.hasThumb && thumb.status === Image.Ready
        radius: Theme.radiusSm
        color: Theme.surfaceRaised
        Image {
          id: thumb
          anchors.fill: parent
          source: row.hasThumb ? "file://" + row.modelData.thumb : ""
          fillMode: Image.PreserveAspectCrop
          sourceSize.width: 208
          asynchronous: true
          cache: false
        }
      }

      IconImage {
        anchors.fill: parent
        visible: !!row.modelData.image
        // Plain paths need file:// (icon-theme URLs from Apps.icon already have a scheme).
        source: !row.modelData.image ? "" : row.modelData.image.startsWith("/") ? "file://" + row.modelData.image : row.modelData.image
        asynchronous: true
      }
      Glyph {
        anchors.centerIn: parent
        visible: !row.modelData.image && !row.modelData.emoji && !(row.hasThumb && thumb.status === Image.Ready)
        text: row.modelData.icon || ""
        size: 20
        color: row.modelData.danger ? Theme.red : row.selected ? Theme.accent : Theme.foregroundDim
      }
      Text {
        textFormat: Text.PlainText
        anchors.centerIn: parent
        visible: !!row.modelData.emoji
        text: row.modelData.emoji || ""
        font.family: "Noto Color Emoji"
        font.pixelSize: Theme.fontXl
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

    // The one in use (audio devices).
    Glyph {
      visible: !!row.modelData.current
      text: "󰄬"
      size: Theme.fontMd
      color: Theme.accent
    }

    Glyph {
      visible: !!row.modelData.to
      text: "󰅂"
      size: Theme.fontMd
      color: Theme.foregroundDim
    }
  }
}
