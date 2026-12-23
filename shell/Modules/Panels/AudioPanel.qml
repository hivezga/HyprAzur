import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Pipewire
import qs.Commons
import qs.Components
import qs.Services

// Output/input volume, device selection and per-app volume.
ColumnLayout {
  id: root
  // True inside System Settings (hides the "Settings…" link).
  property bool embedded: false
  spacing: Theme.pad

  PanelHeader { icon: "󰕾"; title: "Sound" }

  // Output volume.
  RowLayout {
    Layout.fillWidth: true
    spacing: 10
    IconButton {
      icon: Audio.icon(Audio.volume, Audio.muted)
      iconColor: Audio.muted ? Theme.red : Theme.accent
      onClicked: Audio.toggleMute()
    }
    StyledSlider {
      Layout.fillWidth: true
      value: Audio.volume / Audio.maxVolume
      fill: Audio.muted ? Theme.muted : Audio.volume > 1.001 ? Theme.orange : Theme.accent
      onMoved: v => Audio.setVolume(v * Audio.maxVolume)
    }
    StyledText { text: Math.round(Audio.volume * 100) + "%"; Layout.preferredWidth: 40; horizontalAlignment: Text.AlignRight; color: Theme.foregroundDim }
  }

  // Microphone.
  RowLayout {
    Layout.fillWidth: true
    spacing: 10
    visible: Audio.source !== null
    IconButton {
      icon: Audio.micMuted ? "󰍭" : "󰍬"
      iconColor: Audio.micMuted ? Theme.red : Theme.foreground
      onClicked: Audio.toggleMic()
    }
    StyledSlider {
      Layout.fillWidth: true
      value: Audio.micVolume
      fill: Audio.micMuted ? Theme.muted : Theme.green
      onMoved: v => { if (Audio.source && Audio.source.audio) Audio.source.audio.volume = v }
    }
    StyledText { text: Math.round(Audio.micVolume * 100) + "%"; Layout.preferredWidth: 40; horizontalAlignment: Text.AlignRight; color: Theme.foregroundDim }
  }

  SectionLabel { text: "Output"; Layout.topMargin: 4 }
  Repeater {
    model: Audio.sinks
    DeviceRow {
      required property PwNode modelData
      icon: modelData.name.includes("hdmi") || modelData.name.includes("HDMI") ? "󰡁" : modelData.name.includes("bluez") ? "󰂰" : "󰓃"
      label: Audio.nodeName(modelData) + (Audio.eqEnabled && Audio.outputDevice === modelData ? "  ·  EQ" : "")
      current: Audio.outputDevice === modelData
      onClicked: Audio.setDefaultSink(modelData)
    }
  }
  Repeater {
    model: Audio.failed.filter(d => d.output)
    DeviceRow {
      required property var modelData
      icon: "󰀦"
      label: modelData.name
      sublabel: Audio.failedText
      onClicked: if (!root.embedded) ShellState.openSettings("sound")
    }
  }

  SectionLabel { text: "Input"; visible: Audio.sources.length > 0 || Audio.failed.some(d => !d.output); Layout.topMargin: 4 }
  Repeater {
    model: Audio.sources
    DeviceRow {
      required property PwNode modelData
      icon: "󰍬"
      label: Audio.nodeName(modelData)
      current: Audio.source === modelData
      onClicked: Audio.setDefaultSource(modelData)
    }
  }
  Repeater {
    model: Audio.failed.filter(d => !d.output)
    DeviceRow {
      required property var modelData
      icon: "󰀦"
      label: modelData.name
      sublabel: Audio.failedText
      onClicked: if (!root.embedded) ShellState.openSettings("sound")
    }
  }

  SectionLabel { text: "Apps"; visible: Audio.streams.length > 0; Layout.topMargin: 4 }
  Repeater {
    model: Audio.streams
    ColumnLayout {
      required property PwNode modelData
      Layout.fillWidth: true
      spacing: 2
      StyledText { text: Audio.streamName(modelData); font.pixelSize: Theme.fontSm; color: Theme.foregroundDim }
      RowLayout {
        Layout.fillWidth: true
        IconButton {
          implicitWidth: 28; implicitHeight: 28
          icon: modelData.audio && modelData.audio.muted ? "󰖁" : "󰕾"
          iconSize: Theme.fontMd
          onClicked: if (modelData.audio) modelData.audio.muted = !modelData.audio.muted
        }
        StyledSlider {
          Layout.fillWidth: true
          value: modelData.audio ? modelData.audio.volume / Audio.maxVolume : 0
          fill: Theme.blue
          onMoved: v => { if (modelData.audio) modelData.audio.volume = v * Audio.maxVolume }
        }
      }
    }
  }

  SettingsLink { visible: !parent.embedded; page: "sound"; label: "Sound Settings…" }
}
