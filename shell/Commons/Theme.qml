pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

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
  // Text and icons drawn on an accent (or other colored) fill: the theme's darkest
  // background when that reads well, else whichever of text/black/white does.
  readonly property color onAccent: onColor(accent)

  // ---- Readable variants (WCAG contrast against the shell's surfaces) ------
  // `muted` is a palette color meant for borders and fills; many themes make it too
  // faint for words. Use these for secondary text and icons instead.
  readonly property color textMuted: readable(mix(foregroundDim, background, 0.25), background, 4.5)
  readonly property color iconMuted: readable(muted, background, 3)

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
  // Corners follow the window rounding (Desktop & Windows > Rounded corners), so the
  // bar, panels and windows share one shape; read live from Hyprland.
  property int windowRadius: 10
  property int windowGap: 12
  readonly property int radiusSm: Math.max(3, Math.round(windowRadius * 0.6))
  readonly property int radius: windowRadius
  readonly property int radiusLg: windowRadius + 6
  // Elevation for floating cards (Card { shadow: true }). Windows that hold one leave
  // shadowRoom around it.
  readonly property int shadowBlur: 22
  readonly property int shadowOffset: 6
  readonly property int shadowRoom: 28
  readonly property color shadowColor: Qt.rgba(0, 0, 0, mode === "light" ? 0.16 : 0.42)
  readonly property int gap: 8
  readonly property int pad: 12
  readonly property int padLg: 18

  // ---- Motion -------------------------------------------------------------
  // One calm motion language for the whole shell: things ease out quickly and
  // settle softly (a little overshoot only where something "arrives").
  // Desktop & Windows > Animations: off turns shell motion off too, and the
  // speed setting stretches or shortens every duration.
  // Performance mode (default/hypr/perf.lua) stills the shell too.
  readonly property bool reduceMotion: Config.get("desktop.animations.enabled") === false || perf.active === true
  property var perf: ({})
  FileView {
    path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/hyprazur-perf.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: { try { root.perf = JSON.parse(text()) } catch (e) {} }
  }
  // Style (springy, smooth, snappy, minimal) and Speed drive the shell and Hyprland
  // alike: default/motion.json holds the shared curves and each style's scale and bounce.
  readonly property var motion: { try { return JSON.parse(motionFile.text()) } catch (e) { return {} } }
  readonly property var motionStyle: (motion.styles || {})[Config.get("desktop.animations.style") || "springy"] || { scale: 1, overshoot: 0.9 }
  readonly property real motionScale: reduceMotion ? 0
    : Math.max(0.25, Number(Config.get("desktop.animations.speed") || 1)) * Number(motionStyle.scale || 1)
  readonly property int animFast: Math.round(140 * motionScale)
  readonly property int anim: Math.round(260 * motionScale)
  readonly property int animSlow: Math.round(420 * motionScale)
  readonly property int animExit: Math.round(180 * motionScale)      // leaving is quicker than arriving
  readonly property int stagger: Math.round(22 * motionScale)        // delay between list items appearing
  readonly property int easing: Easing.OutCubic                      // = motion.json azEase: everyday moves and fades
  // Arrivals (= azArrive): a small bounce in springy/snappy, a plain ease-out in smooth/minimal.
  // Use with easing.overshoot: Theme.overshoot.
  readonly property int easingEmphasized: overshoot > 0 ? Easing.OutBack : Easing.OutCubic
  readonly property real overshoot: Number(motionStyle.overshoot ?? 0.9)   // gentle (Qt's default is 1.7)
  readonly property int easingExit: Easing.InCubic                   // = azExit: leaving
  FileView {
    id: motionFile
    path: Paths.root + "/default/motion.json"
    blockLoading: true
    printErrors: false
  }

  // Relative luminance and contrast ratio (WCAG 2.1).
  function luminance(c) {
    const f = x => x <= 0.03928 ? x / 12.92 : Math.pow((x + 0.055) / 1.055, 2.4)
    return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b)
  }
  function contrast(a, b) {
    const la = luminance(a) + 0.05, lb = luminance(b) + 0.05
    return la > lb ? la / lb : lb / la
  }
  // `c`, moved toward the foreground (or black/white) until it reaches `ratio` on `bg`.
  function readable(c, bg, ratio) {
    if (contrast(c, bg) >= ratio) return c
    const target = luminance(bg) > 0.4 ? Qt.rgba(0, 0, 0, 1) : Qt.rgba(1, 1, 1, 1)
    for (let t = 0.1; t < 1; t += 0.1) {
      const m = mix(c, target, t)
      if (contrast(m, bg) >= ratio) return m
    }
    return target
  }
  // Ink for a colored fill: the theme's own dark/light ink if it reads, else the better of black/white.
  function onColor(fill) {
    for (const ink of [backgroundDarker, foreground]) if (contrast(ink, fill) >= 4.5) return ink
    return contrast(Qt.rgba(0, 0, 0, 1), fill) >= contrast(Qt.rgba(1, 1, 1, 1), fill) ? Qt.rgba(0, 0, 0, 1) : Qt.rgba(1, 1, 1, 1)
  }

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
    // Light themes' yellows, greens and cyans often vanish on a pale background: deepen
    // the shell's copy just enough to read as icons and status text (3:1).
    for (const name of ["accent", "red", "orange", "yellow", "green", "cyan", "blue", "magenta"])
      root[name] = readable(root[name], root.background, 3)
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

  Process {
    id: hyprGeometry
    running: true
    command: ["sh", "-c", "hyprctl -j getoption decoration:rounding; echo; hyprctl -j getoption general:gaps_out"]
    stdout: StdioCollector {
      onStreamFinished: {
        const parts = text.split("\n").filter(l => l.trim() !== "")
        try { root.windowRadius = Math.max(0, Math.min(24, JSON.parse(parts[0]).int)) } catch (e) {}
        try { root.windowGap = parseInt(String(JSON.parse(parts[1]).css).split(" ")[0]) || 0 } catch (e) {}
      }
    }
  }
  Connections {
    target: Hyprland
    function onRawEvent(event) { if (event.name === "configreloaded") hyprGeometry.running = true }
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
