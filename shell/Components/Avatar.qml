import QtQuick
import qs.Commons
import qs.Services

// Your account picture in a circle, or your initials when there's none.
Item {
  id: root
  property real size: 64
  implicitWidth: size
  implicitHeight: size

  Rectangle {
    anchors.fill: parent
    radius: width / 2
    visible: image.status !== Image.Ready
    color: Theme.accent
    Text {
      textFormat: Text.PlainText
      anchors.centerIn: parent
      text: Account.initials
      color: Theme.onAccent
      font.family: Theme.fontFamilyUi
      font.pixelSize: root.size * 0.4
      font.weight: Font.Bold
    }
  }
  // ~/.face is saved already cut into a circle (Settings > Your Account).
  Image {
    id: image
    anchors.fill: parent
    source: Account.picture
    sourceSize.width: root.size * 2
    sourceSize.height: root.size * 2
    fillMode: Image.PreserveAspectCrop
    smooth: true
    cache: false
  }
}
