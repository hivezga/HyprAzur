import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Layouts
import qs.Commons

// Pop-up button. options: [{ value, label, sublabel?, font? }]; emits activated(value).
// The list opens inside the window (no extra surface), with a filter for long lists.
Rectangle {
  id: root

  property var options: []
  property var value
  property string placeholder: "Choose…"
  property bool searchable: options.length > 12
  property int popupWidth: 240
  signal activated(var value)

  readonly property var currentOption: options.find(o => o.value === value)
  property string filter: ""
  readonly property var shown: filter ? options.filter(o => String(o.label).toLowerCase().includes(filter.toLowerCase())) : options

  function openPopup() { filterField.text = ""; root.filter = ""; popup.open() }
  // Up/Down pick the previous/next option without opening the list.
  function step(d) {
    const i = options.findIndex(o => o.value === value)
    const n = Math.max(0, Math.min(options.length - 1, i + d))
    if (options[n] && n !== i) activated(options[n].value)
  }

  activeFocusOnTab: enabled && visible
  Keys.onSpacePressed: openPopup()
  Keys.onReturnPressed: openPopup()
  Keys.onEnterPressed: openPopup()
  Keys.onUpPressed: step(-1)
  Keys.onDownPressed: step(1)
  Accessible.role: Accessible.ComboBox
  Accessible.name: label.text
  Accessible.focusable: true
  Accessible.onPressAction: openPopup()

  implicitHeight: 28
  implicitWidth: Math.min(260, Math.max(130, label.implicitWidth + 44))
  radius: Theme.radiusSm + 2
  color: mouse.pressed || popup.visible ? Theme.surfacePressed : mouse.containsMouse ? Theme.alpha(Theme.foreground, 0.12) : Theme.alpha(Theme.foreground, 0.07)
  Behavior on color { ColorAnimation { duration: Theme.animFast } }

  Text {
    textFormat: Text.PlainText
    id: label
    anchors.left: parent.left
    anchors.leftMargin: 10
    anchors.right: chevron.left
    anchors.rightMargin: 6
    anchors.verticalCenter: parent.verticalCenter
    text: root.currentOption ? root.currentOption.label : (root.value !== undefined && root.value !== null && root.value !== "" ? String(root.value) : root.placeholder)
    color: Theme.foreground
    elide: Text.ElideRight
    font.family: root.currentOption && root.currentOption.font ? root.currentOption.font : Theme.fontFamilyUi
    font.pixelSize: Theme.fontSm + 1
  }

  Glyph {
    id: chevron
    anchors.right: parent.right
    anchors.rightMargin: 8
    anchors.verticalCenter: parent.verticalCenter
    text: "󰘖"
    size: Theme.fontSm
    color: Theme.foregroundDim
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: root.openPopup()
  }

  C.Popup {
    id: popup
    y: root.height + 4
    x: Math.min(0, root.width - width)
    width: Math.max(root.width, root.popupWidth)
    height: Math.min(content.implicitHeight + 12, 360)
    padding: 6
    margins: 8
    focus: true
    closePolicy: C.Popup.CloseOnEscape | C.Popup.CloseOnPressOutside
    onOpened: {
      if (root.searchable) filterField.input.forceActiveFocus()
      list.positionViewAtIndex(Math.max(0, root.shown.findIndex(o => o.value === root.value)), ListView.Center)
    }

    background: Rectangle {
      color: Theme.mix(Theme.backgroundLight, Theme.background, 0.35)
      radius: Theme.radius
      border.width: 1
      border.color: Theme.border
    }

    enter: Transition {
      NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.animFast }
      NumberAnimation { property: "scale"; from: 0.97; to: 1; duration: Theme.animFast; easing.type: Theme.easing }
    }
    exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: Theme.animFast } }

    contentItem: ColumnLayout {
      id: content
      spacing: 4

      TextField {
        id: filterField
        visible: root.searchable
        Layout.fillWidth: true
        placeholder: "Filter…"
        onTextChanged: root.filter = text
        input.Keys.onDownPressed: list.forceActiveFocus()
        input.Keys.onReturnPressed: if (root.shown.length) { root.activated(root.shown[0].value); if (popup) popup.close() }
      }

      ListView {
        id: list
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(contentHeight, 360 - (root.searchable ? 46 : 12))
        clip: true
        model: root.shown
        boundsBehavior: Flickable.StopAtBounds
        keyNavigationEnabled: true
        C.ScrollBar.vertical: C.ScrollBar { policy: list.contentHeight > list.height ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }

        delegate: Rectangle {
          id: item
          required property var modelData
          required property int index
          readonly property bool selected: modelData.value === root.value
          width: ListView.view.width
          height: modelData.sublabel ? 42 : 30
          radius: Theme.radiusSm
          color: hover.containsMouse || ListView.isCurrentItem && list.activeFocus ? Theme.alpha(Theme.accent, 0.22) : "transparent"

          Glyph {
            id: check
            anchors.left: parent.left
            anchors.leftMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            width: 16
            text: item.selected ? "󰄬" : ""
            size: Theme.fontSm
            color: Theme.accent
          }

          Column {
            anchors.left: check.right
            anchors.leftMargin: 6
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter

            Text {
              textFormat: Text.PlainText
              width: parent.width
              text: item.modelData.label
              elide: Text.ElideRight
              color: Theme.foreground
              font.family: item.modelData.font || Theme.fontFamilyUi
              font.pixelSize: Theme.fontSm + 1
            }
            Text {
              textFormat: Text.PlainText
              visible: !!item.modelData.sublabel
              width: parent.width
              text: item.modelData.sublabel || ""
              elide: Text.ElideRight
              color: Theme.foregroundDim
              font.family: Theme.fontFamilyUi
              font.pixelSize: Theme.fontXs + 1
            }
          }

          MouseArea {
            id: hover
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: { root.activated(item.modelData.value); if (popup) popup.close() }
          }
        }

        Keys.onReturnPressed: if (currentIndex >= 0) { root.activated(root.shown[currentIndex].value); if (popup) popup.close() }
      }
    }
  }
  FocusRing {}
}
