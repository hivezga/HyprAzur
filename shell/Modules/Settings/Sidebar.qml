import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Layouts
import Quickshell.Io
import qs.Commons
import qs.Components
import qs.Services
import "pages.js" as Pages

// Search field, your account and "current look" cards, and the page list (or search results).
Rectangle {
  id: root

  property string current: ""
  signal selected(string id, string anchor)

  readonly property string query: searchInput.text
  readonly property var results: Pages.search(query, k => (Config.schema[k] || {}).help || "")
  readonly property bool searching: query.trim() !== ""
  property int highlighted: 0
  property string themeName: ""

  function focusSearch() {
    searchInput.forceActiveFocus()
    searchInput.selectAll()
  }

  function chipColor(name) {
    return Theme[name] !== undefined ? Theme[name] : Theme.accent
  }

  function pretty(name) {
    return name.split(/[-_]/).map(w => w.charAt(0).toUpperCase() + w.slice(1)).join(" ")
  }

  color: Theme.alpha(Theme.background, Math.min(0.9, Theme.surfaceOpacity))
  onQueryChanged: highlighted = 0

  FileView {
    path: Paths.state + "/current/theme.name"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.themeName = text().trim()
  }

  ColumnLayout {
    anchors.fill: parent
    anchors.topMargin: 14
    anchors.leftMargin: 12
    anchors.rightMargin: 12
    anchors.bottomMargin: 12
    spacing: 10

    // Search.
    Rectangle {
      Layout.fillWidth: true
      Layout.preferredHeight: 32
      radius: Theme.radiusSm + 2
      color: Theme.alpha(Theme.foreground, 0.08)
      border.width: 1
      border.color: searchInput.activeFocus ? Theme.borderStrong : "transparent"

      Glyph {
        id: searchIcon
        anchors.left: parent.left
        anchors.leftMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        text: "󰍉"
        size: Theme.fontMd
        color: Theme.foregroundDim
      }
      TextInput {
        id: searchInput
        anchors.left: searchIcon.right
        anchors.leftMargin: 8
        anchors.right: clear.left
        anchors.rightMargin: 4
        anchors.verticalCenter: parent.verticalCenter
        color: Theme.foreground
        selectionColor: Theme.selection
        font.family: Theme.fontFamilyUi
        font.pixelSize: Theme.fontSm + 2
        clip: true
        Text {
          anchors.fill: parent
          verticalAlignment: Text.AlignVCenter
          text: "Search"
          color: Theme.textMuted
          font: searchInput.font
          visible: !searchInput.text && !searchInput.preeditText
        }
        Keys.onEscapePressed: { text = ""; focus = false }
        Keys.onDownPressed: root.highlighted = Math.min(root.highlighted + 1, root.results.length - 1)
        Keys.onUpPressed: root.highlighted = Math.max(root.highlighted - 1, 0)
        onAccepted: {
          const r = root.results[root.highlighted]
          if (r) root.selected(r.page, r.anchor)
        }
      }
      Glyph {
        id: clear
        visible: searchInput.text !== ""
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        text: "󰅙"
        size: Theme.fontMd
        color: Theme.foregroundDim
        MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: searchInput.text = "" }
      }
    }

    // You: picture and name, opens Your Account.
    Rectangle {
      visible: !root.searching
      Layout.fillWidth: true
      Layout.preferredHeight: 62
      radius: Theme.radius
      color: root.current === "account" ? Theme.alpha(Theme.accent, 0.22) : accountMouse.containsMouse ? Theme.surfaceHover : "transparent"

      RowLayout {
        anchors.fill: parent
        anchors.margins: 8
        spacing: 10
        Avatar { size: 46 }
        ColumnLayout {
          Layout.fillWidth: true
          spacing: 0
          Text {
            textFormat: Text.PlainText
            Layout.fillWidth: true
            text: Account.name
            color: Theme.foreground
            elide: Text.ElideRight
            font.family: Theme.fontFamilyUi
            font.pixelSize: Theme.fontMd
            font.weight: Font.DemiBold
          }
          Text {
            text: "Your account"
            color: Theme.foregroundDim
            font.family: Theme.fontFamilyUi
            font.pixelSize: Theme.fontXs + 1
          }
        }
      }
      MouseArea { id: accountMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.selected("account", "") }
    }

    // The current look: wallpaper + theme, opens Appearance.
    Rectangle {
      visible: !root.searching
      Layout.fillWidth: true
      Layout.preferredHeight: 62
      radius: Theme.radius
      color: cardMouse.containsMouse ? Theme.surfaceHover : "transparent"

      RowLayout {
        anchors.fill: parent
        anchors.margins: 8
        spacing: 10

        Rectangle {
          Layout.preferredWidth: 46
          Layout.preferredHeight: 46
          radius: 23
          color: Theme.surfaceRaised
          clip: true
          Image {
            anchors.fill: parent
            source: "file://" + Paths.background
            fillMode: Image.PreserveAspectCrop
            sourceSize: Qt.size(96, 96)
            asynchronous: true
            cache: false
            layer.enabled: true
          }
          border.width: 2
          border.color: Theme.accent
        }
        ColumnLayout {
          Layout.fillWidth: true
          spacing: 0
          Text {
            textFormat: Text.PlainText
            Layout.fillWidth: true
            text: root.themeName ? root.pretty(root.themeName) : "HyprAzur"
            color: Theme.foreground
            elide: Text.ElideRight
            font.family: Theme.fontFamilyUi
            font.pixelSize: Theme.fontMd
            font.weight: Font.DemiBold
          }
          Text {
            text: "Theme & wallpaper"
            color: Theme.foregroundDim
            font.family: Theme.fontFamilyUi
            font.pixelSize: Theme.fontXs + 1
          }
        }
      }
      MouseArea { id: cardMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.selected("appearance", "") }
    }

    // Pages, or search results.
    ListView {
      id: list
      Layout.fillWidth: true
      Layout.fillHeight: true
      clip: true
      spacing: 2
      boundsBehavior: Flickable.StopAtBounds
      model: root.searching ? root.results : Pages.sidebar()
      C.ScrollBar.vertical: C.ScrollBar { policy: C.ScrollBar.AsNeeded }

      delegate: Item {
        id: entry
        required property var modelData
        required property int index
        readonly property bool isSep: !root.searching && modelData.kind === "sep"
        readonly property string pageId: root.searching ? modelData.page : modelData.id
        readonly property var page: Pages.pages[pageId] || {}
        readonly property bool active: root.searching ? index === root.highlighted : pageId === root.current

        width: ListView.view.width
        height: isSep ? 11 : root.searching ? 44 : 32

        Rectangle {
          visible: entry.isSep
          anchors.centerIn: parent
          width: parent.width - 16
          height: 1
          color: Theme.border
        }

        Rectangle {
          visible: !entry.isSep
          anchors.fill: parent
          radius: Theme.radiusSm + 1
          color: entry.active ? Theme.alpha(Theme.accent, root.searching ? 0.3 : 0.9)
               : itemMouse.containsMouse ? Theme.surfaceHover : "transparent"
          Behavior on color { ColorAnimation { duration: Theme.animFast } }

          RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 6
            anchors.rightMargin: 8
            spacing: 10

            IconChip {
              icon: entry.page.icon || ""
              tint: root.chipColor(entry.page.chip || "accent")
              size: 22
            }
            ColumnLayout {
              Layout.fillWidth: true
              spacing: 0
              Text {
                textFormat: Text.PlainText
                Layout.fillWidth: true
                text: root.searching ? entry.modelData.label : (entry.page.title || "")
                elide: Text.ElideRight
                color: entry.active && !root.searching ? Theme.onAccent : Theme.foreground
                font.family: Theme.fontFamilyUi
                font.pixelSize: Theme.fontSm + 2
                font.weight: entry.active ? Font.DemiBold : Font.Normal
              }
              Text {
                textFormat: Text.PlainText
                visible: root.searching && entry.modelData.anchor !== ""
                Layout.fillWidth: true
                text: (Pages.pages[entry.page.parent] ? Pages.pages[entry.page.parent].title + " › " : "") + (entry.page.title || "")
                elide: Text.ElideRight
                color: Theme.foregroundDim
                font.family: Theme.fontFamilyUi
                font.pixelSize: Theme.fontXs + 1
              }
            }
          }

          MouseArea {
            id: itemMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.selected(entry.pageId, root.searching ? entry.modelData.anchor : "")
          }
        }
      }

      Text {
        anchors.centerIn: parent
        visible: root.searching && root.results.length === 0
        text: "No results"
        color: Theme.foregroundDim
        font.family: Theme.fontFamilyUi
        font.pixelSize: Theme.fontSm + 1
      }
    }
  }
}
