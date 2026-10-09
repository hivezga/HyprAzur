import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// Window look and behavior. Every slider previews live in Hyprland.
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  readonly property bool gapsToggledOff: Object.keys(Settings.overrides).some(k => Settings.overrides[k].source === "toggle:gaps")

  SettingsGroup {
    title: "Gaps & corners"
    footer: page.gapsToggledOff ? "Gaps are switched off right now (SUPER + SHIFT + BACKSPACE). Your values come back when you switch them on." : ""

    SliderRow { key: "desktop.gaps.inner"; title: "Gaps between windows" }
    SliderRow { key: "desktop.gaps.outer"; title: "Gaps at screen edges" }
    SliderRow { key: "desktop.border.size"; title: "Border width" }
    SliderRow { key: "desktop.rounding.radius"; title: "Corner radius" }
    SliderRow { key: "desktop.rounding.power"; title: "Corner shape"; subtitle: "2 is a circle; higher is a smoother, squircle-like curve" }
  }

  SettingsGroup {
    title: "Transparency"

    SliderRow { key: "desktop.opacity.active"; title: "Focused windows"; percent: true }
    SliderRow { key: "desktop.opacity.inactive"; title: "Unfocused windows"; percent: true }
    SliderRow { key: "desktop.opacity.terminalActive"; title: "Terminals (focused)"; percent: true }
    SliderRow { key: "desktop.opacity.terminalInactive"; title: "Terminals (unfocused)"; percent: true }
    SwitchRow { key: "desktop.dim.inactive"; title: "Dim unfocused windows" }
    SliderRow {
      key: "desktop.dim.strength"
      title: "Dimming strength"
      percent: true
      visible: !!Settings.get("desktop.dim.inactive")
    }
    SliderRow { key: "desktop.dim.special"; title: "Dim behind scratchpads"; subtitle: "Darkens the desktop behind special workspaces (drop-down terminal)"; percent: true }
  }

  SettingsGroup {
    title: "Blur & shadows"

    SwitchRow { key: "desktop.blur.enabled"; title: "Blur"; subtitle: "Frosted glass behind translucent windows, the bar and panels" }
    SliderRow { key: "desktop.blur.size"; title: "Blur size"; visible: !!Settings.get("desktop.blur.enabled") }
    SliderRow { key: "desktop.blur.passes"; title: "Blur passes"; subtitle: "More passes look smoother but cost GPU time"; visible: !!Settings.get("desktop.blur.enabled") }
    SliderRow { key: "desktop.blur.vibrancy"; title: "Vibrancy"; percent: true; visible: !!Settings.get("desktop.blur.enabled") }
    SliderRow { key: "desktop.blur.noise"; title: "Grain"; visible: !!Settings.get("desktop.blur.enabled") }
    SwitchRow { key: "desktop.blur.popups"; title: "Blur menus and popups"; visible: !!Settings.get("desktop.blur.enabled") }
    SwitchRow { key: "desktop.blur.xray"; title: "See through to the wallpaper"; subtitle: "Floating windows blur only the wallpaper, not windows behind them"; visible: !!Settings.get("desktop.blur.enabled") }
    SwitchRow { key: "desktop.shadow.enabled"; title: "Window shadows" }
    SliderRow { key: "desktop.shadow.range"; title: "Shadow size"; visible: !!Settings.get("desktop.shadow.enabled") }
    StepperRow { key: "desktop.shadow.power"; title: "Shadow falloff"; visible: !!Settings.get("desktop.shadow.enabled") }
  }

  SettingsGroup {
    title: "Animations"

    SwitchRow { key: "desktop.animations.enabled"; title: "Animations" }
    SegmentedRow {
      key: "desktop.animations.style"
      title: "Style"
      visible: !!Settings.get("desktop.animations.enabled")
      options: [
        { value: "springy", label: "Springy" }, { value: "smooth", label: "Smooth" },
        { value: "snappy", label: "Snappy" }, { value: "minimal", label: "Minimal" }
      ]
    }
    SliderRow {
      key: "desktop.animations.speed"
      title: "Speed"
      visible: !!Settings.get("desktop.animations.enabled")
      format: v => v === 1 ? "Normal" : v.toFixed(2) + "×"
    }
  }

  SettingsGroup {
    title: "Tiling"
    footer: "Dwindle splits the focused window; Master keeps one large window beside a stack; Scrolling lays windows out on an endless strip."

    SegmentedRow {
      key: "desktop.layout.default"
      title: "Layout"
      options: [{ value: "dwindle", label: "Dwindle" }, { value: "master", label: "Master" }, { value: "scrolling", label: "Scrolling" }]
    }
    SwitchRow {
      key: "desktop.layout.preserveSplit"
      title: "Keep split direction"
      subtitle: "Don't rearrange splits when windows resize"
      visible: Settings.get("desktop.layout.default") === "dwindle"
    }
    ChoiceRow {
      key: "desktop.layout.forceSplit"
      title: "New windows open"
      visible: Settings.get("desktop.layout.default") === "dwindle"
      options: [{ value: 0, label: "Toward the mouse" }, { value: 1, label: "Left / above" }, { value: 2, label: "Right / below" }]
    }
    ChoiceRow {
      key: "desktop.layout.masterNew"
      title: "New windows become"
      visible: Settings.get("desktop.layout.default") === "master"
      options: [{ value: "master", label: "The main window" }, { value: "slave", label: "Part of the stack" }, { value: "inherit", label: "Same as the focused one" }]
    }
    ChoiceRow {
      key: "desktop.layout.masterOrientation"
      title: "Main window position"
      visible: Settings.get("desktop.layout.default") === "master"
      options: ["left", "right", "top", "bottom", "center"].map(o => ({ value: o, label: o.charAt(0).toUpperCase() + o.slice(1) }))
    }
    SliderRow {
      key: "desktop.layout.masterRatio"
      title: "Main window size"
      percent: true
      visible: Settings.get("desktop.layout.default") === "master"
    }
  }

  SettingsGroup {
    title: "Behavior"

    SwitchRow { key: "desktop.behavior.focusOnActivate"; title: "Focus windows that ask for attention"; subtitle: "e.g. a link opened from another app brings the browser forward" }
    SwitchRow { key: "desktop.behavior.resizeOnBorder"; title: "Resize by dragging borders" }
    SwitchRow { key: "desktop.behavior.hideCursorOnKey"; title: "Hide the pointer while typing" }
    SwitchRow { key: "desktop.behavior.workspaceBackAndForth"; title: "Switch back to the previous workspace"; subtitle: "Pressing the current workspace's shortcut again returns to the last one" }
  }

  SettingsGroup {
    title: "Screenshots"
    SwitchRow {
      key: "capture.freeze"
      title: "Freeze the screen while selecting"
      subtitle: "PRINT and SUPER + CTRL + PRINT (copy text) hold the picture still while you drag"
    }
  }

  SettingsGroup {
    title: "Window groups (tabs)"

    SliderRow { key: "desktop.groupbar.height"; title: "Tab bar height" }
    StepperRow { key: "desktop.groupbar.fontSize"; title: "Tab text size" }
  }
}
