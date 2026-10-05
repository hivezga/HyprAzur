import QtQuick
import QtQuick.Layouts
import qs.Commons

// A titled, rounded group of rows (macOS "inset grouped" list).
ColumnLayout {
  id: root

  property string title: ""
  property string footer: ""
  default property alias rows: body.data
  // Optional control shown at the right of the title (e.g. a filter).
  property alias headerExtra: extra.data

  Layout.fillWidth: true
  spacing: 6

  RowLayout {
    visible: root.title !== "" || extra.children.length > 0
    Layout.fillWidth: true
    Layout.leftMargin: 4
    Text {
      Layout.fillWidth: true
      text: root.title
      color: Theme.foreground
      font.family: Theme.fontFamilyUi
      font.pixelSize: Theme.fontSm + 2
      font.weight: Font.DemiBold
    }
    Row { id: extra; spacing: 6 }
  }

  Rectangle {
    Layout.fillWidth: true
    implicitHeight: body.implicitHeight
    radius: Theme.radius + 2
    color: Theme.alpha(Theme.foreground, 0.045)
    border.width: 1
    border.color: Theme.border
    clip: true

    ColumnLayout {
      id: body
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      spacing: 0
    }
  }

  Text {
    visible: root.footer !== ""
    Layout.fillWidth: true
    Layout.leftMargin: 4
    Layout.rightMargin: 4
    text: root.footer
    wrapMode: Text.Wrap
    color: Theme.foregroundDim
    font.family: Theme.fontFamilyUi
    font.pixelSize: Theme.fontXs + 1
    textFormat: Text.StyledText
    linkColor: Theme.accent
    onLinkActivated: link => Qt.openUrlExternally(link)
    HoverHandler { cursorShape: parent.hoveredLink ? Qt.PointingHandCursor : Qt.ArrowCursor }
  }
}
