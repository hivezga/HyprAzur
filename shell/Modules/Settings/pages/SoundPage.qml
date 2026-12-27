import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Pipewire
import qs.Commons
import qs.Components
import qs.Services
import "../rows"
import qs.Modules.Panels

// Volumes and per-app volume (the Sound panel), then per-device settings
// (name, hide, balance, test), sound cards (profile, off), volume boost and
// a 10-band equalizer.
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  readonly property var devices: Settings.get("sound.devices") || {}
  readonly property var disabledCards: Settings.get("sound.disabledCards") || []
  readonly property var bands: Settings.get("sound.eq.bands") || [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
  readonly property bool eqOn: !!Settings.get("sound.eq.enabled")
  property string open: ""          // node name whose settings are expanded

  readonly property var freqs: ["31", "63", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
  readonly property var presets: [
    { value: "flat", label: "Flat", bands: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0] },
    { value: "bass", label: "Bass boost", bands: [6, 5, 4, 2, 0, 0, 0, 0, 0, 0] },
    { value: "treble", label: "Treble boost", bands: [0, 0, 0, 0, 0, 0, 2, 4, 5, 6] },
    { value: "vocal", label: "Voices (podcasts, calls)", bands: [-2, -2, -1, 1, 3, 3, 2, 1, 0, -1] },
    { value: "loudness", label: "Loudness (low volume)", bands: [5, 4, 2, 0, -1, -1, 0, 2, 4, 5] },
    { value: "gaming", label: "Footsteps (competitive games)", bands: [-3, -2, -1, 0, 1, 2, 4, 4, 3, 1] },
    { value: "warm", label: "Warm headphones", bands: [3, 2, 1, 0, 0, 0, -1, -1, 0, 1] }
  ]
  readonly property string currentPreset: (presets.find(p => JSON.stringify(p.bands) === JSON.stringify(bands.map(Number))) || {}).value || ""

  Component.onCompleted: Audio.refreshCards()

  function setDevice(name, changes) {
    const next = Object.assign({}, devices)
    next[name] = Object.assign({}, next[name] || {}, changes)
    if (!next[name].hidden && !next[name].name) delete next[name]
    Settings.set("sound.devices", next)
  }
  function setBand(i, v) {
    const b = bands.slice()
    b[i] = Math.max(-12, Math.min(12, Math.round(v * 2) / 2))
    Settings.set("sound.eq.bands", b)
  }
  function applyPreset(value) {
    const p = presets.find(x => x.value === value)
    if (!p) return
    Settings.set("sound.eq.bands", p.bands)
    // Leave headroom for the biggest boost so loud parts don't clip.
    Settings.set("sound.eq.preamp", -Math.max(0, Math.max.apply(null, p.bands)))
  }

  SettingsGroup {
    Item {
      readonly property bool isRow: true
      readonly property string anchor: "sound.devices"
      Layout.fillWidth: true
      implicitHeight: panel.implicitHeight + 32
      AudioPanel {
        id: panel
        embedded: true
        anchors.fill: parent
        anchors.margins: 16
      }
    }
  }

  // ---- devices ---------------------------------------------------------------
  Repeater {
    model: [
      { title: "Outputs", nodes: Audio.allSinks.filter(n => n.name !== Audio.eqSinkName), output: true },
      { title: "Inputs", nodes: Audio.allSources.filter(n => !/\.monitor$/.test(n.name || "")), output: false }
    ]
    SettingsGroup {
      id: devGroup
      required property var modelData
      title: modelData.title
      help: "Click a device for its settings: give it your own name, hide it from the sound panel" + (modelData.output ? ", set the left/right balance or play a test sound." : ".") + " To stop a device from being used at all, turn its sound card off below."

      Repeater {
        model: devGroup.modelData.nodes
        ColumnLayout {
          id: dev
          required property var modelData
          required property int index
          readonly property bool isRow: true
          readonly property bool expanded: page.open === modelData.name
          readonly property var conf: page.devices[modelData.name] || {}
          Layout.fillWidth: true
          spacing: 0

          SettingsRow {
            separator: dev.index > 0
            anchor: "sound.device"
            icon: devGroup.modelData.output ? (/bluez/.test(dev.modelData.name) ? "󰂰" : /hdmi/i.test(dev.modelData.name) ? "󰡁" : "󰓃") : "󰍬"
            iconTint: dev.conf.hidden ? Theme.muted : Theme.magenta
            title: Audio.nodeName(dev.modelData) + (dev.conf.hidden ? "  (hidden)" : "")
            subtitle: dev.conf.name ? dev.modelData.description : ""
            resettable: false
            clickable: true
            onClicked: page.open = dev.expanded ? "" : dev.modelData.name
            Text {
              visible: devGroup.modelData.output ? Audio.outputDevice === dev.modelData : Audio.source === dev.modelData
              text: "In use"
              color: Theme.accent
              font.family: Theme.fontFamilyUi
              font.pixelSize: Theme.fontSm
            }
            Glyph { text: dev.expanded ? "󰅃" : "󰅀"; size: Theme.fontMd; color: Theme.foregroundDim }
          }

          TextRow {
            visible: dev.expanded
            separator: true
            title: "Name"
            help: "Shown in the sound panel and in apps. Takes effect after the sound service restarts (a second of silence)."
            value: dev.conf.name || ""
            placeholder: dev.modelData.description
            onCommitted: t => page.setDevice(dev.modelData.name, { name: t.trim() })
          }
          SwitchRow {
            visible: dev.expanded
            separator: true
            title: "Show in the sound panel"
            checked: !dev.conf.hidden
            onToggled: c => page.setDevice(dev.modelData.name, { hidden: !c })
          }
          SettingsRow {
            visible: dev.expanded && devGroup.modelData.output && !!dev.modelData.audio && dev.modelData.audio.volumes.length >= 2
            separator: true
            title: "Balance"
            help: "Shifts the sound toward the left or right speaker."
            resettable: false
            Text { text: "L"; color: Theme.foregroundDim; font.family: Theme.fontFamilyUi; font.pixelSize: Theme.fontSm }
            StyledSlider {
              Layout.preferredWidth: 200
              value: (Audio.balance(dev.modelData) + 1) / 2
              onMoved: t => Audio.setBalance(dev.modelData, Math.abs(t - 0.5) < 0.03 ? 0 : t * 2 - 1)
            }
            Text { text: "R"; color: Theme.foregroundDim; font.family: Theme.fontFamilyUi; font.pixelSize: Theme.fontSm }
          }
          SettingsRow {
            visible: dev.expanded && devGroup.modelData.output
            separator: true
            title: "Test"
            resettable: false
            PushButton { text: "Left"; onClicked: Audio.test(dev.modelData, "left") }
            PushButton { text: "Center"; onClicked: Audio.test(dev.modelData, "center") }
            PushButton { text: "Right"; onClicked: Audio.test(dev.modelData, "right") }
          }
        }
      }
    }
  }

  // ---- cards -------------------------------------------------------------------
  SettingsGroup {
    title: "Sound cards"
    help: "A sound card is the hardware behind one or more outputs and inputs (your motherboard audio, a USB headset, the graphics card's HDMI audio).<br><b>Profile</b> picks what it offers, e.g. stereo or 5.1, or analog vs. digital.<br><b>Off</b> makes the system ignore it completely — useful for your monitor's HDMI audio or a webcam microphone you never use."
    footer: "Turning a card off or on restarts the sound service (a second of silence)."

    Repeater {
      model: Audio.cards
      SettingsRow {
        required property var modelData
        anchor: "sound.cards"
        icon: "󰓃"
        iconTint: Theme.blue
        title: modelData.description
        subtitle: Audio.failed.some(d => d.card === modelData.name) ? Audio.failedText + ". Try plugging it in again, or into another port." : ""
        resettable: false
        Dropdown {
          popupWidth: 360
          options: modelData.profiles.filter(p => p.available || p.name === modelData.active).map(p => ({ value: p.name, label: p.description }))
          value: modelData.active
          onActivated: v => Audio.setProfile(modelData.name, v)
        }
        PushButton {
          text: "Turn off"
          destructive: true
          onClicked: Settings.set("sound.disabledCards", page.disabledCards.concat([modelData.name]))
        }
      }
    }
    Repeater {
      model: page.disabledCards
      SettingsRow {
        required property string modelData
        icon: "󰓄"
        iconTint: Theme.muted
        title: modelData.replace(/^alsa_card\./, "").replace(/[-_]/g, " ")
        subtitle: "Turned off"
        resettable: false
        PushButton { text: "Turn on"; primary: true; onClicked: Settings.set("sound.disabledCards", page.disabledCards.filter(c => c !== modelData)) }
      }
    }
  }

  // ---- volume ------------------------------------------------------------------
  SettingsGroup {
    title: "Volume"
    SliderRow { key: "sound.maxVolume"; title: "Maximum volume"; format: v => v + "%" }
  }

  // ---- equalizer ---------------------------------------------------------------
  SettingsGroup {
    title: "Equalizer"
    help: "Boosts or cuts ranges of frequencies: the left bands are bass (31–250 Hz), the middle ones voices and instruments (500 Hz–2 kHz), the right ones treble and detail (4–16 kHz). Changes apply instantly."

    SwitchRow {
      key: "sound.eq.enabled"
      title: "Equalizer"
      subtitle: page.eqOn ? "Picking another output moves the equalizer there" : ""
      onToggled: c => { if (c && !Settings.get("sound.eq.target") && Audio.outputDevice) Settings.set("sound.eq.target", Audio.outputDevice.name) }
    }
    ChoiceRow {
      visible: page.eqOn
      key: "sound.eq.target"
      title: "Equalize"
      options: Audio.allSinks.filter(n => n.name !== Audio.eqSinkName).map(n => ({ value: n.name, label: Audio.nodeName(n) }))
    }
    ChoiceRow {
      visible: page.eqOn
      anchor: "sound.eq.preset"
      title: "Preset"
      value: page.currentPreset
      options: page.presets.map(p => ({ value: p.value, label: p.label })).concat(page.currentPreset ? [] : [{ value: "", label: "Custom" }])
      onChosen: v => page.applyPreset(v)
    }
    SliderRow { visible: page.eqOn; key: "sound.eq.preamp"; title: "Preamp"; format: v => (v > 0 ? "+" : "") + v.toFixed(1) + " dB" }

    Item {
      visible: page.eqOn
      readonly property bool isRow: true
      Layout.fillWidth: true
      implicitHeight: 210
      Rectangle { anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right; anchors.leftMargin: 14; height: 1; color: Theme.border }

      RowLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 4
        Repeater {
          model: 10
          ColumnLayout {
            id: band
            required property int index
            readonly property real gain: Number(page.bands[index] || 0)
            Layout.fillWidth: true
            spacing: 4
            Text {
              textFormat: Text.PlainText
              Layout.alignment: Qt.AlignHCenter
              text: (band.gain > 0 ? "+" : "") + band.gain.toFixed(1)
              color: band.gain === 0 ? Theme.foregroundDim : Theme.foreground
              font.family: Theme.fontFamilyUi
              font.pixelSize: Theme.fontXs + 1
              font.features: { "tnum": 1 }
            }
            // Vertical slider, -12 … +12 dB; double-click resets, scroll nudges.
            Item {
              Layout.alignment: Qt.AlignHCenter
              Layout.fillHeight: true
              implicitWidth: 24
              Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 4
                height: parent.height
                radius: 2
                color: Theme.alpha(Theme.foreground, 0.14)
              }
              Rectangle {   // 0 dB line
                anchors.horizontalCenter: parent.horizontalCenter
                y: parent.height / 2
                width: 14; height: 1
                color: Theme.border
              }
              Rectangle {   // fill from 0 dB to the value
                anchors.horizontalCenter: parent.horizontalCenter
                width: 4
                radius: 2
                color: Theme.accent
                y: Math.min(knob.y + knob.height / 2, parent.height / 2)
                height: Math.abs(knob.y + knob.height / 2 - parent.height / 2)
              }
              Rectangle {
                id: knob
                anchors.horizontalCenter: parent.horizontalCenter
                width: 16; height: 16; radius: 8
                y: (1 - (band.gain + 12) / 24) * (parent.height - height)
                color: Theme.foreground
                border.width: 2
                border.color: Theme.accent
              }
              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                preventStealing: true
                function set(y) { page.setBand(band.index, 12 - 24 * Math.max(0, Math.min(1, (y - knob.height / 2) / (height - knob.height)))) }
                onPressed: m => set(m.y)
                onPositionChanged: m => { if (pressed) set(m.y) }
                onDoubleClicked: page.setBand(band.index, 0)
                onWheel: w => { const n = notches.take(w.angleDelta.y); if (n) page.setBand(band.index, band.gain + n * 0.5) }
                WheelSteps { id: notches }
              }
            }
            Text {
              textFormat: Text.PlainText
              Layout.alignment: Qt.AlignHCenter
              text: page.freqs[band.index]
              color: Theme.foregroundDim
              font.family: Theme.fontFamilyUi
              font.pixelSize: Theme.fontXs + 1
            }
          }
        }
      }
    }
  }

  SettingsGroup {
    ButtonRow {
      title: "Advanced audio settings"
      subtitle: "Routing and per-stream options (pavucontrol)"
      buttonText: "Open"
      onPressed: Cli.launch(["pavucontrol"])
    }
  }
}
