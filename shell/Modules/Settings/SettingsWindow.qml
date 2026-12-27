import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Components
import qs.Services
import "pages.js" as Pages

// Window contents: translucent sidebar (search + pages) and the page pane.
Item {
  id: root

  property string page: ""
  property string lastPage: ""
  property string pendingAnchor: ""
  signal closeRequested()

  readonly property var info: Pages.pages[page] || {}

  // Current Hyprland values and override badges.
  Component.onCompleted: Settings.refresh()

  // Open a page (and optionally scroll to + highlight one of its rows).
  function open(id, anchor) {
    if (!Pages.has(id)) id = "appearance"
    pendingAnchor = anchor || ""
    if (id === page) { revealAnchor(); return }
    page = id
    if (!(Pages.pages[id].parent)) saveLastPage(id)
  }

  function back() {
    if (info.parent) open(info.parent, "")
  }

  // ---- remember the last page ---------------------------------------------
  FileView {
    id: uiState
    path: Paths.state + "/settings-ui.json"
    blockLoading: true
    printErrors: false
    atomicWrites: true
    onLoaded: {
      try { root.lastPage = JSON.parse(text()).page || "" }
      catch (e) { console.warn("SettingsWindow: ignoring unreadable settings-ui.json:", e) }
    }
  }
  function saveLastPage(id) {
    lastPage = id
    uiState.setText(JSON.stringify({ page: id }) + "\n")
  }

  // ---- keyboard -------------------------------------------------------------
  Shortcut { sequence: "Ctrl+F"; onActivated: sidebar.focusSearch() }
  Shortcut { sequences: ["Ctrl+W", "Ctrl+Q"]; onActivated: root.closeRequested() }
  Shortcut { sequence: "Alt+Left"; onActivated: root.back() }
  // Escape steps back out of a sub-page, then closes (fields and popups handle it first).
  Keys.onEscapePressed: info.parent ? back() : closeRequested()

  RowLayout {
    anchors.fill: parent
    spacing: 0

    Sidebar {
      id: sidebar
      Layout.preferredWidth: 252
      Layout.fillHeight: true
      current: root.info.parent || root.page
      onSelected: (id, anchor) => root.open(id, anchor)
    }

    Rectangle {
      Layout.fillWidth: true
      Layout.fillHeight: true
      color: Theme.alpha(Theme.backgroundDark, 0.97)

      Rectangle {
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: 1
        color: Theme.border
      }

      ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // Title bar: ‹ back, page title, saving indicator.
        RowLayout {
          Layout.fillWidth: true
          Layout.preferredHeight: 56
          Layout.leftMargin: 20
          Layout.rightMargin: 20
          spacing: 10

          IconButton {
            visible: !!root.info.parent
            icon: "󰅁"
            implicitWidth: 28
            implicitHeight: 28
            onClicked: root.back()
          }
          Text {
            textFormat: Text.PlainText
            Layout.fillWidth: true
            text: root.info.title || ""
            color: Theme.foreground
            elide: Text.ElideRight
            font.family: Theme.fontFamilyUi
            font.pixelSize: Theme.fontLg + 2
            font.weight: Font.Bold
          }
          Text {
            text: "Saving…"
            opacity: Settings.busy ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.anim } }
            color: Theme.foregroundDim
            font.family: Theme.fontFamilyUi
            font.pixelSize: Theme.fontXs + 1
          }
        }

        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Theme.border }

        // Notices that apply to every page.
        ColumnLayout {
          Layout.fillWidth: true
          Layout.leftMargin: 24
          Layout.rightMargin: 24
          Layout.topMargin: visible ? 14 : 0
          visible: Settings.error !== "" || Settings.warning !== "" || Settings.relogin || Settings.restartShell
          spacing: 8

          Banner {
            Layout.fillWidth: true
            visible: Settings.error !== ""
            icon: "󰀦"
            tint: Theme.red
            text: Settings.error
            onDismissed: Settings.error = ""
          }
          Banner {
            Layout.fillWidth: true
            visible: Settings.warning !== ""
            icon: "󰋼"
            text: Settings.warning
            onDismissed: Settings.warning = ""
          }
          Banner {
            Layout.fillWidth: true
            visible: Settings.restartShell
            icon: "󰑓"
            text: "Restart the shell to finish applying this change. The bar and this window reload."
            actionText: "Restart shell"
            onAction: Quickshell.execDetached(["systemd-run", "--user", "--quiet", "sh", "-c",
              'systemctl --user restart hyprazur-shell.service; sleep 1.5; "$1" settings ${2:+"$2"}', "sh", Paths.cli, root.page])
            onDismissed: Settings.restartShell = false
          }
          Banner {
            Layout.fillWidth: true
            visible: Settings.relogin
            icon: "󰍃"
            text: "Some changes take effect the next time you log in."
            actionText: "Log out"
            onAction: Cli.hyprazur(["power", "logout"])
            onDismissed: Settings.relogin = false
          }
        }

        Flickable {
          id: flick
          Layout.fillWidth: true
          Layout.fillHeight: true
          contentHeight: pageLoader.implicitHeight + 48
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          C.ScrollBar.vertical: C.ScrollBar { policy: C.ScrollBar.AsNeeded }

          Loader {
            id: pageLoader
            x: 24
            y: 20
            width: flick.width - 48
            source: root.info.source ? Qt.resolvedUrl(root.info.source) : ""
            asynchronous: false
            onLoaded: {
              flick.contentY = 0
              if (item && "nav" in item) item.nav = root
              item.width = Qt.binding(() => pageLoader.width)
              Qt.callLater(root.revealAnchor)
              fade.restart()
            }
            // A new page fades in while rising a few pixels into place.
            ParallelAnimation {
              id: fade
              NumberAnimation { target: pageLoader; property: "opacity"; from: 0; to: 1; duration: Theme.anim; easing.type: Theme.easing }
              NumberAnimation { target: pageLoader; property: "y"; from: 32; to: 20; duration: Theme.animSlow; easing.type: Theme.easing }
            }
          }
        }
      }
    }
  }

  // Scroll to the row whose `anchor` matches and flash it.
  function findAnchor(item, anchor) {
    if (!item) return null
    if (item.anchor === anchor && item.visible) return item
    for (let i = 0; i < item.children.length; i++) {
      const hit = findAnchor(item.children[i], anchor)
      if (hit) return hit
    }
    return null
  }

  // Pages fill in asynchronously (theme lists, devices), so try again while the layout settles.
  property int _revealTries: 0
  function revealAnchor() {
    _revealTries = 0
    revealTimer.restart()
  }
  Timer {
    id: revealTimer
    interval: 120
    onTriggered: {
      const anchor = root.pendingAnchor
      if (!anchor || !pageLoader.item) return
      const target = root.findAnchor(pageLoader.item, anchor)
      if (target) {
        const y = target.mapToItem(pageLoader.item, 0, 0).y
        const want = y - 60
        flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, want))
        // Stop once we got there (or the page can't scroll further).
        if (flick.contentY >= want - 1 || root._revealTries >= 6) {
          root.pendingAnchor = ""
          if (target.flash) target.flash()
          return
        }
      }
      if (++root._revealTries < 8) restart()
      else root.pendingAnchor = ""
    }
  }
}
