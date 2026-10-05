import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// Wallpapers that come with the current theme, plus your own folder.
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  property var files: []
  property string current: ""

  function refresh() {
    listProc.running = true
    currentProc.running = true
  }

  Component.onCompleted: refresh()

  Process {
    id: listProc
    command: [Paths.cli, "bg", "list"]
    stdout: StdioCollector { onStreamFinished: page.files = text.split("\n").filter(l => l) }
  }
  Process {
    id: currentProc
    command: ["readlink", "-f", Paths.background]
    stdout: StdioCollector { onStreamFinished: page.current = text.trim() }
  }

  SettingsGroup {
    title: "Wallpaper"
    footer: "Each theme brings its own wallpapers. Put more in ~/.config/hyprazur/backgrounds and they show up for every theme."

    Item {
      readonly property bool isRow: true
      Layout.fillWidth: true
      implicitHeight: grid.implicitHeight + 24

      GridLayout {
        id: grid
        anchors.fill: parent
        anchors.margins: 12
        columns: Math.max(3, Math.floor(width / 220))
        columnSpacing: 12
        rowSpacing: 12

        Repeater {
          model: page.files

          Rectangle {
            id: tile
            required property string modelData
            readonly property bool selected: modelData === page.current
            Layout.preferredWidth: (grid.width - (grid.columns - 1) * grid.columnSpacing) / grid.columns
            Layout.preferredHeight: Layout.preferredWidth * 0.6
            radius: Theme.radius
            color: Theme.surfaceRaised
            clip: true
            border.width: selected ? 3 : 1
            border.color: selected ? Theme.accent : tileMouse.containsMouse ? Theme.borderStrong : Theme.border

            Image {
              anchors.fill: parent
              anchors.margins: tile.selected ? 3 : 1
              source: "file://" + tile.modelData
              fillMode: Image.PreserveAspectCrop
              sourceSize: Qt.size(440, 264)
              asynchronous: true
            }
            Rectangle {
              visible: tile.selected
              anchors.top: parent.top
              anchors.right: parent.right
              anchors.margins: 8
              width: 22
              height: 22
              radius: 11
              color: Theme.accent
              Glyph { anchors.centerIn: parent; text: "󰄬"; size: 13; color: Theme.onAccent }
            }
            MouseArea {
              id: tileMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                page.current = tile.modelData
                Cli.hyprazur(["bg", "set", tile.modelData])
              }
            }
          }
        }
      }
    }
  }

  SettingsGroup {
    ButtonRow {
      title: "Next wallpaper"
      subtitle: "Cycle through this theme's wallpapers"
      buttonText: "Next"
      buttonIcon: "󰒭"
      onPressed: { Cli.hyprazur(["bg", "next"]); refreshTimer.restart() }
    }
    ButtonRow {
      title: "Your wallpapers"
      subtitle: "~/.config/hyprazur/backgrounds"
      buttonText: "Open folder"
      buttonIcon: "󰉋"
      onPressed: Cli.sh(`mkdir -p "${Paths.config}/backgrounds" && xdg-open "${Paths.config}/backgrounds"`)
    }
  }

  Timer { id: refreshTimer; interval: 400; onTriggered: page.refresh() }
}
