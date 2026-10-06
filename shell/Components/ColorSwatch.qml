import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons

// A color swatch that opens a picker: saturation/brightness square, hue strip,
// hex field, an eyedropper (pick any pixel on screen) and quick picks.
// Emits picked("#rrggbb") while you drag, so previews follow live.
Rectangle {
  id: root

  property color value: "#888888"
  property var suggestions: []      // quick-pick colors (hex strings)
  signal picked(string hex)

  implicitWidth: 52
  implicitHeight: 28
  radius: Theme.radiusSm + 2
  color: value
  border.width: 1
  border.color: mouse.containsMouse ? Theme.borderStrong : Theme.alpha(Theme.foreground, 0.25)

  function hex(c) {
    const h = v => ("0" + Math.round(v * 255).toString(16)).slice(-2)
    return "#" + h(c.r) + h(c.g) + h(c.b)
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: { popup.load(); popup.open() }
  }

  C.Popup {
    id: popup
    y: root.height + 6
    x: Math.min(0, root.width - width)
    width: 252
    padding: 12
    margins: 8
    closePolicy: C.Popup.CloseOnEscape | C.Popup.CloseOnPressOutside

    // Working state in HSV, so dragging saturation never loses the hue.
    property real h: 0
    property real s: 0
    property real v: 0
    function load() {
      h = Math.max(0, root.value.hsvHue)
      s = root.value.hsvSaturation
      v = root.value.hsvValue
      hexField.text = root.hex(root.value)
    }
    function push() {
      const c = Qt.hsva(h, s, v, 1)
      hexField.text = root.hex(c)
      root.picked(root.hex(c))
    }

    background: Rectangle {
      color: Theme.mix(Theme.backgroundLight, Theme.background, 0.3)
      radius: Theme.radius
      border.width: 1
      border.color: Theme.border
    }
    enter: Transition {
      NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.animFast }
      NumberAnimation { property: "scale"; from: 0.96; to: 1; duration: Theme.anim; easing.type: Theme.easingEmphasized; easing.overshoot: Theme.overshoot }
    }

    contentItem: ColumnLayout {
      spacing: 10

      // Saturation (→) and brightness (↑) for the current hue.
      Item {
        Layout.fillWidth: true
        implicitHeight: 150
        Rectangle {
          id: sv
          anchors.fill: parent
          radius: Theme.radiusSm
          color: Qt.hsva(popup.h, 1, 1, 1)
          Rectangle {
            anchors.fill: parent
            radius: parent.radius
            gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: "#ffffffff" } GradientStop { position: 1; color: "#00ffffff" } }
          }
          Rectangle {
            anchors.fill: parent
            radius: parent.radius
            gradient: Gradient { GradientStop { position: 0; color: "#00000000" } GradientStop { position: 1; color: "#ff000000" } }
          }
        }
        Rectangle {
          x: popup.s * sv.width - width / 2
          y: (1 - popup.v) * sv.height - height / 2
          width: 14; height: 14; radius: 7
          color: "transparent"
          border.width: 2
          border.color: popup.v > 0.5 ? "#000000" : "#ffffff"
        }
        MouseArea {
          anchors.fill: parent
          preventStealing: true
          function set(m) { popup.s = Math.max(0, Math.min(1, m.x / width)); popup.v = 1 - Math.max(0, Math.min(1, m.y / height)); popup.push() }
          onPressed: m => set(m)
          onPositionChanged: m => { if (pressed) set(m) }
        }
      }

      // Hue.
      Item {
        Layout.fillWidth: true
        implicitHeight: 14
        Rectangle {
          anchors.fill: parent
          radius: 7
          gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: "#ff0000" }
            GradientStop { position: 0.17; color: "#ffff00" }
            GradientStop { position: 0.33; color: "#00ff00" }
            GradientStop { position: 0.5; color: "#00ffff" }
            GradientStop { position: 0.67; color: "#0000ff" }
            GradientStop { position: 0.83; color: "#ff00ff" }
            GradientStop { position: 1.0; color: "#ff0000" }
          }
        }
        Rectangle {
          x: popup.h * parent.width - width / 2
          anchors.verticalCenter: parent.verticalCenter
          width: 8; height: 18; radius: 4
          color: Qt.hsva(popup.h, 1, 1, 1)
          border.width: 2
          border.color: "#ffffff"
        }
        MouseArea {
          anchors.fill: parent
          anchors.margins: -4
          preventStealing: true
          function set(m) { popup.h = Math.max(0, Math.min(0.999, (m.x - 4) / (width - 8))); popup.push() }
          onPressed: m => set(m)
          onPositionChanged: m => { if (pressed) set(m) }
        }
      }

      RowLayout {
        Layout.fillWidth: true
        spacing: 6
        Rectangle { implicitWidth: 28; implicitHeight: 28; radius: Theme.radiusSm; color: Qt.hsva(popup.h, popup.s, popup.v, 1); border.width: 1; border.color: Theme.border }
        TextField {
          id: hexField
          Layout.fillWidth: true
          mono: true
          onCommitted: t => {
            const m = t.trim().match(/^#?([0-9a-fA-F]{6})$/)
            if (!m) return
            const c = Qt.color("#" + m[1])
            popup.h = Math.max(0, c.hsvHue); popup.s = c.hsvSaturation; popup.v = c.hsvValue
            root.picked("#" + m[1].toLowerCase())
          }
        }
        // Pick any pixel on screen (hyprpicker).
        Rectangle {
          implicitWidth: 30
          implicitHeight: 30
          radius: Theme.radiusSm
          color: dropperMouse.containsMouse ? Theme.alpha(Theme.foreground, 0.13) : Theme.alpha(Theme.foreground, 0.07)
          Glyph { anchors.centerIn: parent; text: "󰈊"; size: Theme.fontMd; color: Theme.foreground }
          MouseArea {
            id: dropperMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: dropper.running = true
          }
        }
      }

      // Quick picks.
      Flow {
        Layout.fillWidth: true
        visible: root.suggestions.length > 0
        spacing: 5
        Repeater {
          model: root.suggestions
          Rectangle {
            required property string modelData
            width: 20; height: 20; radius: 10
            color: modelData
            border.width: 1
            border.color: Theme.alpha(Theme.foreground, 0.25)
            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: { const c = Qt.color(modelData); popup.h = Math.max(0, c.hsvHue); popup.s = c.hsvSaturation; popup.v = c.hsvValue; popup.push() }
            }
          }
        }
      }
    }
  }

  Process {
    id: dropper
    command: ["hyprpicker", "-f", "hex", "-b", "-q", "-l"]
    stdout: StdioCollector {
      onStreamFinished: {
        const m = text.trim().match(/#?([0-9a-fA-F]{6})/)
        if (!m) return
        const c = Qt.color("#" + m[1])
        popup.h = Math.max(0, c.hsvHue); popup.s = c.hsvSaturation; popup.v = c.hsvValue
        root.picked("#" + m[1].toLowerCase())
        popup.load()
      }
    }
  }
}
