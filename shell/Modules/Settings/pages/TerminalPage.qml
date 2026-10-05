import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// kitty's look and the fish shell's extras.
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  readonly property bool isKitty: Settings.get("apps.terminal") === "kitty"
  readonly property var abbrs: Settings.get("terminal.fish.abbrs") || ({})
  property string loginShell: ""
  property string newAbbr: ""
  property string newExpansion: ""

  Process {
    running: true
    command: ["sh", "-c", "getent passwd \"$USER\" | cut -d: -f7"]
    stdout: StdioCollector { onStreamFinished: page.loginShell = text.trim() }
  }

  SettingsGroup {
    title: "Terminal (kitty)"
    footer: page.isKitty ? "Changes reach open kitty windows right away." : "Your terminal is " + Settings.get("apps.terminal") + "; these options only apply to kitty."

    ChoiceRow {
      key: "terminal.kitty.fontFamily"
      title: "Font"
      searchable: true
      popupWidth: 300
      options: [{ value: "", label: "Same as Appearance" }].concat(Qt.fontFamilies()
        .filter(f => /mono|code|nerd|courier|consol|hack|iosevka|fira|cascadia/i.test(f)).map(f => ({ value: f, label: f, font: f })))
    }
    SliderRow { key: "terminal.kitty.fontSize"; title: "Font size" }
    SliderRow { key: "terminal.kitty.padding"; title: "Padding" }
    SegmentedRow {
      key: "terminal.kitty.cursorShape"
      title: "Cursor"
      options: [{ value: "beam", label: "Bar" }, { value: "block", label: "Block" }, { value: "underline", label: "Underline" }]
    }
    SliderRow {
      key: "terminal.kitty.cursorTrail"
      title: "Cursor trail"
      subtitle: "A short animation when the cursor jumps"
      format: v => v === 0 ? "Off" : v
    }
    ChoiceRow {
      key: "terminal.kitty.tabBarStyle"
      title: "Tabs"
      options: [{ value: "powerline", label: "Powerline" }, { value: "slant", label: "Slanted" }, { value: "separator", label: "Separators" },
                { value: "fade", label: "Fade" }, { value: "hidden", label: "Hidden" }]
    }
    ChoiceRow {
      key: "terminal.kitty.scrollback"
      title: "Scrollback"
      options: [2000, 10000, 20000, 50000, 100000, 200000].map(n => ({ value: n, label: n.toLocaleString(Qt.locale(), "f", 0) + " lines" }))
    }
    SwitchRow { key: "terminal.kitty.copyOnSelect"; title: "Copy on select" }
    SwitchRow { key: "terminal.kitty.confirmClose"; title: "Ask before closing with programs running" }
  }

  SettingsGroup {
    title: "Shell (fish)"
    footer: "New terminal windows pick these up."

    SwitchRow { key: "terminal.fish.starship"; title: "Starship prompt"; subtitle: "Colorful prompt with git status; colors follow the theme" }
    SwitchRow { key: "terminal.fish.modernTools"; title: "Modern tools"; subtitle: "ls → eza (icons), cat → bat (highlighting), cd → zoxide (jumps to frequent folders)" }
    SegmentedRow {
      key: "terminal.fish.greeting"
      title: "Greeting"
      options: [{ value: "system", label: "CachyOS default" }, { value: "none", label: "None" }]
    }
    InfoRow {
      title: "Login shell"
      value: page.loginShell
      mono: true
    }
    ButtonRow {
      visible: page.loginShell !== "" && !page.loginShell.endsWith("/fish")
      title: "Use fish as your login shell"
      subtitle: "Opens a terminal; asks for your password"
      buttonText: "Change…"
      onPressed: Cli.term(["chsh", "-s", "/usr/bin/fish"], { hold: true })
    }
  }

  SettingsGroup {
    title: "Abbreviations"
    footer: "Type the short form and press space: fish expands it. e.g. gs → git status."

    Repeater {
      model: Object.keys(page.abbrs).sort()
      SettingsRow {
        required property string modelData
        anchor: "terminal.fish.abbrs"
        title: modelData
        subtitle: page.abbrs[modelData]
        resettable: false
        IconButton {
          icon: "󰍴"
          iconColor: Theme.red
          implicitWidth: 28
          implicitHeight: 28
          onClicked: {
            const next = Object.assign({}, page.abbrs)
            delete next[modelData]
            Settings.set("terminal.fish.abbrs", Object.keys(next).length ? next : null)
          }
        }
      }
    }
    SettingsRow {
      anchor: "terminal.fish.addAbbr"
      title: "Add"
      resettable: false
      TextField { Layout.preferredWidth: 90; mono: true; placeholder: "gs"; text: page.newAbbr; onTextChanged: page.newAbbr = text }
      TextField { Layout.preferredWidth: 220; mono: true; placeholder: "git status"; text: page.newExpansion; onTextChanged: page.newExpansion = text }
      PushButton {
        text: "Add"
        enabled: /^[\w.-]+$/.test(page.newAbbr) && page.newExpansion.trim() !== ""
        onClicked: {
          const next = Object.assign({}, page.abbrs)
          next[page.newAbbr] = page.newExpansion
          Settings.set("terminal.fish.abbrs", next)
          page.newAbbr = ""
          page.newExpansion = ""
        }
      }
    }
  }
}
