pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons

// External monitor brightness over DDC/CI (the first display's level stands for all).
// DDC is slow, so the level is read when something shows it and written on release.
Singleton {
  id: root

  property int level: -1          // 0..100, -1 = not available (no DDC/CI)
  readonly property bool available: level >= 0

  function refresh() { if (!readProc.running) readProc.running = true }
  function set(percent) {
    level = Math.round(Math.max(0, Math.min(100, percent)))
    Quickshell.execDetached([Paths.cli, "brightness", String(level)])
  }

  Process {
    id: readProc
    command: ["sh", "-c", "bus=$(ddcutil detect --brief 2>/dev/null | awk '/I2C bus/ {sub(\"/dev/i2c-\",\"\",$3); print $3; exit}'); [ -n \"$bus\" ] && ddcutil --bus \"$bus\" getvcp 10 --brief 2>/dev/null | awk '{print $4}'"]
    stdout: StdioCollector { onStreamFinished: { const v = parseInt(text); root.level = isNaN(v) ? -1 : v } }
  }
}
