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

  function toggle() { if (player && player.canTogglePlaying) player.togglePlaying() }
  function next() { if (player && player.canGoNext) player.next() }
  function previous() { if (player && player.canGoPrevious) player.previous() }
}
