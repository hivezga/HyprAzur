pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import qs.Commons

// Default output/input plus per-app streams, backed by PipeWire; device names,
// hidden devices, volume boost, balance and the equalizer come from
// System Settings > Sound (sound.*). Sound cards and their profiles via pactl.
Singleton {
  id: root

  readonly property PwNode sink: Pipewire.defaultAudioSink
  readonly property PwNode source: Pipewire.defaultAudioSource
  readonly property bool ready: sink !== null && sink.audio !== null

  readonly property real volume: ready ? sink.audio.volume : 0
  readonly property bool muted: ready ? sink.audio.muted : false
  readonly property real micVolume: source && source.audio ? source.audio.volume : 0
  readonly property bool micMuted: source && source.audio ? source.audio.muted : false

  // 1.0 = 100%; up to 1.5 when System Settings > Sound allows boosting.
  readonly property real maxVolume: (Config.get("sound.maxVolume") || 100) / 100
  readonly property var deviceSettings: Config.get("sound.devices") || {}
  readonly property bool eqEnabled: !!Config.get("sound.eq.enabled")
  readonly property string eqTarget: Config.get("sound.eq.target") || ""
  readonly property string eqSinkName: "hyprazur_eq_sink"

  readonly property var allSinks: Pipewire.nodes.values.filter(n => n.audio && n.isSink && !n.isStream)
  readonly property var allSources: Pipewire.nodes.values.filter(n => n.audio && !n.isSink && !n.isStream)
  // What the panel lists: no hidden devices, no equalizer sink (it stands in for its target).
  readonly property var sinks: allSinks.filter(n => !isHidden(n) && n.name !== eqSinkName)
  readonly property var sources: allSources.filter(n => !isHidden(n) && !/\.monitor$/.test(n.name || ""))
  // Playback streams (apps playing sound). PipeWire calls these Stream/Output/Audio,
  // which Quickshell flags as Sink | Stream: they receive the app's audio.
  readonly property var streams: Pipewire.nodes.values.filter(n => n.audio && n.isStream && n.isSink && n.name !== "hyprazur_eq_output")

  // The device you actually hear: the equalizer's target while it's in use.
  readonly property var outputDevice: sink && sink.name === eqSinkName ? (allSinks.find(n => n.name === eqTarget) || sink) : sink

  // Keep audio properties of these nodes bound (PipeWire only reports tracked nodes).
  PwObjectTracker {
    objects: [root.sink, root.source].concat(root.allSinks, root.allSources, root.streams)
  }

  function isHidden(node) {
    const d = deviceSettings[node ? node.name : ""]
    return !!(d && d.hidden)
  }

  function setVolume(v) {
    if (!ready) return
    sink.audio.muted = false
    sink.audio.volume = Math.max(0, Math.min(maxVolume, v))
  }

  function toggleMute() {
    if (ready) sink.audio.muted = !sink.audio.muted
  }

  function toggleMic() {
    if (source && source.audio) source.audio.muted = !source.audio.muted
  }

  // With the equalizer on, picking an output moves the equalizer there instead
  // (the backend restarts it with the new target and keeps it the default).
  function setDefaultSink(node) {
    if (eqEnabled && node && node.name !== eqSinkName) {
      if (node.name !== eqTarget) Settings.set("sound.eq.target", node.name)
      return
    }
    Pipewire.preferredDefaultAudioSink = node
  }

  function setDefaultSource(node) {
    Pipewire.preferredDefaultAudioSource = node
  }

  function nodeName(node) {
    if (!node) return "Unknown"
    const custom = (deviceSettings[node.name] || {}).name
    if (custom) return custom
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

  // ---- balance (stereo devices) --------------------------------------------
  // -1 = all left, 0 = centered, 1 = all right.
  function balance(node) {
    if (!node || !node.audio || node.audio.volumes.length < 2) return 0
    const l = node.audio.volumes[0], r = node.audio.volumes[1]
    const m = Math.max(l, r)
    return m <= 0 ? 0 : (r - l) / m
  }
  function setBalance(node, b) {
    if (!node || !node.audio || node.audio.volumes.length < 2) return
    const m = Math.max.apply(null, node.audio.volumes)
    const vols = node.audio.volumes.slice()
    vols[0] = m * Math.min(1, 1 - b)
    vols[1] = m * Math.min(1, 1 + b)
    node.audio.volumes = vols
  }

  // Play a test sound on one channel ("left" / "right" / "center") of a device.
  function test(node, channel) {
    Quickshell.execDetached(["pw-play", "--target", node.name, "/usr/share/sounds/freedesktop/stereo/audio-channel-front-" + (channel || "center") + ".oga"])
  }

  // ---- sound cards and profiles (pactl) -------------------------------------
  property var cards: []       // [{ name, description, active, profiles: [{ name, description, available }] }]
  // Devices that are connected but couldn't be opened, so there's no output/input to pick:
  // [{ card, name, output }]
  property var failed: []
  readonly property string failedText: "Connected, but failed to start"
  function refreshCards() { cardsProc.running = true }

  // A card whose profile promises an output (or input) that never appeared. Only ALSA
  // cards: Bluetooth ones add and drop theirs on their own while they connect.
  function findFailed(data) {
    const has = (nodes, card) => nodes.some(n => {
      const id = (n.properties || {})["device.id"]
      return (id !== undefined && id === card.properties["object.id"])
        || n.name.replace(/^alsa_(output|input)\./, "").startsWith(card.name.replace(/^alsa_card\./, "") + ".")
    })
    const sources = data.sources.filter(n => !/\.monitor$/.test(n.name))
    const out = []
    for (const c of data.cards) {
      const p = c.properties || {}, profile = (c.profiles || {})[c.active_profile]
      if (p["device.api"] !== "alsa" || !profile) continue
      const name = p["device.description"] || c.name
      if (profile.sinks > 0 && !has(data.sinks, c)) out.push({ card: c.name, name: name, output: true })
      if (profile.sources > 0 && !has(sources, c)) out.push({ card: c.name, name: name, output: false })
    }
    return out
  }

  // Look again shortly after a card, output or input comes, goes or changes profile; the
  // wait gives a device that was just plugged in time to start.
  Timer {
    id: settleTimer
    interval: 1500
    running: true
    onTriggered: cardsProc.running ? restart() : root.refreshCards()
  }
  Process {
    id: watchProc
    running: true
    command: ["pactl", "subscribe"]
    environment: ({ LC_ALL: "C" })
    stdout: SplitParser {
      onRead: line => { if (/ on card #|'(new|remove)' on (sink|source) #/.test(line)) settleTimer.restart() }
    }
    onExited: watchRetry.restart()     // the sound service restarted
  }
  Timer { id: watchRetry; interval: 3000; onTriggered: { watchProc.running = true; settleTimer.restart() } }

  function setProfile(card, profile) {
    Quickshell.execDetached(["pactl", "set-card-profile", card, profile])
    cardsTimer.restart()
  }
  Timer { id: cardsTimer; interval: 600; onTriggered: root.refreshCards() }
  Process {
    id: cardsProc
    command: ["pactl", "-f", "json", "list"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const data = JSON.parse(text)
          const cards = data.cards.map(c => ({
            name: c.name,
            description: (c.properties || {})["device.description"] || c.name,
            active: c.active_profile,
            profiles: Object.keys(c.profiles || {}).map(k => ({ name: k, description: c.profiles[k].description, available: c.profiles[k].available }))
          }))
          const failed = root.findFailed(data)
          // Only on a real change: a new list rebuilds the rows (and closes an open menu).
          if (JSON.stringify(cards) !== JSON.stringify(root.cards)) root.cards = cards
          if (JSON.stringify(failed) !== JSON.stringify(root.failed)) root.failed = failed
        } catch (e) { root.cards = []; root.failed = [] }
      }
    }
  }
}
