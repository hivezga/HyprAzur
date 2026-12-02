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
  // The GPU that drives the screens: "nvidia", "amd", or "" (Intel and others report no
  // usage without root). On a hybrid laptop that's the integrated one, so the dedicated
  // GPU is never queried (nvidia-smi would keep it awake and drain the battery).
  property string gpuKind: ""
  property string gpuDevice: ""   // /sys/class/drm/cardN/device
  property string gpuTempPath: ""
  readonly property bool hasGpu: gpuKind !== ""

  property var _lastCpu: null

  // Tiny procfs/sysfs files: blocking reads cost microseconds and keep text() fresh.
  FileView { id: stat; path: "/proc/stat"; blockAllReads: true }
  FileView { id: meminfo; path: "/proc/meminfo"; blockAllReads: true }
  // hwmon numbering changes between boots: find the CPU sensor by name once.
  property string cpuTempPath: ""
  FileView { id: cpuTempFile; path: root.cpuTempPath; printErrors: false; blockAllReads: true }
  Process {
    running: true
    command: ["sh", "-c", "for h in /sys/class/hwmon/hwmon*; do case $(cat $h/name) in k10temp|coretemp|zenpower|cpu_thermal) echo $h/temp1_input; exit;; esac; done; "
      + "for z in /sys/class/thermal/thermal_zone*; do [ \"$(cat $z/type)\" = x86_pkg_temp ] && { echo $z/temp; exit; }; done"]
    stdout: StdioCollector { onStreamFinished: root.cpuTempPath = text.trim() }
  }
  // Prints "<vendor> <device dir> <temp file>" for the GPU the firmware booted the screens
  // on (boot_vga); with no such flag, the only GPU if there's just one.
  Process {
    running: true
    command: ["sh", "-c", "pick() { t=$(ls $1/hwmon/hwmon*/temp1_input 2>/dev/null | head -n1); echo \"$(cat $1/vendor) $1 $t\"; exit; }; n=0; "
      + "for c in /sys/class/drm/card[0-9]*; do [ -e $c/device/vendor ] || continue; n=$((n+1)); only=$c/device; "
      + "[ \"$(cat $c/device/boot_vga 2>/dev/null)\" = 1 ] && pick $c/device; done; [ $n = 1 ] && pick $only"]
    stdout: StdioCollector {
      onStreamFinished: {
        const [vendor, dev, temp] = text.trim().split(" ")
        root.gpuDevice = dev || ""
        root.gpuTempPath = temp || ""
        root.gpuKind = vendor === "0x10de" ? "nvidia" : vendor === "0x1002" && dev ? "amd" : ""
      }
    }
  }
  FileView { id: amdBusy; path: root.gpuKind === "amd" ? root.gpuDevice + "/gpu_busy_percent" : ""; printErrors: false; blockAllReads: true }
  FileView { id: amdVram; path: root.gpuKind === "amd" ? root.gpuDevice + "/mem_info_vram_used" : ""; printErrors: false; blockAllReads: true }
  FileView { id: amdTemp; path: root.gpuKind === "amd" ? root.gpuTempPath : ""; printErrors: false; blockAllReads: true }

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

      if (root.gpuKind === "amd") {
        amdBusy.reload(); amdVram.reload(); amdTemp.reload()
        const busy = parseInt(amdBusy.text()), vram = parseInt(amdVram.text()), gt = parseInt(amdTemp.text())
        if (!isNaN(busy)) root.gpu = busy / 100
        if (!isNaN(vram)) root.vramUsedGiB = vram / 1073741824
        if (!isNaN(gt)) root.gpuTemp = gt / 1000
      }
    }
  }

  // One long-running nvidia-smi instead of spawning a process every tick.
  Process {
    running: root.running && root.gpuKind === "nvidia"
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
