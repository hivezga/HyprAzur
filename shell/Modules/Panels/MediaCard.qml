import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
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

  // A readable version of the cover's color, for the tint and the controls.
  readonly property color tint: Media.artColor.a > 0 ? Theme.readable(Media.artColor, Theme.background, 3) : Theme.accent

  // The cover, blurred, behind everything, washed with its own color.
  Image {
    id: backdrop
    anchors.fill: parent
    source: Media.art
    fillMode: Image.PreserveAspectCrop
    asynchronous: true
    sourceSize.width: 160
    visible: false
  }
  MultiEffect {
    anchors.fill: parent
    source: backdrop
    visible: Media.art !== ""
    blurEnabled: true
    blur: 1
    blurMax: 48
    opacity: 0.22
    saturation: 0.2
  }
  Rectangle { anchors.fill: parent; color: Theme.alpha(card.tint, 0.08); radius: card.radius }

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
        StyledText { Layout.fillWidth: true; visible: Media.players.length < 2; text: Media.player ? Media.player.identity : ""; color: Theme.textMuted; font.pixelSize: Theme.fontXs }
        // More than one player (a browser tab and Spotify…): pick which one this controls.
        Flow {
          Layout.fillWidth: true
          visible: Media.players.length > 1
          spacing: 4
          Repeater {
            model: Media.players
            HoverButton {
              required property var modelData
              readonly property bool current: modelData === Media.player
              implicitWidth: chip.implicitWidth + 14
              implicitHeight: 20
              radius: 10
              color: current ? Theme.alpha(card.tint, 0.25) : Theme.alpha(Theme.foreground, 0.06)
              onClicked: Media.pick(modelData)
              StyledText {
                id: chip
                anchors.centerIn: parent
                text: (modelData.isPlaying ? "󰐊 " : "") + (modelData.identity || "Player")
                font.pixelSize: Theme.fontXs
                color: current ? Theme.foreground : Theme.foregroundDim
              }
            }
          }
        }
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
        fill: card.tint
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
        iconColor: Theme.onColor(card.tint)
        color: card.tint
        implicitWidth: 48
        implicitHeight: 48
        onClicked: Media.toggle()
      }
      IconButton { icon: "󰒭"; iconSize: Theme.fontLg; implicitWidth: 38; implicitHeight: 38; enabled: !!Media.player && Media.player.canGoNext; opacity: enabled ? 1 : 0.4; onClicked: Media.next() }
    }
  }
}
