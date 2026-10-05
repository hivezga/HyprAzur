pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// CPU / memory / GPU usage and temperatures, sampled every 2 s.
// Sampling only runs while something in the shell shows these numbers.
Singleton {
  id: root

  property int users: 0           // widgets showing stats register here
  readonly property bool running: users > 0

  property real cpu: 0            // 0..1
  property real cpuTemp: 0        // °C
  property real mem: 0            // 0..1
  property real memUsedGiB: 0
  property real gpu: 0            // 0..1
  property real gpuTemp: 0
  property real vramUsedGiB: 0

  property var _lastCpu: null

  // Tiny procfs/sysfs files: blocking reads cost microseconds and keep text() fresh.
  FileView { id: stat; path: "/proc/stat"; blockAllReads: true }
  FileView { id: meminfo; path: "/proc/meminfo"; blockAllReads: true }
  // hwmon numbering changes between boots: find the CPU sensor by name once.
  property string cpuTempPath: ""
  FileView { id: cpuTempFile; path: root.cpuTempPath; printErrors: false; blockAllReads: true }
  Process {
    running: true
    command: ["sh", "-c", "for h in /sys/class/hwmon/hwmon*; do case $(cat $h/name) in k10temp|coretemp|zenpower) echo $h/temp1_input; exit;; esac; done"]
    stdout: StdioCollector { onStreamFinished: root.cpuTempPath = text.trim() }
  }

  Timer {
    interval: 2000
    repeat: true
    triggeredOnStart: true
    running: root.running
    onTriggered: {
      stat.reload()
      const fields = stat.text().split("\n")[0].trim().split(/\s+/).slice(1).map(Number)
      const idle = fields[3] + fields[4]
      const total = fields.reduce((a, b) => a + b, 0)
      if (root._lastCpu) {
        const dt = total - root._lastCpu.total
        root.cpu = dt > 0 ? 1 - (idle - root._lastCpu.idle) / dt : 0
      }
      root._lastCpu = { idle: idle, total: total }

      meminfo.reload()
      const m = {}
      for (const line of meminfo.text().split("\n")) {
        const parts = line.split(/:\s+/)
        if (parts.length === 2) m[parts[0]] = parseInt(parts[1])
      }
      if (m.MemTotal) {
        root.mem = 1 - m.MemAvailable / m.MemTotal
        root.memUsedGiB = (m.MemTotal - m.MemAvailable) / 1048576
      }

      if (root.cpuTempPath) cpuTempFile.reload()
      const t = root.cpuTempPath ? parseInt(cpuTempFile.text()) : NaN
      if (!isNaN(t)) root.cpuTemp = t / 1000
    }
  }

  // One long-running nvidia-smi instead of spawning a process every tick.
  Process {
    running: root.running
    command: ["nvidia-smi", "--query-gpu=utilization.gpu,temperature.gpu,memory.used", "--format=csv,noheader,nounits", "-l", "2"]
    stdout: SplitParser {
      onRead: line => {
        const v = line.split(",").map(s => parseFloat(s))
        if (v.length >= 3 && !isNaN(v[0])) {
          root.gpu = v[0] / 100
          root.gpuTemp = v[1]
          root.vramUsedGiB = v[2] / 1024
        }
      }
    }
  }
}
