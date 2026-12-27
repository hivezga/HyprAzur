import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// The island: how it opens, what is on it, and what it is connected to. The settings are
// HyprAzur's own (bar.island.*); AI tools, Discord and plugins are asked of the running
// island (Island.state and Island.ask).
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  readonly property string mode: Settings.get("bar.mode") || "modules"
  readonly property bool wanted: mode !== "modules"
  // What only the running island knows.
  readonly property var state: Island.state
  readonly property bool running: Island.running && !!state.tools
  readonly property var tools: (state.tools || []).filter(t => t.found)
  readonly property var discord: state.discord || ({})
  readonly property var store: state.store || null
  readonly property var picked: Settings.get("bar.island.notify") || []
  // Heard from since it started, and those picked before.
  readonly property var apps: picked.concat((state.apps || []).filter(a => !picked.some(p => p.toLowerCase() === a.toLowerCase())))
  function pickApp(app, on) {
    const rest = picked.filter(a => a.toLowerCase() !== app.toLowerCase())
    Settings.set("bar.island.notify", on ? rest.concat([app]) : rest)
  }

  // The displays it is on: none chosen, it goes where you are; "*" is every one.
  readonly property var screens: Quickshell.screens.map(s => s.name)
  readonly property var monitors: Settings.get("bar.island.monitors") || []
  readonly property bool everywhere: monitors.indexOf("*") >= 0
  function showOn(which) {
    // Several: those it is on now and the next one, to begin with.
    const some = screens.filter(n => monitors.indexOf(n) >= 0).concat(screens.filter(n => monitors.indexOf(n) < 0)).slice(0, 2)
    Settings.set("bar.island.monitors", which === "" ? null : which === "+" ? some : [which])
  }
  function toggleMonitor(name, on) {
    Settings.set("bar.island.monitors", on ? monitors.concat([name]) : monitors.filter(n => n !== name))
  }

  Component.onCompleted: Island.ask({ do: "look" })
  Component.onDestruction: if (page.store) Island.ask({ do: "store", on: false })

  Banner {
    Layout.fillWidth: true
    visible: !!page.state.trouble && page.running
    text: page.state.trouble || ""
  }

  SettingsGroup {
    footer: page.wanted ? "" : "Music with lyrics, Claude Code, calls, alerts, a focus timer and more, in the middle of the bar. It is built or downloaded the first time, which can take a few minutes."

    SwitchRow {
      anchor: "island.on"
      title: "Island"
      subtitle: !page.wanted ? "" : !Island.running ? "Getting ready…" : page.mode === "both" ? "In the middle of the bar" : "Instead of the bar"
      checked: page.wanted
      onToggled: c => c ? Settings.set("bar.mode", "both") : Settings.reset("bar.mode")
    }
    NavRow {
      visible: page.wanted
      title: "What the bar and the island each show"
      onClicked: ShellState.openSettings("bar")
    }
    SegmentedRow {
      key: "bar.island.open"
      visible: page.wanted
      title: "Open it with"
      options: [{ value: "click", label: "A click" }, { value: "hover", label: "The pointer" }]
    }
    ChoiceRow {
      anchor: "bar.island.monitors"
      visible: page.wanted
      title: "Show it on"
      help: Settings.spec("bar.island.monitors").help || ""
      options: [{ value: "", label: "The display you're using" }]
        .concat(page.screens.length > 1 ? [{ value: "*", label: page.screens.length === 2 ? "Both displays" : "Every display" }] : [])
        .concat(page.screens.length > 2 || page.monitors.length > 1 ? [{ value: "+", label: "Several displays" }] : [])
        .concat(page.screens.concat(page.monitors.length === 1 && !page.everywhere ? page.monitors.filter(n => page.screens.indexOf(n) < 0) : []).map(n => ({ value: n, label: n })))
      value: page.everywhere ? "*" : page.monitors.length > 1 ? "+" : page.monitors[0] || ""
      onChosen: v => page.showOn(v)
    }
    Repeater {
      model: page.wanted && page.monitors.length > 1 ? page.screens : []
      SwitchRow {
        required property var modelData
        icon: "󰍹"
        iconTint: Theme.green
        title: modelData
        checked: page.monitors.indexOf(modelData) >= 0
        onToggled: c => page.toggleMonitor(modelData, c)
      }
    }
    SwitchRow {
      key: "bar.island.fullscreen"
      visible: page.wanted
      title: "Show over fullscreen apps"
      subtitle: "Such as games and videos"
    }
    SegmentedRow {
      key: "bar.island.hide"
      visible: page.mode === "island"
      title: "Make way for windows"
      options: [{ value: "off", label: "Never" }, { value: "apps", label: "Under one" }, { value: "always", label: "Always" }]
    }
  }

  SettingsGroup {
    title: "Music"
    visible: page.wanted && (page.mode === "island" || Settings.get("bar.shared.media") !== "bar")

    SwitchRow { key: "bar.island.lyrics"; title: "Lyrics" }
    SwitchRow {
      key: "bar.island.lyricsBeside"
      visible: !!Settings.get("bar.island.lyrics")
      title: "Full lyrics beside the player"
      subtitle: "Otherwise they open over it"
    }
  }

  SettingsGroup {
    title: "AI tools"
    visible: page.wanted
    help: "Finished work, questions and usage on the island. Turning one on adds a hook to that tool's own settings, and turning it off takes it out again."

    InfoRow {
      visible: page.tools.length === 0
      title: page.running ? "None found on this computer" : "Shown once the island is ready"
      value: ""
    }
    Repeater {
      model: page.tools
      SwitchRow {
        required property var modelData
        required property int index
        readonly property int at: page.state.tools.findIndex(t => t.name === modelData.name)
        anchor: "island.tools"
        title: modelData.name
        subtitle: modelData.trouble || modelData.note || ""
        checked: modelData.on
        onToggled: c => Island.ask({ do: "tool", tool: at, on: c })
      }
    }
    Repeater {
      model: page.tools.filter(t => t.on && typeof t.commands === "boolean")
      SwitchRow {
        required property var modelData
        title: `Approve ${modelData.name} commands on the island`
        subtitle: "Asks before every one, even those it runs by itself"
        checked: modelData.commands
        onToggled: c => Island.ask({ do: "commands", on: c })
      }
    }
    SwitchRow { key: "bar.island.replies"; title: "Show replies" }
    SwitchRow { key: "bar.island.usage"; title: "Usage"; subtitle: "How much of your limits is used" }
    SwitchRow { key: "bar.island.usageInBar"; visible: !!Settings.get("bar.island.usage"); title: "Show it while closed" }
    SwitchRow { key: "bar.island.usageNumbers"; visible: !!Settings.get("bar.island.usage"); title: "As numbers"; subtitle: "Otherwise as circles" }
  }

  SettingsGroup {
    title: "Cards"
    visible: page.wanted
    help: "Open the island and scroll sideways, or drag it, to go from card to card."

    SwitchRow { key: "bar.island.focus"; title: "Focus timer" }
    SliderRow { key: "bar.island.focusMinutes"; visible: !!Settings.get("bar.island.focus"); title: "Work" }
    SliderRow { key: "bar.island.breakMinutes"; visible: !!Settings.get("bar.island.focus"); title: "Break" }
    SwitchRow { key: "bar.island.focusPausesMusic"; visible: !!Settings.get("bar.island.focus"); title: "Pause music during breaks" }
    SwitchRow { key: "bar.island.todo"; title: "To-do list" }
    SegmentedRow {
      key: "bar.island.memory"
      title: "Memory use"
      options: [{ value: "off", label: "Off" }, { value: "open", label: "Card" }, { value: "bar", label: "Always shown" }]
    }
  }

  SettingsGroup {
    title: "Alerts"
    visible: page.wanted

    SwitchRow { key: "bar.island.power"; title: "Charging and power mode"; subtitle: "Also a low battery" }
    SliderRow { key: "bar.island.lowBattery"; visible: !!Settings.get("bar.island.power"); title: "Low battery at" }
    SwitchRow { key: "bar.island.bluetooth"; title: "Bluetooth devices"; subtitle: "When one connects or leaves, with its battery" }
    SwitchRow {
      key: "bar.island.github"
      title: "GitHub pull requests"
      subtitle: Settings.get("bar.island.github") && page.running ? page.state.github || "" : ""
    }
    SwitchRow { key: "bar.island.githubChecks"; visible: !!Settings.get("bar.island.github"); title: "Checks" }
    SwitchRow { key: "bar.island.githubReviewRequests"; visible: !!Settings.get("bar.island.github"); title: "Review requests" }
    SwitchRow { key: "bar.island.githubReviews"; visible: !!Settings.get("bar.island.github"); title: "Reviews" }
    SwitchRow { key: "bar.island.githubMerges"; visible: !!Settings.get("bar.island.github"); title: "Merges" }
  }

  SettingsGroup {
    title: "Notifications on the island"
    visible: page.wanted
    help: Settings.spec("bar.island.notify").help || ""

    InfoRow { visible: page.apps.length === 0; title: "Apps appear here after they notify you"; value: "" }
    Repeater {
      model: page.apps
      SwitchRow {
        required property string modelData
        anchor: "bar.island.notify"
        title: modelData
        checked: page.picked.some(a => a.toLowerCase() === modelData.toLowerCase())
        onToggled: c => page.pickApp(modelData, c)
      }
    }
  }

  SettingsGroup {
    title: "Discord"
    visible: page.wanted && (page.mode === "island" || Settings.get("bar.shared.microphone") !== "bar")

    ButtonRow {
      anchor: "island.discord"
      title: "Who is talking"
      subtitle: page.discord.trouble || (page.discord.on ? "Connected" : page.discord.waiting ? "Click Authorize in Discord" : "In a voice channel, with mute and deafen. Needs the Discord app, not the browser")
      enabled: page.running
      buttonText: page.discord.on ? "Disconnect" : page.discord.trouble ? "Try again" : "Connect"
      onPressed: Island.ask({ do: "discord", on: !page.discord.on })
    }
    TextRow {
      key: "bar.island.discordApp"
      title: "Your own Discord app"
      subtitle: "Only if Discord doesn't let you in"
      placeholder: "Application ID"
      mono: true
    }
  }

  SettingsGroup {
    title: "Plugins"
    visible: page.wanted && page.running
    footer: "Plugins are made by others and can do all that you can. Only turn on those you trust."

    Repeater {
      model: page.state.plugins || []
      ColumnLayout {
        id: plugin
        required property var modelData
        readonly property bool isRow: true
        Layout.fillWidth: true
        spacing: 0

        SwitchRow {
          anchor: "island.plugins"
          separator: plugin.y > 0
          title: plugin.modelData.name
          subtitle: [plugin.modelData.text, plugin.modelData.note].filter(t => t).join("\n")
          enabled: !!plugin.modelData.command
          checked: plugin.modelData.on
          onToggled: c => Island.ask({ do: "plugin", id: plugin.modelData.id, on: c, command: plugin.modelData.command })
          PushButton {
            readonly property var act: plugin.modelData.act || ({})
            visible: !!act.ask
            text: act.text || ""
            onClicked: Island.ask(act.ask)
          }
        }
        Repeater {
          model: plugin.modelData.on ? plugin.modelData.settings : []
          IslandPluginRow {
            required property var modelData
            separator: true
            plugin: plugin.modelData.id
            spec: modelData
          }
        }
      }
    }
    ButtonRow {
      title: "Plugins folder"
      buttonText: "Open"
      onPressed: Island.ask({ do: "folder" })
    }
    ButtonRow {
      title: "More plugins"
      subtitle: !page.store ? "A list by the makers of Skylight, read from the internet"
              : page.store.reading ? "Reading the list…" : page.store.offline ? "The list could not be read" : ""
      buttonText: !page.store ? "Browse" : page.store.offline ? "Try again" : "Hide"
      onPressed: Island.ask(page.store && page.store.offline ? { do: "again" } : { do: "store", on: !page.store })
    }
    Repeater {
      model: page.store ? page.store.plugins : []
      SettingsRow {
        id: offer
        required property var modelData
        readonly property var act: modelData.act || ({})
        title: modelData.name
        subtitle: [modelData.text, modelData.note].filter(t => t).join("\n")
        resettable: false
        StyledText { visible: !!offer.act.text && !offer.act.ask; text: offer.act.text || ""; color: Theme.foregroundDim }
        PushButton { visible: !!offer.act.ask; text: offer.act.text || ""; primary: !!offer.act.main; onClicked: Island.ask(offer.act.ask) }
      }
    }
  }

  SettingsGroup {
    title: "Pet"
    visible: page.wanted
    footer: "The island is built on <a href=\"https://github.com/COPPSARY/skylight\">Skylight</a> (MIT license)."

    ChoiceRow {
      key: "bar.island.pet"
      title: "Lives on the island"
      options: (Settings.spec("bar.island.pet").options || []).map(p => ({ value: p, label: p === "no" ? "Nobody" : p.charAt(0).toUpperCase() + p.slice(1) }))
    }
    SwitchRow {
      key: "bar.island.petVisits"
      visible: (Settings.get("bar.island.pet") || "no") !== "no"
      title: "Pops up now and then"
      subtitle: "Not in calls or while you focus"
    }
  }
}
