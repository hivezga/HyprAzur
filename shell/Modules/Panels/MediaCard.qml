import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.Commons
import qs.Components
import qs.Services

// Now playing: cover art, title and artist, controls and a seekable progress bar.
Rectangle {
  id: card
  visible: Media.active && Media.title !== ""
  Layout.fillWidth: true
  implicitHeight: col.implicitHeight + 24
  radius: Theme.radius + 4
  color: Theme.alpha(Theme.foreground, 0.065)
  clip: true

  Component.onCompleted: Media.progressUsers++
  Component.onDestruction: Media.progressUsers--

  function time(s) {
    s = Math.max(0, Math.floor(s || 0))
    return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0")
  }

  // The cover, blurred and faint, behind everything.
  Image {
    anchors.fill: parent
    source: Media.art
    fillMode: Image.PreserveAspectCrop
    opacity: 0.12
    asynchronous: true
    sourceSize.width: 64
    smooth: true
  }

  ColumnLayout {
    id: col
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.margins: 12
    spacing: 10

    RowLayout {
      spacing: 12
      ClippingRectangle {
        implicitWidth: 64
        implicitHeight: 64
        radius: Theme.radius
        color: Theme.alpha(Theme.foreground, 0.08)
        Image {
          anchors.fill: parent
          source: Media.art
          fillMode: Image.PreserveAspectCrop
          asynchronous: true
          sourceSize.width: 128
        }
        Glyph { anchors.centerIn: parent; visible: !Media.art; text: "󰝚"; size: 26; color: Theme.foregroundDim }
      }
      ColumnLayout {
        Layout.fillWidth: true
        spacing: 2
        StyledText { Layout.fillWidth: true; text: Media.title; font.weight: Font.DemiBold; font.pixelSize: Theme.fontMd }
        StyledText { Layout.fillWidth: true; visible: Media.artist !== ""; text: Media.artist; color: Theme.foregroundDim; font.pixelSize: Theme.fontSm }
        StyledText { Layout.fillWidth: true; text: Media.player ? Media.player.identity : ""; color: Theme.textMuted; font.pixelSize: Theme.fontXs }
      }
    }

    // Progress (click to seek).
    ColumnLayout {
      visible: Media.length > 0
      Layout.fillWidth: true
      spacing: 2
      StyledSlider {
        Layout.fillWidth: true
        implicitHeight: 16
        value: Media.length > 0 ? Media.position / Media.length : 0
        fill: Theme.accent
        onMoved: v => Media.seek(v * Media.length)
      }
      RowLayout {
        Layout.fillWidth: true
        StyledText { text: card.time(Media.position); font.pixelSize: Theme.fontXs; color: Theme.foregroundDim }
        Item { Layout.fillWidth: true }
        StyledText { text: card.time(Media.length); font.pixelSize: Theme.fontXs; color: Theme.foregroundDim }
      }
    }

    RowLayout {
      Layout.alignment: Qt.AlignHCenter
      spacing: 14
      IconButton { icon: "󰒮"; iconSize: Theme.fontLg; implicitWidth: 38; implicitHeight: 38; enabled: !!Media.player && Media.player.canGoPrevious; opacity: enabled ? 1 : 0.4; onClicked: Media.previous() }
      IconButton {
        icon: Media.playing ? "󰏤" : "󰐊"
        iconSize: Theme.fontXl
        iconColor: Theme.onAccent
        color: Theme.accent
        implicitWidth: 48
        implicitHeight: 48
        onClicked: Media.toggle()
      }
      IconButton { icon: "󰒭"; iconSize: Theme.fontLg; implicitWidth: 38; implicitHeight: 38; enabled: !!Media.player && Media.player.canGoNext; opacity: enabled ? 1 : 0.4; onClicked: Media.next() }
    }
  }
}
