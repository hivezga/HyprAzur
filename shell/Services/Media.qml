pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.Mpris

// The "current" media player: the one playing, else the most recent one.
Singleton {
  id: root

  readonly property var players: Mpris.players.values
  readonly property MprisPlayer player: players.find(p => p.isPlaying) || players[0] || null
  readonly property bool active: player !== null
  readonly property bool playing: player ? player.isPlaying : false
  readonly property string title: player ? (player.trackTitle || player.identity || "") : ""
  readonly property string artist: player ? (player.trackArtist || "") : ""
  readonly property string art: player ? (player.trackArtUrl || "") : ""
  readonly property real length: player && player.lengthSupported ? player.length : 0
  // MPRIS doesn't push the position: ask for it while something shows the progress.
  property int progressUsers: 0
  property real position: 0
  Timer {
    interval: 1000
    repeat: true
    triggeredOnStart: true
    running: root.progressUsers > 0 && root.playing
    onTriggered: if (root.player && root.player.positionSupported) { root.player.positionChanged(); root.position = root.player.position }
  }
  function seek(seconds) { if (player && player.canSeek) { player.position = seconds; position = seconds } }

  function toggle() { if (player && player.canTogglePlaying) player.togglePlaying() }
  function next() { if (player && player.canGoNext) player.next() }
  function previous() { if (player && player.canGoPrevious) player.previous() }
}
