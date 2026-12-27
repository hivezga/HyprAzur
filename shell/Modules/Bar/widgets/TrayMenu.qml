import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.SystemTray
import Quickshell.Widgets
import qs.Commons
import qs.Components
import ".."

// A tray app's menu, drawn by the shell in the theme's colors. Submenus open in
// place (with a Back row); the last entry hides or shows the icon in the bar.
BarMenu {
  id: popup

  property SystemTrayItem item: null
  property bool hidden: false
  signal toggleHidden()

  // Menus we've stepped into; the last one is shown.
  property var stack: []
  readonly property var current: stack.length ? stack[stack.length - 1] : (item && item.hasMenu ? item.menu : null)

  function open() { stack = []; visible = true }
  function close() { visible = false; stack = [] }

  implicitWidth: box.width
  implicitHeight: box.height

  // Only while open: binding a menu makes the app send its whole layout.
  // The top menu stays bound while a submenu is shown — releasing it would
  // also drop the submenu's entries.
  QsMenuOpener { id: rootOpener; menu: popup.visible && popup.item && popup.item.hasMenu ? popup.item.menu : null }
  QsMenuOpener { id: subOpener; menu: popup.visible && popup.stack.length ? popup.stack[popup.stack.length - 1] : null }
  readonly property var opener: stack.length ? subOpener : rootOpener

  onDismissed: close()

  Rectangle {
    id: box
    width: Math.max(220, Math.min(380, list.implicitWidth + 12))
    height: list.implicitHeight + 12
    radius: Theme.radius
    color: Theme.surfaceStrong
    border.width: 1
    border.color: Theme.border
    focus: true
    Keys.onEscapePressed: popup.close()

    ColumnLayout {
      id: list
      x: 6
      y: 6
      width: box.width - 12
      spacing: 1

      // Back to the parent menu.
      MenuRow {
        visible: popup.stack.length > 0
        glyph: "󰅁"
        label: "Back"
        dim: true
        onActivated: popup.stack = popup.stack.slice(0, -1)
      }
      Rectangle { visible: popup.stack.length > 0; Layout.fillWidth: true; Layout.margins: 4; implicitHeight: 1; color: Theme.border }

      Repeater {
        model: popup.opener.children ? popup.opener.children.values : []
        Item {
          id: entryItem
          required property var modelData
          Layout.fillWidth: true
          implicitWidth: modelData.isSeparator ? 0 : row.implicitWidth
          implicitHeight: modelData.isSeparator ? 9 : row.implicitHeight

          Rectangle {
            visible: entryItem.modelData.isSeparator
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: 4
            height: 1
            color: Theme.border
          }
          MenuRow {
            id: row
            visible: !entryItem.modelData.isSeparator
            width: parent.width
            entry: entryItem.modelData
            onActivated: {
              if (entryItem.modelData.hasChildren) popup.stack = popup.stack.concat([entryItem.modelData])
              else { entryItem.modelData.triggered(); popup.close() }
            }
          }
        }
      }

      Rectangle { visible: popup.stack.length === 0 && !!rootOpener.children && rootOpener.children.values.length > 0; Layout.fillWidth: true; Layout.margins: 4; implicitHeight: 1; color: Theme.border }
      MenuRow {
        visible: popup.stack.length === 0
        glyph: popup.hidden ? "󰈈" : "󰈉"
        label: popup.hidden ? "Show in the bar" : "Hide this icon"
        dim: true
        onActivated: { popup.toggleHidden(); popup.close() }
      }
    }
  }

  // One clickable menu line: [check/radio | icon] text ........ [›]
  component MenuRow: Rectangle {
    id: mrow
    property var entry: null
    property string glyph: ""
    property string label: entry ? entry.text.replace(/_(?=\w)/g, "") : ""
    property bool dim: false
    readonly property bool enabledEntry: !entry || entry.enabled
    readonly property bool checkable: entry && entry.buttonType !== QsMenuButtonType.None
    signal activated()

    Layout.fillWidth: true
    implicitHeight: 30
    implicitWidth: rowLayout.implicitWidth + 20
    radius: Theme.radiusSm
    color: mouse.containsMouse && enabledEntry ? Theme.alpha(Theme.accent, 0.2) : "transparent"
    opacity: enabledEntry ? 1 : 0.45

    RowLayout {
      id: rowLayout
      anchors.fill: parent
      anchors.leftMargin: 8
      anchors.rightMargin: 8
      spacing: 8

      Item {
        implicitWidth: 16
        implicitHeight: 16
        Glyph {
          anchors.centerIn: parent
          visible: mrow.checkable || mrow.glyph !== ""
          text: mrow.glyph !== "" ? mrow.glyph
              : !mrow.checkable ? ""
              : mrow.entry.buttonType === QsMenuButtonType.RadioButton ? (mrow.entry.checkState === Qt.Checked ? "󰐾" : "󰄰")
              : (mrow.entry.checkState === Qt.Checked ? "󰄲" : "󰄱")
          size: Theme.fontMd
          color: mrow.checkable && mrow.entry.checkState === Qt.Checked ? Theme.accent : Theme.foregroundDim
        }
        IconImage {
          anchors.centerIn: parent
          visible: !mrow.checkable && mrow.glyph === "" && !!mrow.entry && mrow.entry.icon !== ""
          implicitSize: 16
          source: mrow.entry ? mrow.entry.icon : ""
        }
      }
      Text {
        textFormat: Text.PlainText
        Layout.fillWidth: true
        text: mrow.label
        elide: Text.ElideRight
        color: mrow.dim ? Theme.foregroundDim : Theme.foreground
        font.family: Theme.fontFamilyUi
        font.pixelSize: Theme.fontSm + 1
      }
      Glyph {
        visible: !!mrow.entry && mrow.entry.hasChildren
        text: "󰅂"
        size: Theme.fontSm
        color: Theme.foregroundDim
      }
    }

    MouseArea {
      id: mouse
      anchors.fill: parent
      hoverEnabled: true
      enabled: mrow.enabledEntry
      cursorShape: Qt.PointingHandCursor
      onClicked: mrow.activated()
    }
  }
}
