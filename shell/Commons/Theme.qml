pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Palette, type and motion tokens for the whole shell.
// Colors come from the active theme's colors.json (written by `hyprazur theme set`)
// and update live: the file is watched, and `hyprazur theme set` also pokes IPC.
Singleton {
  id: root

  // ---- Palette (Everforest until the theme file loads) -------------------
  property string mode: "dark"
  property color background: "#2d353b"
  property color backgroundDark: "#21272c"
  property color backgroundDarker: "#181d20"
  property color backgroundLight: "#343f44"
  property color foreground: "#d3c6aa"
  property color foregroundDim: "#9da9a0"
  property color muted: "#475258"
  property color accent: "#7fbbb3"
  property color selection: "#3d484d"
  property color red: "#e67e80"
  property color orange: "#e09d7f"
  property color yellow: "#dbbc7f"
  property color green: "#a7c080"
  property color cyan: "#83c092"
  property color blue: "#7fbbb3"
  property color magenta: "#d699b6"

  // ---- Surfaces -----------------------------------------------------------
  // Translucent so Hyprland's layer blur (default/hypr/layers.lua) shows through.
  // System Settings > Appearance > Shell transparency.
  readonly property real surfaceOpacity: Config.appearance.shell ? Config.appearance.shell.opacity : 0.82
  readonly property color surface: alpha(background, surfaceOpacity)
  readonly property color surfaceStrong: alpha(backgroundDark, 0.94)
  readonly property color surfaceRaised: alpha(backgroundLight, 0.9)
  readonly property color surfaceHover: alpha(foreground, 0.08)
  readonly property color surfacePressed: alpha(foreground, 0.14)
  readonly property color border: alpha(foreground, 0.1)
  readonly property color borderStrong: alpha(accent, 0.55)
  readonly property color onAccent: backgroundDarker

  // ---- Type ---------------------------------------------------------------
  // Families and scale follow System Settings > Appearance > Fonts.
  readonly property var fonts: Config.appearance.fonts || {}
  readonly property string fontFamily: fonts.mono || "JetBrainsMono Nerd Font"
  readonly property string fontFamilyUi: fonts.ui || "Noto Sans"
  readonly property real fontScale: Config.appearance.shell ? Config.appearance.shell.fontScale : 1
  readonly property int fontXs: Math.round(10 * fontScale)
  readonly property int fontSm: Math.round(11 * fontScale)
  readonly property int fontMd: Math.round(13 * fontScale)
  readonly property int fontLg: Math.round(16 * fontScale)
  readonly property int fontXl: Math.round(22 * fontScale)
  readonly property int fontHuge: Math.round(64 * fontScale)

  // ---- Shape & spacing ----------------------------------------------------
  readonly property int radiusSm: 6
  readonly property int radius: 10
  readonly property int radiusLg: 16
  readonly property int gap: 8
  readonly property int pad: 12
  readonly property int padLg: 18

  // ---- Motion -------------------------------------------------------------
  // One calm motion language for the whole shell: things ease out quickly and
  // settle softly (a little overshoot only where something "arrives").
  // Desktop & Windows > Animations: off turns shell motion off too, and the
  // speed setting stretches or shortens every duration.
  readonly property bool reduceMotion: Config.get("desktop.animations.enabled") === false
  readonly property real motionScale: reduceMotion ? 0 : Math.max(0.25, Number(Config.get("desktop.animations.speed") || 1))
  readonly property int animFast: Math.round(140 * motionScale)
  readonly property int anim: Math.round(260 * motionScale)
  readonly property int animSlow: Math.round(420 * motionScale)
  readonly property int animExit: Math.round(180 * motionScale)      // leaving is quicker than arriving
  readonly property int stagger: Math.round(22 * motionScale)        // delay between list items appearing
  readonly property int easing: Easing.OutCubic                      // everyday moves and fades
  readonly property int easingEmphasized: Easing.OutBack             // arrivals; use with easing.overshoot: Theme.overshoot
  readonly property real overshoot: 0.9                              // gentle (Qt's default is 1.7)
  readonly property int easingExit: Easing.InCubic

  function alpha(c, a) {
    return Qt.rgba(c.r, c.g, c.b, a)
  }

  function mix(a, b, t) {
    return Qt.rgba(a.r * (1 - t) + b.r * t, a.g * (1 - t) + b.g * t, a.b * (1 - t) + b.b * t, a.a * (1 - t) + b.a * t)
  }

  function apply(text) {
    let c
    try {
      c = JSON.parse(text)
    } catch (e) {
      console.warn("Theme: unreadable colors.json:", e)
      return
    }
    const set = (prop, key) => { if (c[key]) root[prop] = c[key] }
    root.mode = c.mode || "dark"
    set("background", "background")
    set("backgroundDark", "dark_background")
    set("backgroundDarker", "darker_background")
    set("backgroundLight", "lighter_background")
    set("foreground", "foreground")
    set("foregroundDim", "light_foreground")
    set("muted", "muted")
    set("accent", "accent")
    set("selection", "selection")
    set("red", "red")
    set("orange", "orange")
    set("yellow", "yellow")
    set("green", "green")
    set("cyan", "cyan")
    set("blue", "blue")
    set("magenta", "magenta")
  }

  function reload() {
    colorsFile.reload()
  }

  FileView {
    id: colorsFile
    path: Paths.currentTheme + "/colors.json"
    watchChanges: true
    printErrors: false
    onLoaded: root.apply(text())
    onFileChanged: reload()
  }

  IpcHandler {
    target: "theme"
    // `hyprazur theme set` calls this after swapping the theme directory,
    // because a replaced directory can drop the file watch.
    function reload(): void {
      root.reload()
    }
  }
}
