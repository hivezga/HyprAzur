import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Components
import qs.Services

// What a locked screen shows: blurred wallpaper, clock, password field.
// Shared by the real lock surfaces and the preview window.
Item {
  id: root

  required property var lock          // the Lock scope (state + submit())
  property bool showInput: true

  // Clock, date, blur and brightness follow System Settings > Lock Screen (same as hyprlock).
  readonly property string timeFormat: ({ "%H:%M": "HH:mm", "%-I:%M": "h:mm", "%-I:%M %p": "h:mm AP", "%H:%M:%S": "HH:mm:ss" })[Config.get("lock.clockFormat")] || "HH:mm"
  readonly property string dateFormat: ({ "%A, %d %B": "dddd, d MMMM", "%A, %B %-d": "dddd, MMMM d", "%a %d %b %Y": "ddd d MMM yyyy",
                                          "%Y-%m-%d": "yyyy-MM-dd", "": "" })[Config.get("lock.dateFormat")] ?? "dddd, d MMMM"
  SystemClock { id: clock; precision: root.timeFormat.includes("ss") ? SystemClock.Seconds : SystemClock.Minutes }

  Rectangle { anchors.fill: parent; color: Theme.backgroundDarker }

  Image {
    id: wallpaper
    anchors.fill: parent
    source: "file://" + Paths.background
    fillMode: Image.PreserveAspectCrop
    asynchronous: true
    visible: false
  }
  MultiEffect {
    anchors.fill: wallpaper
    source: wallpaper
    blurEnabled: true
    blur: Math.min(1, Math.max(0, Number(Config.get("lock.blurPasses") ?? 4)) / 4)
    blurMax: 64
    brightness: (Number(Config.get("lock.brightness") ?? 0.6) - 1) * 0.45
    saturation: 0.1
  }
  Rectangle { anchors.fill: parent; color: Theme.alpha(Theme.backgroundDarker, 0.35) }

  ColumnLayout {
    anchors.centerIn: parent
    anchors.verticalCenterOffset: -40
    spacing: 6

    StyledText {
      Layout.alignment: Qt.AlignHCenter
      text: Qt.formatTime(clock.date, root.timeFormat)
      font.pixelSize: Math.round(120 * Theme.fontScale)
      font.weight: Font.Bold
      color: Theme.foreground
    }
    StyledText {
      Layout.alignment: Qt.AlignHCenter
      visible: root.dateFormat !== ""
      text: Qt.formatDate(clock.date, root.dateFormat)
      font.pixelSize: Theme.fontXl
      color: Theme.foregroundDim
    }

    // Your picture and name (System Settings > Your Account).
    Avatar {
      visible: Config.get("lock.avatar") !== false
      Layout.alignment: Qt.AlignHCenter
      Layout.topMargin: 36
      size: 88
    }
    StyledText {
      visible: Config.get("lock.avatar") !== false
      Layout.alignment: Qt.AlignHCenter
      text: Account.name
      font.pixelSize: Theme.fontLg
      color: Theme.foreground
    }

    Rectangle {
      id: field
      visible: root.showInput
      Layout.alignment: Qt.AlignHCenter
      Layout.topMargin: Config.get("lock.avatar") !== false ? 16 : 48
      implicitWidth: 360
      implicitHeight: 54
      radius: height / 2
      color: Theme.alpha(Theme.background, 0.75)
      border.width: 2
      border.color: root.lock.error ? Theme.red : root.lock.busy ? Theme.yellow : input.activeFocus ? Theme.accent : Theme.border
      Behavior on border.color { ColorAnimation { duration: Theme.anim } }

      // Shake on a wrong password.
      transform: Translate { id: shake }
      SequentialAnimation {
        id: shakeAnim
        loops: 2
        NumberAnimation { target: shake; property: "x"; to: 10; duration: 45 }
        NumberAnimation { target: shake; property: "x"; to: -10; duration: 90 }
        NumberAnimation { target: shake; property: "x"; to: 0; duration: 45 }
      }
      Connections {
        target: root.lock
        function onFailed() { shakeAnim.restart() }
      }

      Glyph {
        anchors.left: parent.left
        anchors.leftMargin: 20
        anchors.verticalCenter: parent.verticalCenter
        text: root.lock.busy ? "󰔟" : "󰌾"
        color: Theme.accent
      }

      // Dots instead of the typed text.
      Row {
        anchors.centerIn: parent
        spacing: 8
        Repeater {
          model: Math.min(root.lock.password.length, 18)
          Rectangle { width: 10; height: 10; radius: 5; color: Theme.foreground }
        }
      }

      StyledText {
        anchors.centerIn: parent
        visible: root.lock.password.length === 0
        text: root.lock.error ? root.lock.message || "Wrong password" : root.lock.busy ? "Checking…" : "Enter password"
        color: root.lock.error ? Theme.red : Theme.foregroundDim
      }

      TextInput {
        id: input
        anchors.fill: parent
        opacity: 0
        echoMode: TextInput.Password
        focus: root.showInput
        enabled: !root.lock.busy
        text: root.lock.password
        onTextChanged: root.lock.password = text
        onAccepted: root.lock.submit()
        // The preview has nothing to unlock: Escape closes it.
        Keys.onEscapePressed: {
          if (root.lock.previewing && !root.lock.locked) root.lock.previewing = false
          else root.lock.password = ""
        }
        Component.onCompleted: forceActiveFocus()
      }
    }

    // pam_faillock lockout: say so plainly, with the countdown.
    StyledText {
      Layout.alignment: Qt.AlignHCenter
      Layout.topMargin: 12
      visible: root.showInput && root.lock.lockout !== ""
      text: root.lock.lockout
      color: Theme.red
      font.pixelSize: Theme.fontMd
    }
  }
}
