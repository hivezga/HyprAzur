pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

// Who is using the microphone, the camera, or sharing the screen right now.
// PipeWire tells us about the microphone, PipeWire cameras and screen sharing
// (xdg-desktop-portal-hyprland); apps that open the camera directly (V4L2)
// are found by polling /dev/video* while something shows this.
Singleton {
  id: root

  property int users: 0

  function appName(node) {
    const p = node ? node.properties || {} : {}
    return p["application.name"] || p["application.process.binary"] || node.description || node.name || "An app"
  }
  function prop(node, k) { return node && node.properties ? node.properties[k] : undefined }
  function uniq(list) { return [...new Set(list)] }

  readonly property var nodes: Pipewire.nodes.values
  readonly property var links: Pipewire.linkGroups.values

  // Capture streams (apps recording audio). Their type is known without binding;
  // their properties (app name, monitor flag) need the tracker below.
  readonly property var captureStreams: nodes.filter(n => n.audio && n.isStream && !n.isSink)
  // Video producers: cameras, and xdg-desktop-portal-hyprland's screen-share streams.
  readonly property var videoSources: nodes.filter(n => n.type === PwNodeType.VideoSource)
  readonly property var screenSources: videoSources.filter(n => /^xdph/.test(n.name || ""))
  readonly property var cameraSources: videoSources.filter(n => !/^xdph/.test(n.name || ""))
  readonly property var videoConsumers: links.filter(l => l.source && l.target && videoSources.indexOf(l.source) >= 0)

  // Recording from a microphone — not from a speaker's monitor, not a level meter.
  readonly property var micApps: uniq(captureStreams.filter(n => {
    if (String(prop(n, "stream.monitor")) === "true" || /peak detect/i.test(prop(n, "media.name") || "")) return false
    const from = links.filter(l => l.target === n).map(l => l.source)
    return from.length === 0 || from.some(s => s && !s.isSink && !s.isStream)
  }).map(n => appName(n)))

  readonly property var shareApps: uniq(videoConsumers.filter(l => screenSources.indexOf(l.source) >= 0).map(l => appName(l.target)))
  readonly property var pwCameraApps: videoConsumers.filter(l => cameraSources.indexOf(l.source) >= 0).map(l => appName(l.target))
  property var v4l2Apps: []
  readonly property var cameraApps: uniq(pwCameraApps.concat(v4l2Apps))

  readonly property bool mic: micApps.length > 0
  readonly property bool camera: cameraApps.length > 0
  // (Hyprland's screencast event can't tell sharing from a screenshot: grim fires it too.)
  readonly property bool sharing: shareApps.length > 0 || screenSources.length > 0
  readonly property bool any: mic || camera || sharing

  PwObjectTracker { objects: root.users > 0 ? root.captureStreams.concat(root.videoConsumers.map(l => l.target)) : [] }

  Timer {
    interval: 8000
    repeat: true
    running: root.users > 0
    triggeredOnStart: true
    onTriggered: if (!camProc.running) camProc.running = true
  }
  Process {
    id: camProc
    // Nothing to do (and no fuser walk over every process) without a V4L2 camera.
    command: ["sh", "-c", "[ -e /dev/video0 ] || exit 0; pids=$(fuser /dev/video* 2>/dev/null | tr -s ' ' ','); [ -n \"$pids\" ] && ps -o comm= -p \"${pids#,}\" 2>/dev/null; true"]
    stdout: StdioCollector {
      onStreamFinished: root.v4l2Apps = [...new Set(text.split("\n").map(s => s.trim()).filter(s => s && !/^(pipewire|wireplumber)$/.test(s)))]
    }
  }
}
