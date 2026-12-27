import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import Quickshell.Widgets
import qs.Commons
import qs.Components
import ".."

// One tray icon. Left click: the app's main action (or its menu, for menu-only
// apps). Middle click: its secondary action. Right click: its menu. Scroll: passed on.
HoverButton {
  id: root

  property SystemTrayItem item: null
  property var tray: null
  property var bar: null
  property bool hiddenHere: false     // shown in the overflow popup

  implicitWidth: (bar ? bar.inner : 28)
  implicitHeight: (bar ? bar.inner : 28)

  // An icon in the hidden-icons popup can't open a menu of its own: the menu takes the
  // focus grab, which closes that popup and this icon (and its menu) with it. The tray
  // opens it instead.
  function openMenu() {
    if (hiddenHere && tray) tray.openHiddenMenu(item)
    else menu.open()
  }

  onClicked: m => {
    if (m.button === Qt.MiddleButton) item.secondaryActivate()
    else if (item.onlyMenu && item.hasMenu) openMenu()
    else item.activate()
  }
  onRightClicked: openMenu()
  onScrolled: d => item.scroll(d, false)

  IconImage {
    id: image
    anchors.centerIn: parent
    implicitSize: 16
    source: root.item ? root.item.icon : ""
    visible: status !== Image.Error && source != ""
  }
  // Fallback when the app's icon can't be loaded: its first letter.
  Text {
    textFormat: Text.PlainText
    anchors.centerIn: parent
    visible: !image.visible
    text: root.item ? (root.item.title || root.item.id || "?").charAt(0).toUpperCase() : ""
    color: Theme.foregroundDim
    font.family: Theme.fontFamilyUi
    font.pixelSize: Theme.fontSm
    font.weight: Font.Bold
  }
  // Wants attention (e.g. a new message).
  Rectangle {
    visible: root.item && root.item.status === Status.NeedsAttention
    width: 6; height: 6; radius: 3
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.margins: 4
    color: Theme.orange
  }

  BarTooltip {
    bar: root.bar
    active: !menu.visible
    title: root.item ? (root.item.tooltipTitle || root.item.title || root.item.id) : ""
    text: root.item ? Markup.clean(root.item.tooltipDescription, false) : ""
  }

  TrayMenu {
    id: menu
    bar: root.bar
    target: root
    item: root.item
    hidden: root.hiddenHere
    onToggleHidden: root.tray.setHidden(root.item, !root.hiddenHere)
  }
}
