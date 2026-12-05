import QtQuick

// "Press again to confirm": the first confirm(key) arms `key` and returns false; a second
// confirm(key) within `interval` ms returns true. Arming another key, disarm() or the
// timeout drops it. `armed` is the waiting key (null = none), for "Really …?" labels.
Timer {
  id: root

  property var armed: null

  interval: 3000
  onTriggered: armed = null

  function confirm(key) {
    if (armed === key) { disarm(); return true }
    armed = key
    restart()
    return false
  }

  function disarm() {
    stop()
    armed = null
  }
}
