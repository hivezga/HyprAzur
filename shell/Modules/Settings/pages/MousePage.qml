import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// Pointer speed, scrolling, focus behavior, and the touchpad when there is one.
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  property bool hasTouchpad: false

  Process {
    running: true
    command: ["hyprctl", "devices", "-j"]
    stdout: StdioCollector {
      onStreamFinished: {
        try { page.hasTouchpad = JSON.parse(text).mice.some(m => /touchpad|trackpad/i.test(m.name)) } catch (e) {}
      }
    }
  }

  SettingsGroup {
    title: "Mouse"

    SliderRow {
      key: "mouse.sensitivity"
      title: "Pointer speed"
      format: v => v === 0 ? "Default" : (v > 0 ? "+" : "") + v.toFixed(2)
    }
    SegmentedRow {
      key: "mouse.accel"
      title: "Acceleration"
      subtitle: "Flat moves the pointer exactly as far as the mouse (best for games)"
      options: [{ value: "flat", label: "Off (flat)" }, { value: "adaptive", label: "On" }]
    }
    SwitchRow { key: "mouse.naturalScroll"; title: "Natural scrolling"; subtitle: "Content follows your fingers, like a phone" }
    SliderRow { key: "mouse.scrollFactor"; title: "Scroll speed" }
    SwitchRow { key: "mouse.leftHanded"; title: "Left-handed"; subtitle: "Swap the left and right buttons" }
  }

  SettingsGroup {
    title: "Focus"

    ChoiceRow {
      key: "mouse.followMouse"
      title: "Keyboard focus"
      options: [
        { value: 0, label: "Click to focus" },
        { value: 1, label: "Follows the pointer" },
        { value: 2, label: "Click; scrolling follows the pointer" },
        { value: 3, label: "Click only, fully separate" }
      ]
    }
    SwitchRow { key: "desktop.behavior.hideCursorOnKey"; title: "Hide the pointer while typing" }
  }

  SettingsGroup {
    title: "Touchpad"
    visible: page.hasTouchpad

    SwitchRow { key: "touchpad.tapToClick"; title: "Tap to click" }
    SwitchRow { key: "touchpad.naturalScroll"; title: "Natural scrolling" }
    SwitchRow { key: "touchpad.clickfinger"; title: "Two-finger click for right-click"; subtitle: "Instead of clicking the bottom-right corner" }
    SwitchRow { key: "touchpad.disableWhileTyping"; title: "Ignore the touchpad while typing" }
    SliderRow { key: "touchpad.scrollFactor"; title: "Scroll speed" }
  }
}
