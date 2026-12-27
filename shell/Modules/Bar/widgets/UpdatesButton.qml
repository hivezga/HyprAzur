import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Components
import qs.Services
import ".."

// Pending updates (only when there are some); click for Software & Updates.
HoverButton {
  id: root
  property var bar: null
  readonly property bool vertical: bar ? bar.vertical : false
  readonly property bool shown: Updates.count > 0

  implicitWidth: vertical ? (bar ? bar.inner : 28) + 2 : grid.implicitWidth + 14
  implicitHeight: vertical ? grid.implicitHeight + 10 : (bar ? bar.inner : 28)
  onClicked: ShellState.openSettings("software")

  Component.onCompleted: Updates.users++
  Component.onDestruction: Updates.users--

  GridLayout {
    id: grid
    anchors.centerIn: parent
    flow: root.vertical ? GridLayout.LeftToRight : GridLayout.TopToBottom
    columns: root.vertical ? 1 : -1
    rows: root.vertical ? -1 : 1
    columnSpacing: 4
    rowSpacing: 0
    Glyph { Layout.alignment: Qt.AlignHCenter; text: "󰚰"; size: Theme.fontMd; color: Theme.cyan }
    StyledText { Layout.alignment: Qt.AlignHCenter; text: Updates.count; font.pixelSize: Theme.fontXs + 1; font.weight: Font.DemiBold }
  }
  BarTooltip {
    bar: root.bar
    title: Updates.count + " updates available" + (Updates.aur ? ` (${Updates.aur} from the AUR)` : "")
    text: Updates.items.slice(0, 12).map(u => Markup.plain(u.name)).join(", ") + (Updates.items.length > 12 ? " …" : "")
  }
}
