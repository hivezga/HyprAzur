import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// Create or edit one of your own themes: start from any theme or a picture,
// adjust every color with a live preview, save it to ~/.config/hyprazur/themes.
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  // The theme being edited ("" = a new one), set by Appearance before opening this page.
  readonly property string editing: ShellState.themeEditTarget
  property string name: ""
  property string base: ""             // theme the colors (and wallpapers) came from
  property string picture: ""          // picture the palette came from (added as a wallpaper on save)
  property var c: ({})                 // the palette being edited
  property var themes: []
  property string status: ""
  property bool busy: saveProc.running || wallProc.running || applyProc.running || imageProc.running

  readonly property string slug: isNew ? name.toLowerCase().trim().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "").slice(0, 40) : editing
  readonly property bool isNew: editing === ""
  readonly property bool nameTaken: isNew && themes.some(t => t.name === slug)
  readonly property bool canSave: slug !== "" && !nameTaken && !busy && !!c.background

  // Colors you can set, grouped, with what each one is used for.
  readonly property var groups: [
    { title: "Basics", keys: [
      ["background", "Background", "Window and panel backgrounds."],
      ["foreground", "Text", "Main text color."],
      ["accent", "Accent", "Highlights: the focused window's border, selections, switches, active workspace."]] },
    { title: "Shades", help: "Variations of the background and text for surfaces and secondary text. Leave them as they are and they follow the background.", keys: [
      ["lighter_background", "Raised surfaces", "Cards, inputs and hover states sitting on the background."],
      ["dark_background", "Sunken surfaces", "The bar's inset areas, panels and dark backdrops."],
      ["darker_background", "Deepest", "The darkest backdrop (behind dialogs, the lock screen)."],
      ["selection", "Selection", "Selected text and items."],
      ["light_foreground", "Secondary text", "Subtitles, hints and less important text."],
      ["muted", "Muted", "Disabled items and the faintest details."]] },
    { title: "Colors", help: "The terminal's colors, and what apps use for errors (red), warnings (yellow/orange), success (green) and links (blue).", keys: [
      ["red", "Red", ""], ["orange", "Orange", ""], ["yellow", "Yellow", ""], ["green", "Green", ""],
      ["cyan", "Cyan", ""], ["blue", "Blue", ""], ["magenta", "Magenta", ""]] }
  ]
  readonly property var keys: ["mode", "accent", "selection", "muted", "background", "dark_background", "darker_background",
                               "lighter_background", "foreground", "light_foreground", "red", "orange", "yellow", "green", "cyan", "blue", "magenta"]
  readonly property var suggestions: ["background", "foreground", "accent", "red", "orange", "yellow", "green", "cyan", "blue", "magenta"].map(k => c[k]).filter(x => x)

  function pretty(n) { return n.split(/[-_]/).map(w => w.charAt(0).toUpperCase() + w.slice(1)).join(" ") }
  function set(key, value) { const n = Object.assign({}, c); n[key] = value; c = n }
  function load(theme) {
    colorsProc.command = [Paths.cli, "theme", "colors", theme]
    colorsProc.running = true
  }

  Component.onCompleted: {
    listProc.running = true
    if (isNew) { name = ""; base = currentFile.text().trim() || "everforest"; load(base) }
    else { name = pretty(editing); base = editing; load(editing) }
  }

  FileView { id: currentFile; path: Paths.state + "/current/theme.name"; blockLoading: true; printErrors: false }
  Process {
    id: listProc
    command: [Paths.cli, "theme", "list", "--json"]
    stdout: StdioCollector { onStreamFinished: { try { page.themes = JSON.parse(text) } catch (e) {} } }
  }
  Process {
    id: colorsProc
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const all = JSON.parse(text)
          const out = {}
          for (const k of page.keys) if (all[k]) out[k] = all[k]
          page.c = out
        } catch (e) {}
      }
    }
  }
  Process {
    id: picker
    command: ["zenity", "--file-selection", "--title=A picture to take the colors from", "--file-filter=Images | *.png *.jpg *.jpeg *.webp"]
    stdout: StdioCollector { onStreamFinished: { const f = text.trim(); if (f) { page.picture = f; imageProc.command = [Paths.cli, "theme", "from-image", f, page.c.mode || "dark"]; imageProc.running = true } } }
  }
  Process {
    id: imageProc
    stdout: StdioCollector { onStreamFinished: { try { page.c = JSON.parse(text); page.status = "Colors taken from the picture — adjust anything you like." } catch (e) { page.status = "Couldn't read that picture." } } }
  }
  Process {
    id: wallPicker
    command: ["zenity", "--file-selection", "--multiple", "--separator=\n", "--title=Wallpapers for this theme", "--file-filter=Images | *.png *.jpg *.jpeg *.webp *.jxl"]
    stdout: StdioCollector {
      onStreamFinished: {
        const files = text.split("\n").map(s => s.trim()).filter(s => s)
        if (!files.length) return
        wallProc.command = [Paths.cli, "theme", "add-wallpaper", page.slug].concat(files)
        wallProc.running = true
      }
    }
  }

  // Save → (picture as wallpaper) → (apply).
  property bool applyAfter: false
  Process {
    id: saveProc
    stderr: StdioCollector { id: saveErr }
    onExited: code => {
      if (code !== 0) { page.status = saveErr.text.replace(/^hyprazur: /, "").trim() || "Couldn't save the theme."; return }
      ShellState.themeEditTarget = page.slug
      listProc.running = true
      if (page.picture) {
        wallProc.command = [Paths.cli, "theme", "add-wallpaper", page.slug, page.picture]
        page.picture = ""
        wallProc.running = true
      } else page.afterSave()
    }
  }
  Process {
    id: wallProc
    onExited: { page.status = "Wallpaper added."; if (!saveProc.running) page.afterSave() }
  }
  Process {
    id: applyProc
    onExited: page.status = "Saved and applied."
  }
  function afterSave() {
    if (applyAfter) { applyAfter = false; applyProc.command = [Paths.cli, "theme", "set", slug]; applyProc.running = true }
    else status = "Saved. It's in the theme list under Appearance."
  }
  function save(apply) {
    applyAfter = apply
    status = "Saving…"
    saveProc.command = [Paths.cli, "theme", "save", slug, JSON.stringify(c)].concat(base && base !== slug ? ["--from", base] : [])
    saveProc.running = true
  }
  Process {
    id: deleteProc
    onExited: { ShellState.themeEditTarget = ""; page.nav.open("appearance", "appearance.theme") }
  }

  // ---- preview ------------------------------------------------------------------
  Rectangle {
    id: preview
    Layout.fillWidth: true
    implicitHeight: 250
    radius: Theme.radiusLg
    color: page.c.background || "#222222"
    border.width: 1
    border.color: Theme.border
    clip: true
    Behavior on color { ColorAnimation { duration: Theme.anim } }

    readonly property color bg: page.c.background || "#222"
    readonly property color fg: page.c.foreground || "#ddd"
    readonly property color dim: page.c.light_foreground || "#999"
    readonly property color acc: page.c.accent || "#7aa2f7"

    // A bar.
    Rectangle {
      x: 12; y: 10
      width: parent.width - 24; height: 28
      radius: 10
      color: page.c.dark_background || "#111"
      Row {
        anchors.verticalCenter: parent.verticalCenter
        x: 10
        spacing: 6
        Repeater { model: 4; Rectangle { width: index === 0 ? 22 : 9; height: 9; radius: 5; color: index === 0 ? preview.acc : Theme.alpha(preview.fg, 0.35) } }
      }
      Text { anchors.centerIn: parent; text: "Tue 6 Oct  12:30"; color: preview.fg; font.family: Theme.fontFamilyUi; font.pixelSize: 11; font.weight: Font.DemiBold }
      Row {
        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
        anchors.rightMargin: 10
        spacing: 8
        Repeater { model: ["󰖩", "󰕾", "󰂚"]; Glyph { required property string modelData; text: modelData; size: 12; color: preview.fg } }
      }
    }

    // A focused window and a terminal.
    Rectangle {
      x: 12; y: 48
      width: parent.width * 0.52; height: parent.height - 60
      radius: 10
      color: page.c.lighter_background || "#333"
      border.width: 2
      border.color: preview.acc
      Column {
        x: 14; y: 12
        width: parent.width - 28
        spacing: 7
        Text { text: "Settings"; color: preview.fg; font.family: Theme.fontFamilyUi; font.pixelSize: 15; font.weight: Font.Bold }
        Text { text: "Text you read every day looks like this."; color: preview.fg; font.family: Theme.fontFamilyUi; font.pixelSize: 12; width: parent.width; elide: Text.ElideRight }
        Text { text: "Secondary text, hints and subtitles."; color: preview.dim; font.family: Theme.fontFamilyUi; font.pixelSize: 11; width: parent.width; elide: Text.ElideRight }
        Rectangle {
          width: parent.width; height: 26; radius: 6
          color: page.c.selection || "#444"
          Text { x: 8; anchors.verticalCenter: parent.verticalCenter; text: "Selected item"; color: preview.fg; font.family: Theme.fontFamilyUi; font.pixelSize: 11 }
        }
        Row {
          spacing: 8
          Rectangle { width: 70; height: 24; radius: 12; color: preview.acc; Text { anchors.centerIn: parent; text: "Save"; color: page.c.darker_background || "#000"; font.family: Theme.fontFamilyUi; font.pixelSize: 11; font.weight: Font.DemiBold } }
          Rectangle { width: 38; height: 20; radius: 10; y: 2; color: preview.acc; Rectangle { x: 20; y: 3; width: 14; height: 14; radius: 7; color: page.c.darker_background || "#000" } }
          Text { anchors.verticalCenter: parent.verticalCenter; text: "Disabled"; color: page.c.muted || "#666"; font.family: Theme.fontFamilyUi; font.pixelSize: 11 }
        }
      }
    }
    Rectangle {
      x: parent.width * 0.52 + 20; y: 48
      width: parent.width * 0.48 - 32; height: parent.height - 60
      radius: 10
      color: page.c.darker_background || "#000"
      Column {
        x: 12; y: 10
        spacing: 4
        Repeater {
          model: [
            [["~ ", "blue"], ["❯ ", "green"], ["hyprazur theme save", "fg"]],
            [["error: ", "red"], ["something failed", "fg"]],
            [["warning: ", "yellow"], ["check this", "fg"]],
            [["note: ", "orange"], ["almost there", "dim"]],
            [["✓ ", "green"], ["all good", "fg"]],
            [["link ", "cyan"], ["string ", "magenta"], ["value", "blue"]]
          ]
          Row {
            required property var modelData
            Repeater {
              model: parent.modelData
              Text {
                required property var modelData
                text: modelData[0]
                color: modelData[1] === "fg" ? preview.fg : modelData[1] === "dim" ? preview.dim : (page.c[modelData[1]] || preview.fg)
                font.family: Theme.fontFamily
                font.pixelSize: 11
              }
            }
          }
        }
      }
    }
  }

  Banner {
    Layout.fillWidth: true
    visible: page.status !== ""
    icon: "󰋼"
    text: page.status
  }

  // ---- identity -----------------------------------------------------------------
  SettingsGroup {
    title: page.isNew ? "New theme" : "Editing " + page.pretty(page.editing)

    TextRow {
      visible: page.isNew
      anchor: "theme.name"
      title: "Name"
      subtitle: page.nameTaken ? "There's already a theme called that" : page.slug ? "Saved as " + page.slug : ""
      value: page.name
      placeholder: "My theme"
      onCommitted: t => page.name = t
    }
    ChoiceRow {
      title: "Start from"
      help: "Copies another theme's colors (and borrows its wallpapers until you add your own). Changes you made here are replaced."
      value: page.base
      searchable: true
      options: page.themes.map(t => ({ value: t.name, label: page.pretty(t.name) + (t.custom ? "  (yours)" : ""), sublabel: t.mode }))
      onChosen: v => { page.base = v; page.picture = ""; page.load(v) }
    }
    ButtonRow {
      title: "Take the colors from a picture"
      help: "Picks a background, text, accent and all the colors from an image — a wallpaper you love, a photo, album art. The picture becomes the theme's wallpaper."
      subtitle: page.picture ? page.picture.split("/").pop() : "Any image; dark or light follows the setting below"
      buttonText: imageProc.running ? "Reading…" : "Choose…"
      onPressed: picker.running = true
    }
    SegmentedRow {
      title: "Style"
      help: "Dark or light: apps, GTK/Qt and icons follow it. Switching doesn't change your colors — pick a matching starting theme, or take the colors from a picture again."
      value: page.c.mode || "dark"
      options: [{ value: "dark", label: "Dark" }, { value: "light", label: "Light" }]
      onChosen: v => page.set("mode", v)
    }
  }

  // ---- colors -------------------------------------------------------------------
  Repeater {
    model: page.groups
    SettingsGroup {
      id: grp
      required property var modelData
      title: modelData.title
      help: modelData.help || ""
      Repeater {
        model: grp.modelData.keys
        SettingsRow {
          required property var modelData
          title: modelData[1]
          help: modelData[2]
          resettable: false
          Text {
            text: page.c[modelData[0]] || ""
            color: Theme.foregroundDim
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSm
          }
          ColorSwatch {
            value: page.c[modelData[0]] || "#888888"
            suggestions: page.suggestions
            onPicked: hex => page.set(modelData[0], hex)
          }
        }
      }
    }
  }

  // ---- save -----------------------------------------------------------------------
  SettingsGroup {
    footer: "Your themes live in ~/.config/hyprazur/themes/" + (page.slug || "…") + " — colors.toml plus a backgrounds folder."
    ButtonRow {
      visible: !page.isNew
      title: "Wallpapers"
      subtitle: "Add pictures to this theme (they show in the wallpaper picker while it's in use)"
      buttonText: wallProc.running ? "Adding…" : "Add…"
      onPressed: wallPicker.running = true
    }
    SettingsRow {
      title: page.isNew ? "Create the theme" : "Save changes"
      resettable: false
      PushButton {
        visible: !page.isNew
        text: "Delete"
        destructive: true
        enabled: !page.busy
        onClicked: { deleteProc.command = [Paths.cli, "theme", "delete", page.editing]; deleteProc.running = true }
      }
      PushButton { text: "Save"; enabled: page.canSave; onClicked: page.save(false) }
      PushButton { text: "Save & use"; primary: true; enabled: page.canSave; onClicked: page.save(true) }
    }
  }
}
