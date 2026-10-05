import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// Login screen (SDDM), boot splash (Plymouth), boot menu (Limine) and other
// system-level options. These need root, so they always run in a terminal where
// you type your password (system/apply.sh) — never in the background.
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  property var status: ({})
  property string splash: ""
  property bool sddmInstalled: false
  property string theme: ""
  property string wallpaper: ""
  property string preview: ""
  property var faillock: ({})
  property bool doSddm: true
  property bool doPlymouth: true
  property bool doLimine: true
  readonly property string parts: [doSddm ? "sddm" : "", doPlymouth ? "plymouth" : "", doLimine ? "limine" : ""].filter(p => p).join(",")
  readonly property var applyArgs: ["--only", parts, "--theme", theme].concat(Settings.get("login.useWallpaper") && wallpaper ? ["--wallpaper", wallpaper] : [])

  function pretty(name) {
    return name ? name.split(/[-_]/).map(w => w.charAt(0).toUpperCase() + w.slice(1)).join(" ") : ""
  }
  function describe(step) {
    const s = status[step]
    return s ? (s.theme ? pretty(s.theme) + " · " : "") + "applied " + s.applied : ""
  }
  function refresh() { statusProc.running = true }
  Component.onCompleted: refresh()

  Process {
    id: statusProc
    command: ["sh", "-c", "cat /var/lib/hyprazur/system.json 2>/dev/null || echo '{}'; echo '---'; plymouth-set-default-theme 2>/dev/null; echo '---'; test -d /usr/share/sddm/themes/hyprazur && echo yes; echo '---'; readlink -f \"$HOME/.local/state/hyprazur/current/background\"; echo '---'; cat \"$HOME/.local/state/hyprazur/current/theme.name\"; echo '---'; grep -E '^\\s*(deny|unlock_time)\\s*=' /etc/security/faillock.conf"]
    stdout: StdioCollector {
      onStreamFinished: {
        const parts = text.split("---\n")
        try { page.status = JSON.parse(parts[0]) } catch (e) { page.status = {} }
        page.splash = (parts[1] || "").trim()
        page.sddmInstalled = (parts[2] || "").trim() === "yes"
        page.wallpaper = (parts[3] || "").trim()
        page.theme = (parts[4] || "").trim()
        const fl = {}
        for (const line of (parts[5] || "").split("\n")) {
          const m = line.match(/^\s*(\w+)\s*=\s*(\d+)/)
          if (m) fl[m[1]] = parseInt(m[2])
        }
        page.faillock = fl
      }
    }
  }
  Process {
    id: previewProc
    command: [Paths.root + "/system/apply.sh", "--dry-run"].concat(page.applyArgs)
    stdout: StdioCollector { onStreamFinished: { page.preview = text.replace(/\x1b\[[0-9;]*m/g, ""); previewSheet.open() } }
  }

  SettingsGroup {
    title: "Right now"
    InfoRow { anchor: "login.sddm"; icon: "󰍂"; iconTint: Theme.blue; title: "Login screen"; value: page.sddmInstalled ? (page.describe("sddm") || "HyprAzur (Everforest)") : "System default" }
    InfoRow { anchor: "login.plymouth"; icon: "󰑮"; iconTint: Theme.magenta; title: "Boot splash"; value: page.splash === "hyprazur" ? (page.describe("plymouth") || "HyprAzur (Everforest)") : (page.splash || "unknown") }
    InfoRow { anchor: "login.limine"; icon: "󰒓"; iconTint: Theme.orange; title: "Boot menu"; value: page.describe("limine") || "Not themed by Settings yet" }
  }

  SettingsGroup {
    title: "Match the current theme"
    footer: "Opens a terminal that renders the " + page.pretty(page.theme) + " look and installs it; type your password there. A snapshot of / is taken first. The boot splash needs an initramfs rebuild (about a minute)."

    SwitchRow { anchor: "login.parts"; title: "Login screen"; checked: page.doSddm; onToggled: c => page.doSddm = c }
    SwitchRow { title: "Boot splash"; checked: page.doPlymouth; onToggled: c => page.doPlymouth = c }
    SwitchRow { title: "Boot menu"; checked: page.doLimine; onToggled: c => page.doLimine = c }
    SwitchRow { key: "login.useWallpaper"; title: "Use my wallpaper as the background"; subtitle: "Otherwise the theme's first wallpaper" }
    SettingsRow {
      anchor: "login.apply"
      title: "Apply " + page.pretty(page.theme)
      resettable: false
      enabled: page.parts !== "" && page.theme !== ""
      PushButton { text: previewProc.running ? "Preparing…" : "Preview"; enabled: !previewProc.running; onClicked: previewProc.running = true }
      PushButton {
        text: "Apply…"
        primary: true
        onClicked: { Cli.term([Paths.root + "/system/apply.sh"].concat(page.applyArgs), { hold: true }); refreshTimer.restart() }
      }
    }
  }

  SettingsGroup {
    title: "System"
    footer: "Each opens a terminal and asks for your password."

    ButtonRow {
      anchor: "login.faillock"
      title: "Password attempts"
      subtitle: page.faillock.deny ? `${page.faillock.deny} tries, then a ${Math.round((page.faillock.unlock_time || 600) / 60)}-minute lockout` : "System default: 3 tries, then a 10-minute lockout"
      buttonText: "Allow 10 tries…"
      onPressed: Cli.term([Paths.root + "/system/apply.sh", "--only", "faillock"], { hold: true })
    }
    ButtonRow {
      title: "CPU scheduler at startup"
      subtitle: "scx_lavd in Auto mode (latency-focused)"
      buttonText: "Set up…"
      onPressed: Cli.term([Paths.root + "/system/apply.sh", "--only", "scx"], { hold: true })
    }
    ButtonRow {
      title: "Everything HyprAzur sets up"
      subtitle: "Runs the whole system/apply.sh; every step asks or skips what's already done"
      buttonText: "Run…"
      onPressed: Cli.term([Paths.root + "/system/apply.sh"], { hold: true })
    }
  }

  Timer { id: refreshTimer; interval: 20000; repeat: true; onTriggered: page.refresh() }

  C.Popup {
    id: previewSheet
    parent: C.Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(parent.width - 80, 720)
    height: Math.min(parent.height - 80, 520)
    modal: true
    padding: 18
    background: Rectangle { color: Theme.surfaceStrong; radius: Theme.radiusLg; border.width: 1; border.color: Theme.border }
    C.Overlay.modal: Rectangle { color: Theme.alpha(Theme.backgroundDarker, 0.5) }

    contentItem: ColumnLayout {
      spacing: 10
      Text { text: "What would change"; color: Theme.foreground; font.family: Theme.fontFamilyUi; font.pixelSize: Theme.fontLg; font.weight: Font.Bold }
      C.ScrollView {
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        Text {
          text: page.preview
          color: Theme.foregroundDim
          font.family: Theme.fontFamily
          font.pixelSize: Theme.fontSm
          wrapMode: Text.NoWrap
        }
      }
      RowLayout {
        Item { Layout.fillWidth: true }
        PushButton { text: "Close"; onClicked: previewSheet.close() }
        PushButton { text: "Apply…"; primary: true; onClicked: { previewSheet.close(); Cli.term([Paths.root + "/system/apply.sh"].concat(page.applyArgs), { hold: true }) } }
      }
    }
  }
}
