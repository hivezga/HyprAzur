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
  property bool showUpdates: false
  property string openSet: ""          // package set whose contents are listed
  property var pkgInfo: ({})           // name -> { description, version }

  function loadInfo(names) {
    const todo = names.filter(n => !(n in pkgInfo))
    if (!todo.length || infoQuery.running) return
    infoQuery.command = [Paths.cli, "settings", "pkg-info"].concat(todo.slice(0, 300))
    infoQuery.running = true
  }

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
    id: infoQuery
    stdout: StdioCollector { onStreamFinished: { try { page.pkgInfo = Object.assign({}, page.pkgInfo, JSON.parse(text)) } catch (e) {} } }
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
      visible: !!page.upd && (page.upd.items || []).length > 0
      title: page.showUpdates ? "Hide the list" : "Show what will be updated"
      subtitle: page.showUpdates || !page.upd ? "" : (page.upd.items || []).slice(0, 8).map(u => u.name).join(", ") + ((page.upd.items || []).length > 8 ? " …" : "")
      resettable: false
      clickable: true
      onClicked: { page.showUpdates = !page.showUpdates; if (page.showUpdates) page.loadInfo((page.upd.items || []).map(u => u.name)) }
      Glyph { text: page.showUpdates ? "󰅃" : "󰅀"; size: Theme.fontMd; color: Theme.foregroundDim }
    }
    Repeater {
      model: page.showUpdates && page.upd ? page.upd.items || [] : []
      PackageRow {
        required property var modelData
        name: modelData.name
        detail: modelData.old + "  →  " + modelData.new
        description: (page.pkgInfo[modelData.name] || {}).description || ""
        badge: modelData.source === "aur" ? "AUR" : (modelData.repo || "repo")
        badgeTint: modelData.source === "aur" ? Theme.orange : Theme.blue
      }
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
      ColumnLayout {
        id: setBlock
        required property string modelData
        required property int index
        readonly property var set: page.info.sets[modelData]
        readonly property bool open: page.openSet === modelData
        readonly property bool isRow: true
        Layout.fillWidth: true
        spacing: 0

        SettingsRow {
          anchor: "software.sets"
          separator: setBlock.index > 0
          title: ({ core: "Core", desktop: "Desktop", gaming: "Gaming", aur: "From the AUR" })[setBlock.modelData] || setBlock.modelData
          subtitle: setBlock.set.missing.length ? setBlock.set.missing.length + " of " + setBlock.set.total + " missing: " + setBlock.set.missing.join(", ") : "All " + setBlock.set.total + " installed"
          resettable: false
          clickable: true
          onClicked: {
            page.openSet = setBlock.open ? "" : setBlock.modelData
            if (!setBlock.open) page.loadInfo(setBlock.set.packages || [])
          }
          PushButton {
            visible: setBlock.set.missing.length > 0
            text: "Install…"
            onClicked: Cli.term([Paths.cli, "pkg", "install"].concat(setBlock.set.missing), { hold: true })
          }
          Glyph { text: setBlock.open ? "󰅃" : "󰅀"; size: Theme.fontMd; color: Theme.foregroundDim }
        }
        Repeater {
          model: setBlock.open ? setBlock.set.packages || [] : []
          PackageRow {
            required property string modelData
            separator: true
            readonly property bool missing: setBlock.set.missing.indexOf(modelData) >= 0
            name: modelData
            detail: missing ? "not installed" : ((page.pkgInfo[modelData] || {}).version || "")
            description: (page.pkgInfo[modelData] || {}).description || ""
            badge: missing ? "missing" : "installed"
            badgeTint: missing ? Theme.orange : Theme.green
          }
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
