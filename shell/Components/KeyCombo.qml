import QtQuick
import qs.Commons

// A key combination as key caps: "SUPER + SHIFT + code:10" -> [Super][Shift][1].
Row {
  id: root

  property string combo: ""
  property bool dim: false

  spacing: 3

  readonly property var names: ({
    SUPER: "Super", CTRL: "Ctrl", ALT: "Alt", SHIFT: "Shift", RETURN: "Return", SPACE: "Space",
    ESCAPE: "Esc", TAB: "Tab", BACKSPACE: "⌫", DELETE: "Del", INSERT: "Ins", HOME: "Home", END: "End",
    PRIOR: "PgUp", NEXT: "PgDn", PRINT: "Print", LEFT: "←", RIGHT: "→", UP: "↑", DOWN: "↓",
    grave: "`", comma: ",", period: ".", slash: "/", semicolon: ";", apostrophe: "'", backslash: "\\",
    bracketleft: "[", bracketright: "]", minus: "-", equal: "=",
    "mouse:272": "Left click", "mouse:273": "Right click", mouse_down: "Scroll ↓", mouse_up: "Scroll ↑",
    XF86AudioRaiseVolume: "Vol +", XF86AudioLowerVolume: "Vol −", XF86AudioMute: "Mute", XF86AudioMicMute: "Mic mute",
    XF86AudioPlay: "Play", XF86AudioPause: "Pause", XF86AudioNext: "Next", XF86AudioPrev: "Prev",
    XF86MonBrightnessUp: "Bright +", XF86MonBrightnessDown: "Bright −", XF86PowerOff: "Power"
  })

  // Keycodes the defaults use: 10..19 = the number row, 20/21 = - and =.
  function pretty(key) {
    if (names[key] !== undefined) return names[key]
    const code = key.match(/^code:(\d+)$/)
    if (code) {
      const n = parseInt(code[1])
      if (n >= 10 && n <= 19) return String((n - 9) % 10)
      if (n === 20) return "-"
      if (n === 21) return "="
      return "Key " + n
    }
    return key.length === 1 ? key.toUpperCase() : key
  }

  Repeater {
    model: root.combo ? root.combo.split(/\s*\+\s*/).filter(k => k) : []
    Rectangle {
      required property string modelData
      width: Math.max(24, label.implicitWidth + 12)
      height: 22
      radius: 5
      color: Theme.alpha(Theme.foreground, root.dim ? 0.04 : 0.09)
      border.width: 1
      border.color: Theme.border
      Text {
        textFormat: Text.PlainText
        id: label
        anchors.centerIn: parent
        text: root.pretty(parent.modelData)
        color: root.dim ? Theme.textMuted : Theme.foreground
        font.family: Theme.fontFamilyUi
        font.pixelSize: Theme.fontXs + 1
        font.weight: Font.DemiBold
      }
    }
  }
}
