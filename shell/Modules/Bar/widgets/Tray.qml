import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.SystemTray
import qs.Commons
import qs.Components
import qs.Services
import ".."

// System tray (StatusNotifierItem apps: Steam, Discord, …). Icons you hide (or
// that call themselves idle) wait behind the chevron at the end.
GridLayout {
  id: root

  property var bar: null
  readonly property bool vertical: bar ? bar.vertical : false
  readonly property var hiddenKeys: (Config.bar.tray || {}).hidden || []
  // Alphabetical, so icons don't swap places whenever apps (re)register.
  readonly property var items: SystemTray.items.values.slice().sort((a, b) => keyOf(a).toLowerCase().localeCompare(keyOf(b).toLowerCase()))
  readonly property var shownItems: items.filter(i => !isHidden(i))
  readonly property var overflowItems: items.filter(i => isHidden(i))
  readonly property bool shown: items.length > 0

  // A stable name for an item. Wine apps get a new id per run, so use their title.
  function keyOf(item) {
    return item.id && !item.id.startsWith("wine-") ? item.id : (item.title || item.id)
  }
  function isHidden(item) {
    return hiddenKeys.indexOf(keyOf(item)) >= 0 || item.status === Status.Passive
  }
  function setHidden(item, hide) {
    const key = keyOf(item)
    const next = hiddenKeys.filter(k => k !== key).concat(hide ? [key] : [])
    Settings.set("bar.tray.hidden", next)
  }

  // The menu of an icon in the hidden-icons popup ("Show in the bar" is its last entry):
  // opens from the chevron once that popup has closed.
  function openHiddenMenu(item) {
    overflow.visible = false
    hiddenMenu.item = item
    Qt.callLater(hiddenMenu.open)
  }

  flow: vertical ? GridLayout.LeftToRight : GridLayout.TopToBottom
  columns: vertical ? 1 : -1
  rows: vertical ? -1 : 1
  rowSpacing: 2
  columnSpacing: 2

  Repeater {
    model: ScriptModel { values: root.shownItems }
    TrayIcon {
      required property SystemTrayItem modelData
      item: modelData
      tray: root
      bar: root.bar
    }
  }

  // Hidden and idle icons.
  IconButton {
    id: more
    visible: root.overflowItems.length > 0
    implicitWidth: 22; implicitHeight: (bar ? bar.inner : 28)
    radius: Theme.radius
    icon: ({ top: "󰅀", bottom: "󰅃", left: "󰅂", right: "󰅁" })[root.bar ? root.bar.position : "top"]
    iconSize: Theme.fontMd
    iconColor: Theme.foregroundDim
    active: overflow.visible
    onClicked: overflow.visible = !overflow.visible
    BarTooltip { bar: root.bar; active: !overflow.visible && !hiddenMenu.visible; title: root.overflowItems.length + " hidden icons" }

    TrayMenu {
      id: hiddenMenu
      bar: root.bar
      target: more
      hidden: true
      onToggleHidden: if (item) root.setHidden(item, false)
    }

    BarMenu {
      id: overflow
      bar: root.bar
      target: more
      visible: false
      implicitWidth: box.width
      implicitHeight: box.height
      onDismissed: visible = false

      Rectangle {
        id: box
        width: grid.implicitWidth + 12
        height: grid.implicitHeight + 12
        radius: Theme.radius
        color: Theme.surfaceStrong
        border.width: 1
        border.color: Theme.border
        Grid {
          id: grid
          anchors.centerIn: parent
          columns: Math.min(6, Math.max(1, root.overflowItems.length))
          spacing: 2
          Repeater {
            model: overflow.visible ? root.overflowItems : []
            TrayIcon {
              required property SystemTrayItem modelData
              item: modelData
              tray: root
              bar: root.bar
              hiddenHere: true
            }
          }
        }
      }
    }
  }

  // Divider before the next module.
  Rectangle {
    Layout.alignment: Qt.AlignCenter
    Layout.leftMargin: root.vertical ? 0 : 4
    Layout.rightMargin: root.vertical ? 0 : 4
    Layout.topMargin: root.vertical ? 4 : 0
    Layout.bottomMargin: root.vertical ? 4 : 0
    implicitWidth: root.vertical ? 16 : 1
    implicitHeight: root.vertical ? 1 : 16
    color: Theme.border
  }
}
