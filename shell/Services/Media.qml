pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.Mpris

// The "current" media player: the one playing, else the most recent one.
Singleton {
  id: root

  readonly property var players: Mpris.players.values
  // The one you picked in the media card (while it's still around), else the one playing.
  property MprisPlayer pinned: null
  readonly property MprisPlayer player: (pinned && players.indexOf(pinned) >= 0 ? pinned : null)
    || players.find(p => p.isPlaying) || players[0] || null
  function pick(p) { pinned = p }
  readonly property bool active: player !== null
  readonly property bool playing: player ? player.isPlaying : false
  readonly property string title: player ? (player.trackTitle || player.identity || "") : ""
  readonly property string artist: player ? (player.trackArtist || "") : ""
  readonly property string art: player ? (player.trackArtUrl || "") : ""
  // A color from the cover (for the media card's tint and controls), or the theme accent.
  readonly property color artColor: quantizer.colors.length ? quantizer.colors[0] : "transparent"
  ColorQuantizer {
    id: quantizer
    source: root.art
    depth: 0          // one color: the cover's dominant hue
    rescaleSize: 32
  }
  readonly property real length: player && player.lengthSupported ? player.length : 0
  // MPRIS doesn't push the position: ask for it while something shows the progress.
  property int progressUsers: 0
  property real position: 0
  Timer {
    interval: 1000
    repeat: true
    triggeredOnStart: true
    running: root.progressUsers > 0 && root.playing
    onTriggered: root.readPosition()
  }
  // Paused, it stays where it is: read once for each player and song, and when it's shown.
  function readPosition() {
    if (player && player.positionSupported) { player.positionChanged(); position = player.position }
    else position = 0
  }
  onPlayerChanged: Qt.callLater(readPosition)
  onPlayingChanged: Qt.callLater(readPosition)
  onTitleChanged: Qt.callLater(readPosition)
  onProgressUsersChanged: if (progressUsers > 0) Qt.callLater(readPosition)
  function seek(seconds) { if (player && player.canSeek) { player.position = seconds; position = seconds } }

  function toggle() { if (player && player.canTogglePlaying) player.togglePlaying() }
  function next() { if (player && player.canGoNext) player.next() }
  function previous() { if (player && player.canGoPrevious) player.previous() }
}
