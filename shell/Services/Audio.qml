pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

// Default output/input plus per-app streams, backed by PipeWire.
Singleton {
  id: root

  readonly property PwNode sink: Pipewire.defaultAudioSink
  readonly property PwNode source: Pipewire.defaultAudioSource
  readonly property bool ready: sink !== null && sink.audio !== null

  readonly property real volume: ready ? sink.audio.volume : 0
  readonly property bool muted: ready ? sink.audio.muted : false
  readonly property real micVolume: source && source.audio ? source.audio.volume : 0
  readonly property bool micMuted: source && source.audio ? source.audio.muted : false

  readonly property var sinks: Pipewire.nodes.values.filter(n => n.audio && n.isSink && !n.isStream)
  readonly property var sources: Pipewire.nodes.values.filter(n => n.audio && !n.isSink && !n.isStream)
  // Playback streams (apps playing sound). PipeWire calls these Stream/Output/Audio,
  // which Quickshell flags as Sink | Stream: they receive the app's audio.
  readonly property var streams: Pipewire.nodes.values.filter(n => n.audio && n.isStream && n.isSink)

  // Keep audio properties of these nodes bound (PipeWire only reports tracked nodes).
  PwObjectTracker {
    objects: [root.sink, root.source].concat(root.sinks, root.sources, root.streams)
  }

  function setVolume(v) {
    if (!ready) return
    sink.audio.muted = false
    sink.audio.volume = Math.max(0, Math.min(1, v))
  }

  function toggleMute() {
    if (ready) sink.audio.muted = !sink.audio.muted
  }

  function toggleMic() {
    if (source && source.audio) source.audio.muted = !source.audio.muted
  }

  function setDefaultSink(node) {
    Pipewire.preferredDefaultAudioSink = node
  }

  function setDefaultSource(node) {
    Pipewire.preferredDefaultAudioSource = node
  }

  function nodeName(node) {
    if (!node) return "Unknown"
    const p = node.properties || {}
    return node.description || node.nickname || p["application.name"] || node.name || "Unknown"
  }

  function streamName(node) {
    const p = node.properties || {}
    return p["application.name"] || node.description || node.name || "App"
  }

  function icon(v, m) {
    if (m || v <= 0) return "󰖁"
    if (v < 0.34) return "󰕿"
    if (v < 0.67) return "󰖀"
    return "󰕾"
  }
}
