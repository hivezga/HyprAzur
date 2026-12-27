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
  property var faillock: ({})          // what /etc/security/faillock.conf says now
  property var fl: ({})                // the rules being edited
  property bool flEdited: false
  readonly property bool flDirty: JSON.stringify(fl) !== JSON.stringify(faillock)
  function setFl(k, v) { const n = Object.assign({}, fl); n[k] = v; fl = n; flEdited = true }
  function minutes(s) { return s % 60 === 0 ? (s / 60) + " min" : s + " s" }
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
    command: ["sh", "-c", "cat /var/lib/hyprazur/system.json 2>/dev/null || echo '{}'; echo '---'; plymouth-set-default-theme 2>/dev/null; echo '---'; test -d /usr/share/sddm/themes/hyprazur && echo yes; echo '---'; readlink -f \"$HOME/.local/state/hyprazur/current/background\"; echo '---'; cat \"$HOME/.local/state/hyprazur/current/theme.name\"; echo '---'; grep -E '^\\s*(deny|unlock_time|fail_interval)\\s*=|^\\s*even_deny_root' /etc/security/faillock.conf"]
    stdout: StdioCollector {
      onStreamFinished: {
        const parts = text.split("---\n")
        try { page.status = JSON.parse(parts[0]) } catch (e) { console.warn("LoginBootPage: unreadable /var/lib/hyprazur/system.json:", e); page.status = {} }
        page.splash = (parts[1] || "").trim()
        page.sddmInstalled = (parts[2] || "").trim() === "yes"
        page.wallpaper = (parts[3] || "").trim()
        page.theme = (parts[4] || "").trim()
        // pam_faillock's built-in defaults, then what faillock.conf sets.
        const fl = { deny: 3, unlock_time: 600, fail_interval: 900, even_deny_root: false }
        for (const line of (parts[5] || "").split("\n")) {
          const m = line.match(/^\s*(\w+)\s*=\s*(\d+)/)
          if (m) fl[m[1]] = parseInt(m[2])
          else if (/^\s*even_deny_root/.test(line)) fl.even_deny_root = true
        }
        page.faillock = fl
        if (!page.flEdited) page.fl = Object.assign({}, fl)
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
    title: "Password attempts"
    help: "Too many wrong passwords in a row lock your account for a while (<b>pam_faillock</b>), so nobody can guess it by trying thousands of times. Every place you type your password counts: the lock screen, the login screen, <i>sudo</i> in a terminal.<br>While locked, even the right password is refused — wait out the lockout or log in as another admin and run <i>faillock --user NAME --reset</i>."
    footer: page.flDirty ? "Apply opens a terminal and asks for your password (a snapshot of / is taken first)." : ""

    ChoiceRow {
      anchor: "login.faillock"
      title: "Lock the account after"
      help: "How many wrong passwords in a row are allowed. <b>Never</b> turns lockouts off — convenient, but it lets someone at your computer keep guessing."
      value: page.fl.deny
      options: [0, 3, 5, 10, 15, 20].map(n => ({ value: n, label: n === 0 ? "Never" : n + " wrong passwords" }))
      onChosen: v => page.setFl("deny", v)
    }
    ChoiceRow {
      visible: page.fl.deny !== 0
      title: "For"
      help: "How long the account stays locked; after that the counter resets and you can try again."
      value: page.fl.unlock_time
      options: [60, 120, 300, 600, 1800, 3600].concat([60, 120, 300, 600, 1800, 3600].indexOf(page.fl.unlock_time) < 0 && page.fl.unlock_time ? [page.fl.unlock_time] : [])
               .map(n => ({ value: n, label: page.minutes(n) }))
      onChosen: v => page.setFl("unlock_time", v)
    }
    ChoiceRow {
      visible: page.fl.deny !== 0
      title: "Counting mistakes over"
      help: "Wrong passwords only add up if they happen within this window. A typo now and another an hour later don't count together."
      value: page.fl.fail_interval
      options: [300, 900, 1800, 3600].concat([300, 900, 1800, 3600].indexOf(page.fl.fail_interval) < 0 && page.fl.fail_interval ? [page.fl.fail_interval] : [])
               .map(n => ({ value: n, label: "the last " + page.minutes(n) }))
      onChosen: v => page.setFl("fail_interval", v)
    }
    SwitchRow {
      visible: page.fl.deny !== 0
      title: "Also lock the root account"
      help: "Normally root is never locked out, so an administrator can always get in to fix things. Turning this on protects root from guessing too, at the risk of locking yourself out of recovery."
      checked: !!page.fl.even_deny_root
      onToggled: c => page.setFl("even_deny_root", c)
    }
    SettingsRow {
      title: page.faillock.deny === 0 ? "Now: never locks" : `Now: ${page.faillock.deny} tries, then a ${page.minutes(page.faillock.unlock_time || 600)} lockout`
      resettable: false
      PushButton { visible: page.flDirty; text: "Undo"; onClicked: { page.fl = Object.assign({}, page.faillock); page.flEdited = false } }
      PushButton {
        text: "Apply…"
        primary: true
        enabled: page.flDirty
        onClicked: {
          Cli.term([Paths.root + "/system/apply.sh", "--only", "faillock", "--deny", String(page.fl.deny), "--unlock-time", String(page.fl.unlock_time),
                    "--fail-interval", String(page.fl.fail_interval), "--even-deny-root", page.fl.even_deny_root ? "yes" : "no"], { hold: true })
          page.flEdited = false
          refreshTimer.restart()
        }
      }
    }
  }

  SettingsGroup {
    title: "System"
    footer: "Each opens a terminal and asks for your password."

    ButtonRow {
      title: "CPU scheduler at startup"
      subtitle: "scx_lavd in Auto mode, following the power mode (latency-focused)"
      help: "Installs HyprAzur's scx_loader config: start <b>scx_lavd</b> at boot, and in Auto mode let it follow your power mode (<i>--autopower</i>). See Power for what each scheduler does."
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
          textFormat: Text.PlainText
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
