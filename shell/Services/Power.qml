pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower

// Power modes (power-profiles-daemon) and what they actually do to the CPU.
// Switching goes through powerprofilesctl so a failure is reported instead of
// silently ignored, and the CPU readout (energy preference, boost, clocks)
// shows whether the mode took effect.
Singleton {
  id: root

  readonly property int profile: PowerProfiles.profile
  readonly property bool hasPerformance: PowerProfiles.hasPerformanceProfile
  property string error: ""
  readonly property bool switching: setProc.running
  // Whether the system allows sleep (logind CanSuspend). system/apply.sh turns
  // it off on NVIDIA desktops; every "Sleep" button and setting hides then.
  property bool canSuspend: true

  // sysfs readout (refresh() re-reads it).
  property var cpu: ({})

  readonly property var names: ({ [PowerProfile.PowerSaver]: "power-saver", [PowerProfile.Balanced]: "balanced", [PowerProfile.Performance]: "performance" })

  // The mode the CPU is really in, judged from its energy preference (EPP);
  // differs from `profile` when switching failed.
  readonly property int effective: {
    const epp = cpu.epp || ""
    if (epp === "performance") return PowerProfile.Performance
    if (epp === "power" || epp === "balance_power") return PowerProfile.PowerSaver
    if (epp === "balance_performance" || epp === "default") return PowerProfile.Balanced
    return -1
  }

  // Boost is unavailable when the CPU doesn't report it (AMD: no "cpb" flag),
  // which almost always means it was turned off in the firmware setup.
  readonly property bool boostBlocked: cpu.vendor === "AuthenticAMD" ? cpu.cpb === false : false

  function set(p) {
    const name = names[p]
    if (!name) return
    root.error = ""
    setProc.command = ["powerprofilesctl", "set", name]
    setProc.running = true
  }

  function refresh() { infoProc.running = true; sleepProc.running = true }

  // A failure message in plain words, with what to do about it.
  function explain(raw) {
    if (/boost/.test(raw) && /Invalid argument/.test(raw))
      return root.boostBlocked
        ? "CPU boost is off in your firmware (BIOS/UEFI), and the power modes need it. Check that “Core Performance Boost” (AMD) or “Turbo Boost” (Intel) is enabled — and on ASUS boards, that the base clock (BCLK) is 100 MHz: any other value turns on “OC Mode”, which disables boost. Then restart."
        : "The CPU refused the boost setting the power mode needs (" + raw.trim() + ")."
    if (/not.*running|ServiceUnknown|Failed to connect/i.test(raw)) return "power-profiles-daemon isn't running (systemctl status power-profiles-daemon)."
    return raw.trim() || "Switching the power mode failed."
  }

  Process {
    id: setProc
    stderr: StdioCollector { id: setErr }
    onExited: code => {
      root.error = code === 0 ? "" : root.explain(setErr.text)
      root.refresh()
    }
  }

  Process {
    id: infoProc
    command: ["sh", "-c", `
      d=/sys/devices/system/cpu/cpu0/cpufreq
      r() { cat "$1" 2>/dev/null; }
      echo "driver=$(r $d/scaling_driver)"
      echo "governor=$(r $d/scaling_governor)"
      echo "epp=$(r $d/energy_performance_preference)"
      echo "boost=$(r /sys/devices/system/cpu/cpufreq/boost)"
      echo "maxkhz=$(r $d/cpuinfo_max_freq)"
      echo "nominalmhz=$(r /sys/devices/system/cpu/cpu0/acpi_cppc/nominal_freq)"
      echo "nowkhz=$(cat /sys/devices/system/cpu/cpu*/cpufreq/scaling_cur_freq 2>/dev/null | sort -n | tail -1)"
      echo "pstate=$(r /sys/devices/system/cpu/amd_pstate/status)"
      echo "platform=$(r /sys/firmware/acpi/platform_profile)"
      echo "vendor=$(awk -F': ' '/^vendor_id/ {print $2; exit}' /proc/cpuinfo)"
      echo "cpb=$(grep -m2 -E '^(flags|power management)' /proc/cpuinfo | grep -qw cpb && echo yes || echo no)"
      echo "lavd=$(ps -o args= -C scx_lavd 2>/dev/null | head -1)"
    `]
    stdout: StdioCollector {
      onStreamFinished: {
        const out = {}
        for (const line of text.split("\n")) {
          const i = line.indexOf("=")
          if (i > 0) out[line.slice(0, i)] = line.slice(i + 1).trim()
        }
        out.cpb = out.cpb === "yes"
        root.cpu = out
      }
    }
  }

  Process {
    id: sleepProc
    command: ["busctl", "call", "org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.login1.Manager", "CanSuspend"]
    // `s "yes"`; "challenge" still sleeps after asking. Unknown (no output) keeps it allowed.
    stdout: StdioCollector { onStreamFinished: { const m = text.match(/"(\w+)"/); if (m) root.canSuspend = m[1] === "yes" || m[1] === "challenge" } }
  }

  Component.onCompleted: refresh()
  Connections {
    target: PowerProfiles
    function onProfileChanged() { root.refresh() }
  }
}
