import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// Theme, accent, wallpaper, fonts, pointer, icons and the shell's own look.
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  property var themes: []
  property string currentTheme: ""
  property string modeFilter: "all"
  property bool showAllThemes: false
  property var cursors: []
  property var icons: []
  readonly property var filteredThemes: themes.filter(t => modeFilter === "all" || (modeFilter === "custom" ? t.custom : t.mode === modeFilter))

  // Open the theme editor on one of your themes ("" = a new theme).
  function editTheme(name) {
    ShellState.themeEditTarget = name
    page.nav.open("themeEditor", "")
  }
  readonly property int themeColumns: Math.max(3, Math.floor((width - 24) / 136))
  // Two rows unless expanded; the current theme always stays visible.
  readonly property var shownThemes: {
    if (showAllThemes || filteredThemes.length <= themeColumns * 2) return filteredThemes
    const first = filteredThemes.slice(0, themeColumns * 2)
    const cur = filteredThemes.find(t => t.name === currentTheme)
    if (cur && first.indexOf(cur) < 0) first[first.length - 1] = cur
    return first
  }

  function pretty(name) {
    return name.split(/[-_]/).map(w => w.charAt(0).toUpperCase() + w.slice(1)).join(" ")
  }

  Process {
    running: true
    command: [Paths.cli, "theme", "list", "--json"]
    stdout: StdioCollector { onStreamFinished: { try { page.themes = JSON.parse(text) } catch (e) {} } }
  }
  Process {
    running: true
    command: [Paths.cli, "settings", "list", "cursors"]
    stdout: StdioCollector { onStreamFinished: { try { page.cursors = JSON.parse(text) } catch (e) {} } }
  }
  Process {
    running: true
    command: [Paths.cli, "settings", "list", "icons"]
    stdout: StdioCollector { onStreamFinished: { try { page.icons = JSON.parse(text) } catch (e) {} } }
  }
  FileView {
    path: Paths.state + "/current/theme.name"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: page.currentTheme = text().trim()
  }

  // ---- Theme ----------------------------------------------------------------
  SettingsGroup {
    title: "Theme"
    footer: "Colors for the whole desktop: windows, the bar, terminal, GTK and Qt apps, and the lock screen."

    headerExtra: [
      Segmented {
        options: [{ value: "all", label: "All" }, { value: "dark", label: "Dark" }, { value: "light", label: "Light" }, { value: "custom", label: "Yours" }]
        value: page.modeFilter
        onActivated: v => page.modeFilter = v
      },
      PushButton {
        text: "Create…"
        icon: "󰐕"
        onClicked: page.editTheme("")
      }
    ]

    Item {
      readonly property string anchor: "appearance.theme"
      readonly property bool isRow: true
      function flash() {}
      Layout.fillWidth: true
      implicitHeight: grid.implicitHeight + 24

      GridLayout {
        id: grid
        anchors.fill: parent
        anchors.margins: 12
        columns: page.themeColumns
        columnSpacing: 12
        rowSpacing: 12

        Repeater {
          model: page.shownThemes

          Item {
            id: card
            required property var modelData
            readonly property bool current: modelData.name === page.currentTheme
            Layout.fillWidth: true
            Layout.preferredHeight: width * 0.62 + 26

            Rectangle {
              id: thumb
              width: parent.width
              height: parent.width * 0.62
              radius: Theme.radius
              color: card.modelData.colors.background
              clip: true
              border.width: card.current ? 3 : 1
              border.color: card.current ? Theme.accent : themeMouse.containsMouse ? Theme.borderStrong : Theme.border

              Image {
                anchors.fill: parent
                anchors.margins: card.current ? 3 : 1
                source: card.modelData.preview ? "file://" + card.modelData.preview : ""
                fillMode: Image.PreserveAspectCrop
                sourceSize: Qt.size(320, 200)
                asynchronous: true
              }
              // Palette strip.
              Row {
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: card.current ? 3 : 1
                height: 8
                Repeater {
                  model: ["accent", "red", "yellow", "green", "blue", "magenta"]
                  Rectangle {
                    required property string modelData
                    width: parent.width / 6
                    height: parent.height
                    color: card.modelData.colors[modelData]
                  }
                }
              }
              Rectangle {
                visible: card.current
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: 8
                width: 20
                height: 20
                radius: 10
                color: Theme.accent
                Glyph { anchors.centerIn: parent; text: "󰄬"; size: 12; color: Theme.onAccent }
              }
            }

            Text {
              anchors.top: thumb.bottom
              anchors.topMargin: 6
              anchors.horizontalCenter: parent.horizontalCenter
              width: parent.width
              horizontalAlignment: Text.AlignHCenter
              elide: Text.ElideRight
              text: page.pretty(card.modelData.name) + (card.modelData.custom ? "  ·  yours" : "")
              color: card.current ? Theme.foreground : Theme.foregroundDim
              font.family: Theme.fontFamilyUi
              font.pixelSize: Theme.fontSm + 1
              font.weight: card.current ? Font.DemiBold : Font.Normal
            }

            MouseArea {
              id: themeMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: if (!card.current) Cli.hyprazur(["theme", "set", card.modelData.name])
            }
            // Your own themes can be edited.
            Rectangle {
              visible: !!card.modelData.custom && (themeMouse.containsMouse || editMouse.containsMouse)
              anchors.top: parent.top
              anchors.left: parent.left
              anchors.margins: 8
              width: 26
              height: 26
              radius: 13
              color: editMouse.containsMouse ? Theme.accent : Theme.alpha(Theme.backgroundDarker, 0.8)
              Glyph { anchors.centerIn: parent; text: "󰏫"; size: 13; color: editMouse.containsMouse ? Theme.onAccent : Theme.foreground }
              MouseArea { id: editMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: page.editTheme(card.modelData.name) }
            }
          }
        }
      }
    }

    NavRow {
      anchor: "appearance.createTheme"
      icon: "󰏘"
      iconTint: Theme.accent
      title: "Create a theme"
      subtitle: "Your own colors — start from any theme or take them from a picture"
      onClicked: page.editTheme("")
    }
    NavRow {
      visible: page.filteredThemes.length > page.themeColumns * 2
      title: page.showAllThemes ? "Show fewer themes" : `Show all ${page.filteredThemes.length} themes`
      onClicked: page.showAllThemes = !page.showAllThemes
    }
  }

  // ---- Accent, wallpaper ------------------------------------------------------
  SettingsGroup {
    SettingsRow {
      key: "appearance.accent"
      title: "Accent color"
      subtitle: "Highlights, borders and selections. Automatic uses the theme's own."

      Repeater {
        model: [
          { value: "", color: "transparent", label: "Automatic" },
          { value: "red", color: Theme.red }, { value: "orange", color: Theme.orange },
          { value: "yellow", color: Theme.yellow }, { value: "green", color: Theme.green },
          { value: "cyan", color: Theme.cyan }, { value: "blue", color: Theme.blue },
          { value: "magenta", color: Theme.magenta }
        ]
        Rectangle {
          required property var modelData
          readonly property bool selected: (Settings.get("appearance.accent") || "") === modelData.value
          width: 22
          height: 22
          radius: 11
          color: modelData.value === "" ? Theme.surfaceRaised : modelData.color
          border.width: selected ? 2 : 1
          border.color: selected ? Theme.foreground : Theme.border
          Glyph {
            anchors.centerIn: parent
            visible: parent.modelData.value === "" || parent.selected
            text: parent.modelData.value === "" ? "󰁨" : "󰄬"
            size: 11
            color: parent.modelData.value === "" ? Theme.foreground : Theme.backgroundDarker
          }
          MouseArea {
            anchors.fill: parent
            anchors.margins: -2
            cursorShape: Qt.PointingHandCursor
            onClicked: Settings.set("appearance.accent", parent.modelData.value === "" ? null : parent.modelData.value)
          }
        }
      }
    }

    NavRow {
      anchor: "appearance.wallpaper"
      icon: "󰸉"
      iconTint: Theme.cyan
      title: "Wallpaper"
      subtitle: "Pick from this theme's wallpapers or your own"
      onClicked: page.nav.open("wallpaper", "")
    }
    SegmentedRow {
      key: "appearance.wallpaperTransition"
      title: "Wallpaper transition"
      options: [{ value: "grow", label: "Grow from the pointer" }, { value: "fade", label: "Fade" }]
    }
    SwitchRow {
      key: "appearance.followWallpaper"
      title: "Colors from the wallpaper"
      subtitle: Settings.get("appearance.followWallpaper") ? "A new wallpaper re-colors the desktop to match" : "Wallpapers don't change your theme's colors"
    }
  }

  // ---- Fonts --------------------------------------------------------------------
  SettingsGroup {
    id: fontsGroup
    title: "Fonts"
    footer: "Used by GTK and Qt apps, the shell, window tabs and (monospace) the terminal."

    readonly property var families: Qt.fontFamilies()

    ChoiceRow {
      key: "appearance.fonts.ui"
      title: "Interface font"
      searchable: true
      popupWidth: 300
      options: fontsGroup.families.map(f => ({ value: f, label: f, font: f }))
    }
    StepperRow { key: "appearance.fonts.uiSize"; title: "Interface font size" }
    ChoiceRow {
      key: "appearance.fonts.mono"
      title: "Monospace font"
      searchable: true
      popupWidth: 300
      options: fontsGroup.families.filter(f => /mono|code|nerd|courier|consol|hack|iosevka|fira|cascadia/i.test(f)).map(f => ({ value: f, label: f, font: f }))
    }
    StepperRow { key: "appearance.fonts.monoSize"; title: "Monospace font size" }
  }

  // ---- Pointer & icons -------------------------------------------------------------
  SettingsGroup {
    title: "Pointer & icons"

    ChoiceRow {
      key: "appearance.cursor.theme"
      title: "Pointer style"
      options: page.cursors.map(c => ({ value: c, label: c }))
    }
    SegmentedRow {
      key: "appearance.cursor.size"
      title: "Pointer size"
      options: [16, 24, 32, 40, 48].map(s => ({ value: s, label: String(s) }))
    }
    ChoiceRow {
      key: "appearance.iconTheme"
      title: "Icon theme"
      subtitle: "Automatic picks Papirus in the theme's light or dark variant."
      options: [{ value: "auto", label: "Automatic" }].concat(page.icons.map(i => ({ value: i, label: i })))
    }
  }

  // ---- Shell -------------------------------------------------------------------------
  SettingsGroup {
    title: "Bar, panels & menus"

    SliderRow {
      key: "appearance.shell.opacity"
      title: "Opacity"
      subtitle: "Lower shows more of the blurred desktop behind the bar and panels."
      percent: true
    }
    SliderRow {
      key: "appearance.shell.fontScale"
      title: "Text size"
      percent: true
    }
    SliderRow {
      key: "appearance.screenCorners"
      title: "Rounded screen corners"
      format: v => v > 0 ? v + " px" : "Off"
    }
  }
}
