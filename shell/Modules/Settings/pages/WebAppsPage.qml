import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// Web apps: websites as their own apps — own window without tabs, a launcher
// entry and icon (core/src/webapps.rs, Chromium's --app mode).
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  property var apps: []
  property var browserInfo: ({})
  property string busyId: ""
  property string message: ""
  property string armed: ""              // web app waiting for a confirming Remove

  // One click: name, address, icon (dashboard-icons slug).
  readonly property var popular: [
    { name: "WhatsApp", url: "https://web.whatsapp.com", icon: "whatsapp" },
    { name: "YouTube", url: "https://www.youtube.com", icon: "youtube" },
    { name: "YouTube Music", url: "https://music.youtube.com", icon: "youtube-music" },
    { name: "Gmail", url: "https://mail.google.com", icon: "gmail" },
    { name: "Google Calendar", url: "https://calendar.google.com", icon: "google-calendar" },
    { name: "Google Drive", url: "https://drive.google.com", icon: "google-drive" },
    { name: "Google Photos", url: "https://photos.google.com", icon: "google-photos" },
    { name: "Discord", url: "https://discord.com/app", icon: "discord" },
    { name: "Spotify", url: "https://open.spotify.com", icon: "spotify" },
    { name: "Netflix", url: "https://www.netflix.com", icon: "netflix" },
    { name: "Telegram", url: "https://web.telegram.org", icon: "telegram" },
    { name: "ChatGPT", url: "https://chatgpt.com", icon: "chatgpt" },
    { name: "Claude", url: "https://claude.ai", icon: "claude-ai" },
    { name: "Notion", url: "https://www.notion.so", icon: "notion" },
    { name: "GitHub", url: "https://github.com", icon: "github" },
    { name: "Figma", url: "https://www.figma.com", icon: "figma" },
    { name: "Outlook", url: "https://outlook.live.com/mail", icon: "microsoft-outlook" },
    { name: "Teams", url: "https://teams.microsoft.com", icon: "microsoft-teams" },
    { name: "Slack", url: "https://app.slack.com/client", icon: "slack" },
    { name: "X", url: "https://x.com", icon: "x" },
    { name: "Proton Mail", url: "https://mail.proton.me", icon: "proton-mail" },
    { name: "Twitch", url: "https://www.twitch.tv", icon: "" }
  ]

  property string newName: ""
  property string newUrl: ""
  property bool newSeparate: false
  property string newIcon: ""

  function idOf(name) { return name.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "") }
  function installed(name) { return apps.some(a => a.id === idOf(name)) }
  function refresh() { listProc.running = true }

  function add(name, url, icon, separate) {
    if (addProc.running) return
    busyId = idOf(name)
    message = ""
    addProc.command = [Paths.cli, "webapp", "add", name, url].concat(icon ? ["--icon", icon] : [], separate ? ["--separate-profile"] : [])
    addProc.running = true
  }

  Component.onCompleted: { refresh(); browserProc.running = true }

  Process {
    id: listProc
    command: [Paths.cli, "webapp", "list"]
    stdout: StdioCollector { onStreamFinished: { try { page.apps = JSON.parse(text) } catch (e) {} } }
  }
  Process {
    id: browserProc
    command: [Paths.cli, "webapp", "browser"]
    stdout: StdioCollector { onStreamFinished: { try { page.browserInfo = JSON.parse(text) } catch (e) {} } }
  }
  Process {
    id: addProc
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const r = JSON.parse(text)
          page.message = r.ok ? "Added — find it in the launcher (SUPER + SPACE)." : (r.error || "Couldn't add it.")
          if (r.ok) { page.newName = ""; page.newUrl = ""; page.newIcon = ""; page.newSeparate = false }
        } catch (e) { page.message = "Couldn't add it." }
        page.busyId = ""
        page.refresh()
      }
    }
  }
  Process {
    id: removeProc
    onExited: { page.armed = ""; page.refresh() }
  }
  Process {
    id: iconPicker
    command: ["zenity", "--file-selection", "--title=An icon for the web app", "--file-filter=Images | *.png *.svg *.jpg *.jpeg *.webp"]
    stdout: StdioCollector { onStreamFinished: { const f = text.trim(); if (f) page.newIcon = f } }
  }

  Banner {
    Layout.fillWidth: true
    visible: page.browserInfo.command === undefined && !browserProc.running
    icon: "󰀦"
    tint: Theme.orange
    text: "Web apps need a Chromium-based browser (Chromium, Chrome, Brave, Edge or Vivaldi). Install one under Software & Updates."
  }
  Banner {
    Layout.fillWidth: true
    visible: page.message !== ""
    icon: "󰋼"
    text: page.message
  }

  // ---- popular -------------------------------------------------------------------
  SettingsGroup {
    title: "Popular"
    help: "A web app is a website in its own window — no tabs or address bar — with its own icon in the launcher, the bar and the window switcher. It uses " + (page.browserInfo.name || "your browser") + ", so you stay logged in where you already are."
    Item {
      readonly property bool isRow: true
      readonly property string anchor: "webapps.popular"
      Layout.fillWidth: true
      implicitHeight: flow.implicitHeight + 24
      Flow {
        id: flow
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 12
        spacing: 8
        Repeater {
          model: page.popular
          Rectangle {
            id: tile
            required property var modelData
            readonly property bool done: page.installed(modelData.name)
            readonly property bool working: page.busyId === page.idOf(modelData.name)
            width: 112
            height: 96
            radius: Theme.radius + 2
            color: tileMouse.containsMouse && !done ? Theme.alpha(Theme.foreground, 0.1) : Theme.alpha(Theme.foreground, 0.05)
            border.width: done ? 1 : 0
            border.color: Theme.alpha(Theme.green, 0.5)
            Behavior on color { ColorAnimation { duration: Theme.animFast } }
            scale: tileMouse.pressed ? 0.96 : 1
            Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Theme.easingEmphasized; easing.overshoot: Theme.overshoot } }

            ColumnLayout {
              anchors.centerIn: parent
              spacing: 8
              Item {
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: 40
                implicitHeight: 40
                Image {
                  id: img
                  anchors.fill: parent
                  source: tile.modelData.icon ? "https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/png/" + tile.modelData.icon + ".png" : ""
                  sourceSize: Qt.size(80, 80)
                  fillMode: Image.PreserveAspectFit
                  asynchronous: true
                  opacity: tile.working ? 0.3 : 1
                }
                Glyph { anchors.centerIn: parent; visible: img.status !== Image.Ready; text: "󰖟"; size: 26; color: Theme.foregroundDim }
                Rectangle {
                  visible: tile.done
                  anchors.right: parent.right
                  anchors.bottom: parent.bottom
                  anchors.margins: -4
                  width: 18; height: 18; radius: 9
                  color: Theme.green
                  Glyph { anchors.centerIn: parent; text: "󰄬"; size: 11; color: Theme.onAccent }
                }
              }
              StyledText {
                Layout.alignment: Qt.AlignHCenter
                Layout.maximumWidth: 100
                text: tile.working ? "Adding…" : tile.modelData.name
                font.pixelSize: Theme.fontSm
                color: tile.done ? Theme.foregroundDim : Theme.foreground
              }
            }
            MouseArea {
              id: tileMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: tile.done ? Qt.ArrowCursor : Qt.PointingHandCursor
              onClicked: if (!tile.done) page.add(tile.modelData.name, tile.modelData.url, tile.modelData.icon, false)
            }
          }
        }
      }
    }
  }

  // ---- any site ------------------------------------------------------------------
  SettingsGroup {
    title: "Add any website"
    TextRow {
      anchor: "webapps.add"
      title: "Name"
      value: page.newName
      placeholder: "e.g. My bank"
      onCommitted: t => page.newName = t
    }
    TextRow {
      title: "Address"
      value: page.newUrl
      placeholder: "https://example.com"
      mono: true
      fieldWidth: 300
      onCommitted: t => page.newUrl = t
    }
    SettingsRow {
      title: "Icon"
      subtitle: page.newIcon ? page.newIcon.split("/").pop() : "Found automatically from the site"
      resettable: false
      PushButton { visible: page.newIcon !== ""; text: "Automatic"; onClicked: page.newIcon = "" }
      PushButton { text: "Choose…"; onClicked: iconPicker.running = true }
    }
    SwitchRow {
      title: "Separate login"
      help: "Gives this web app its own cookies and logins, apart from your browser — for a second account (another WhatsApp or Gmail) or to keep a site isolated. You'll sign in once inside the app."
      checked: page.newSeparate
      onToggled: c => page.newSeparate = c
    }
    SettingsRow {
      title: ""
      resettable: false
      PushButton {
        text: addProc.running && page.busyId === page.idOf(page.newName) ? "Adding…" : "Add web app"
        primary: true
        enabled: page.newName.trim() !== "" && page.newUrl.trim() !== "" && !addProc.running
        onClicked: page.add(page.newName.trim(), page.newUrl.trim(), page.newIcon, page.newSeparate)
      }
    }
  }

  // ---- yours -----------------------------------------------------------------------
  SettingsGroup {
    title: "Your web apps"
    footer: page.apps.length ? "Each is a launcher entry in ~/.local/share/applications (hyprazur-webapp-*.desktop)." : ""
    InfoRow { visible: page.apps.length === 0; title: "None yet — pick one above"; value: "" }
    Repeater {
      model: page.apps
      SettingsRow {
        required property var modelData
        anchor: "webapps.list"
        title: modelData.name
        subtitle: modelData.url + (modelData.separateProfile ? "  ·  separate login" : "")
        resettable: false
        IconImage {
          Layout.preferredWidth: 24
          Layout.preferredHeight: 24
          implicitSize: 24
          source: modelData.icon.startsWith("/") ? "file://" + modelData.icon : Quickshell.iconPath(modelData.icon, true)
        }
        PushButton { text: "Open"; onClicked: Cli.hyprazur(["webapp", "open", modelData.id]) }
        PushButton {
          text: page.armed === modelData.id ? (modelData.separateProfile ? "Remove + its logins?" : "Really remove?") : "Remove"
          destructive: true
          onClicked: {
            if (page.armed !== modelData.id) { page.armed = modelData.id; disarm.restart(); return }
            removeProc.command = [Paths.cli, "webapp", "remove", modelData.id]
            removeProc.running = true
          }
        }
      }
    }
  }
  Timer { id: disarm; interval: 3000; onTriggered: page.armed = "" }
}
