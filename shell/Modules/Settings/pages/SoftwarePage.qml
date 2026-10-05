import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// Updates, HyprAzur migrations, package sets and finding/installing software.
// Anything that needs your password opens a terminal (never runs in the background).
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  property var info: ({ sets: {}, lastUpgrade: "", migrations: [] })
  property var upd: null
  property var results: []
  property string query: ""
  property string migrateLog: ""

  function refresh() { infoProc.running = true; updProc.running = true }
  Component.onCompleted: refresh()

  Process {
    id: infoProc
    command: [Paths.cli, "settings", "software"]
    stdout: StdioCollector { onStreamFinished: { try { page.info = JSON.parse(text) } catch (e) {} } }
  }
  Process {
    id: updProc
    command: [Paths.cli, "settings", "updates"]
    onStarted: page.upd = null
    stdout: StdioCollector { onStreamFinished: { try { page.upd = JSON.parse(text) } catch (e) { page.upd = { repo: 0, aur: 0, packages: [] } } } }
  }
  Process {
    id: searchProc
    stdout: StdioCollector { onStreamFinished: { try { page.results = JSON.parse(text) } catch (e) { page.results = [] } } }
  }
  Process {
    id: migrateProc
    command: [Paths.cli, "migrate"]
    stdout: StdioCollector { onStreamFinished: page.migrateLog = text.trim() || "Nothing to do." }
    onExited: infoProc.running = true
  }

  function search() {
    const words = query.trim().split(/\s+/).filter(w => /^[\w.+-]+$/.test(w))
    if (!words.length) { results = []; return }
    searchProc.command = [Paths.cli, "settings", "pkg-search"].concat(words)
    searchProc.running = true
  }

  SettingsGroup {
    title: "Updates"
    footer: "Updating asks for your password in a terminal. Snapper takes a snapshot first, so you can roll back from the boot menu."

    SettingsRow {
      anchor: "software.updates"
      icon: "󰚰"
      iconTint: page.upd && (page.upd.error || page.upd.repo + page.upd.aur > 0) ? Theme.orange : Theme.green
      title: !page.upd ? "Checking for updates…"
             : page.upd.error ? "Couldn't check for updates (" + page.upd.error + ")"
             : page.upd.repo + page.upd.aur === 0 ? "Everything is up to date"
             : (page.upd.repo + page.upd.aur) + " updates available" + (page.upd.aur ? ` (${page.upd.aur} from the AUR)` : "")
      subtitle: page.info.lastUpgrade ? "Last updated " + page.info.lastUpgrade : ""
      resettable: false
      PushButton { text: "Check again"; enabled: !updProc.running; onClicked: updProc.running = true }
      PushButton { text: "Update…"; primary: true; onClicked: Cli.term([Paths.cli, "update"], { hold: true }) }
    }
    SettingsRow {
      visible: !!page.upd && page.upd.packages.length > 0
      title: "Packages"
      subtitle: page.upd ? page.upd.packages.slice(0, 30).join(", ") + (page.upd.packages.length > 30 ? " …" : "") : ""
      resettable: false
    }
  }

  SettingsGroup {
    title: "HyprAzur"
    footer: page.migrateLog
    SettingsRow {
      anchor: "software.migrations"
      title: page.info.migrations.length ? page.info.migrations.length + " pending migrations" : "Migrations"
      subtitle: page.info.migrations.length ? page.info.migrations.join(", ") : "All applied. They run automatically with “Update”."
      resettable: false
      PushButton { visible: page.info.migrations.length > 0; text: "Run now"; enabled: !migrateProc.running; onClicked: migrateProc.running = true }
    }
  }

  SettingsGroup {
    title: "HyprAzur packages"
    Repeater {
      model: Object.keys(page.info.sets)
      SettingsRow {
        required property string modelData
        readonly property var set: page.info.sets[modelData]
        anchor: "software.sets"
        title: ({ core: "Core", desktop: "Desktop", gaming: "Gaming", aur: "From the AUR" })[modelData] || modelData
        subtitle: set.missing.length ? set.missing.length + " of " + set.total + " missing: " + set.missing.join(", ") : "All " + set.total + " installed"
        resettable: false
        PushButton {
          visible: set.missing.length > 0
          text: "Install…"
          onClicked: Cli.term([Paths.cli, "pkg", "install"].concat(set.missing), { hold: true })
        }
      }
    }
  }

  SettingsGroup {
    title: "Find software"
    footer: "Searches the CachyOS/Arch repositories and the AUR. AUR packages are built from community scripts — check them before installing."

    SettingsRow {
      anchor: "software.search"
      title: "Search"
      resettable: false
      TextField {
        Layout.preferredWidth: 300
        placeholder: "Package name or keywords, then Enter"
        onTextChanged: page.query = text
        onCommitted: page.search()
      }
      PushButton { text: searchProc.running ? "Searching…" : "Search"; enabled: !searchProc.running; onClicked: page.search() }
    }
    Repeater {
      model: page.results
      SettingsRow {
        required property var modelData
        title: modelData.name + "  ·  " + modelData.version
        subtitle: modelData.description
        resettable: false
        Rectangle {
          implicitWidth: repoText.implicitWidth + 12
          implicitHeight: 18
          radius: 9
          color: modelData.repo === "aur" ? Theme.alpha(Theme.orange, 0.2) : Theme.alpha(Theme.blue, 0.2)
          Text {
            id: repoText
            anchors.centerIn: parent
            text: modelData.repo
            color: modelData.repo === "aur" ? Theme.orange : Theme.blue
            font.family: Theme.fontFamilyUi
            font.pixelSize: Theme.fontXs
          }
        }
        PushButton {
          text: modelData.installed ? "Remove…" : "Install…"
          destructive: modelData.installed
          onClicked: Cli.term([Paths.cli, "pkg", modelData.installed ? "remove" : "install", modelData.name], { hold: true })
        }
      }
    }
  }
}
