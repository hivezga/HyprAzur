import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Components
import qs.Services

// One row of a SettingsGroup: [chip] title ⓘ/subtitle ............ [badges] [↺] [control]
// key: the setting this row edits (shows "reset to default" and override badges).
// help: what the setting does, shown by the ⓘ; defaults to the key's "help" in the schema.
Item {
  id: row

  property string title: ""
  property string subtitle: ""
  property string key: ""
  property string anchor: key
  property string help: key !== "" ? (Settings.spec(key).help || "") : ""
  property string icon: ""
  property color iconTint: Theme.accent
  property bool resettable: key !== ""
  property bool clickable: false
  // Extra keys this row also resets (e.g. a min/max pair).
  property var alsoResets: []
  default property alias trailing: trailingRow.data
  readonly property bool isRow: true
  signal clicked()

  readonly property var override: key !== "" ? Settings.overrides[key] : undefined
  readonly property bool isSet: key !== "" && Settings.isSet(key)

  Layout.fillWidth: true
  implicitHeight: Math.max(subtitle !== "" ? 54 : 44, content.implicitHeight + 16)
  opacity: enabled ? 1 : 0.5

  // Hairline between rows (not above the first visible one).
  readonly property bool first: {
    if (!parent) return true
    const kids = parent.children
    for (let i = 0; i < kids.length; i++) {
      if (kids[i] === row) return true
      if (kids[i].visible && kids[i].isRow) return false
    }
    return true
  }

  // Set to force the hairline above this row on/off (rows nested in a sub-layout).
  property var separator: undefined

  function flash() { flashAnim.restart() }

  Rectangle {
    anchors.fill: parent
    color: row.clickable && hover.containsMouse ? Theme.surfaceHover : "transparent"
  }

  Rectangle {
    id: flashRect
    anchors.fill: parent
    color: Theme.accent
    opacity: 0
    SequentialAnimation {
      id: flashAnim
      NumberAnimation { target: flashRect; property: "opacity"; to: 0.22; duration: 180 }
      PauseAnimation { duration: 500 }
      NumberAnimation { target: flashRect; property: "opacity"; to: 0; duration: 700 }
    }
  }

  Rectangle {
    visible: row.separator !== undefined ? row.separator : !row.first
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: row.icon !== "" ? 50 : 14
    height: 1
    color: Theme.border
  }

  MouseArea {
    id: hover
    anchors.fill: parent
    hoverEnabled: true
    enabled: row.clickable
    cursorShape: row.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
    onClicked: row.clicked()
  }

  RowLayout {
    id: content
    anchors.fill: parent
    anchors.leftMargin: 14
    anchors.rightMargin: 12
    spacing: 10

    IconChip {
      visible: row.icon !== ""
      icon: row.icon
      tint: row.iconTint
      size: 24
    }

    ColumnLayout {
      Layout.fillWidth: true
      spacing: 1
      // Title, then the ⓘ right after its text (the title elides first when space is short).
      Item {
        Layout.fillWidth: true
        implicitHeight: titleText.implicitHeight
        Text {
          textFormat: Text.PlainText
          id: titleText
          width: Math.min(implicitWidth, parent.width - (tip.visible ? tip.width + 4 : 0))
          text: row.title
          color: Theme.foreground
          elide: Text.ElideRight
          font.family: Theme.fontFamilyUi
          font.pixelSize: Theme.fontSm + 2
        }
        HelpTip {
          id: tip
          x: titleText.width + 4
          anchors.verticalCenter: titleText.verticalCenter
          text: row.help
          title: row.title
        }
      }
      Text {
        textFormat: Text.PlainText
        visible: row.subtitle !== ""
        Layout.fillWidth: true
        text: row.subtitle
        color: Theme.foregroundDim
        wrapMode: Text.Wrap
        maximumLineCount: 3
        elide: Text.ElideRight
        font.family: Theme.fontFamilyUi
        font.pixelSize: Theme.fontXs + 1
      }
    }

    // Your own config file (or a toggle) overrides this setting.
    Rectangle {
      visible: !!row.override
      implicitWidth: badge.implicitWidth + 14
      implicitHeight: 20
      radius: 10
      color: Theme.alpha(Theme.orange, 0.18)
      readonly property string source: row.override ? row.override.source : ""
      Text {
        textFormat: Text.PlainText
        id: badge
        anchors.centerIn: parent
        text: parent.source === "toggle:gaps" ? "Gaps toggled off"
            : parent.source ? "Overridden in " + parent.source.split("/").pop() : "Overridden"
        color: Theme.orange
        font.family: Theme.fontFamilyUi
        font.pixelSize: Theme.fontXs
        font.weight: Font.DemiBold
      }
      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: {
          const src = parent.source
          if (src === "toggle:gaps") Cli.hyprazur(["toggle", "gaps"])
          else if (src) Cli.launch(["xdg-open", src])
        }
      }
    }

    // Back to the default.
    Glyph {
      visible: row.resettable && row.isSet
      text: "󰑓"
      size: Theme.fontMd
      color: resetMouse.containsMouse ? Theme.accent : Theme.iconMuted
      MouseArea {
        id: resetMouse
        anchors.fill: parent
        anchors.margins: -5
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: Settings.resetMany([row.key].concat(row.alsoResets))
      }
    }

    RowLayout {
      id: trailingRow
      spacing: 8
    }
  }
}
