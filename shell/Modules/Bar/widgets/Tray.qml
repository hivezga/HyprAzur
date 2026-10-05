import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.SystemTray
import Quickshell.Widgets
import qs.Commons
import qs.Components

// System tray (StatusNotifierItem): left click activates, right click opens the app's menu.
RowLayout {
  id: root
  required property var barWindow
  spacing: 2
  visible: SystemTray.items.values.length > 0

  Repeater {
    model: SystemTray.items

    HoverButton {
      id: button
      required property SystemTrayItem modelData
      implicitWidth: 28
      implicitHeight: 28

      onClicked: m => {
        if (m.button === Qt.MiddleButton) modelData.secondaryActivate()
        else if (modelData.onlyMenu && modelData.hasMenu) openMenu()
        else modelData.activate()
      }
      onRightClicked: if (modelData.hasMenu) openMenu()
      onScrolled: d => modelData.scroll(d, false)

      function openMenu() {
        const pos = button.mapToItem(null, 0, button.height + 6)
        modelData.display(root.barWindow, pos.x, pos.y)
      }

      IconImage {
        anchors.centerIn: parent
        implicitSize: 16
        source: button.modelData.icon
      }
    }
  }

  Rectangle {
    Layout.leftMargin: 4
    Layout.rightMargin: 4
    implicitWidth: 1
    implicitHeight: 16
    color: Theme.border
  }
}
