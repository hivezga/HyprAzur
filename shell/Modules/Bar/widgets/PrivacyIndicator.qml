import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Components
import qs.Services
import ".."

// Lights up while apps use the microphone (orange), camera (green) or share the
// screen (blue). Hover to see which apps; click for the sound panel.
HoverButton {
  id: root
  property var bar: null
  readonly property bool vertical: bar ? bar.vertical : false
  // The island shows the microphone itself, unless the bar should.
  readonly property bool mic: Privacy.mic && !Island.shows("microphone", bar ? bar.monitorName : "")
  readonly property bool shown: mic || Privacy.camera || Privacy.sharing

  implicitWidth: vertical ? 26 : grid.implicitWidth + 14
  implicitHeight: vertical ? grid.implicitHeight + 12 : (bar ? bar.inner : 28) - 4
  radius: Math.min(width, height) / 2
  color: Theme.alpha(mic ? Theme.orange : Privacy.camera ? Theme.green : Theme.blue, 0.18)
  onClicked: ShellState.togglePanel("audio")

  Component.onCompleted: Privacy.users++
  Component.onDestruction: Privacy.users--

  GridLayout {
    id: grid
    anchors.centerIn: parent
    flow: root.vertical ? GridLayout.LeftToRight : GridLayout.TopToBottom
    columns: root.vertical ? 1 : -1
    rows: root.vertical ? -1 : 1
    columnSpacing: 6
    rowSpacing: 4
    Glyph { visible: root.mic; text: "󰍬"; size: Theme.fontMd; color: Theme.orange }
    Glyph { visible: Privacy.camera; text: "󰄀"; size: Theme.fontMd; color: Theme.green }
    Glyph { visible: Privacy.sharing; text: "󰹑"; size: Theme.fontMd; color: Theme.blue }
  }

  BarTooltip {
    bar: root.bar
    title: "In use"
    text: [
      root.mic ? "<b>Microphone:</b> " + Markup.plain(Privacy.micApps.join(", ")) : "",
      Privacy.camera ? "<b>Camera:</b> " + Markup.plain(Privacy.cameraApps.join(", ")) : "",
      Privacy.sharing ? "<b>Screen sharing:</b> " + Markup.plain(Privacy.shareApps.join(", ") || "an app") : ""
    ].filter(s => s).join("<br>")
  }
}
