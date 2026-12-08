pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons

// External monitor brightness over DDC/CI (the first display's level stands for all).
// DDC is slow, so the level is read when something shows it and written on release.
// A read also holds the GPU driver's lock on NVIDIA (the I2C buses are its adapters),
// which stalls every window being drawn or created meanwhile — so reads are kept
// short (the bus is remembered) and rare (a fresh level isn't read again).
Singleton {
  id: root

  property int level: -1          // 0..100, -1 = not available (no DDC/CI)
  readonly property bool available: level >= 0

  property string bus: ""         // the display's I2C bus, found once (finding it is the slow part)
  property real readAt: 0         // when the level was last read
  readonly property int freshFor: 30000

  // force: read even if the level was read a moment ago.
  function refresh(force) {
    if (readProc.running || (!force && Date.now() - readAt < freshFor)) return
    readProc.command = ["sh", "-c", readScript, "sh", bus]
    readProc.running = true
  }
  function set(percent) {
    level = Math.round(Math.max(0, Math.min(100, percent)))
    readAt = Date.now()
    Quickshell.execDetached([Paths.cli, "brightness", String(level)])
  }

  // Prints "<bus> <level>". The remembered bus is tried first; if it no longer answers
  // (another monitor, another port) the displays are detected again.
  readonly property string readScript: `
level() { ddcutil --bus "$1" getvcp 10 --brief 2>/dev/null | awk '{print $4}'; }
bus=$1 v=
[ -n "$bus" ] && v=$(level "$bus")
if [ -z "$v" ]; then
  bus=$(ddcutil detect --brief 2>/dev/null | awk '/I2C bus/ {sub("/dev/i2c-","",$3); print $3; exit}')
  [ -n "$bus" ] && v=$(level "$bus")
fi
echo "$bus $v"`

  Process {
    id: readProc
    stdout: StdioCollector {
      onStreamFinished: {
        const parts = text.trim().split(/\s+/)
        const v = parseInt(parts[1])
        root.bus = /^\d+$/.test(parts[0] || "") ? parts[0] : ""
        root.level = isNaN(v) ? -1 : v
        root.readAt = Date.now()
      }
    }
  }
}
