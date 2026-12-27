import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// Graphics & Hardware: what this machine has (CPU, GPUs) and the settings
// HyprAzur applies to suit it (core/src/hardware.rs).
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  readonly property var plan: planCli.data
  readonly property var hw: plan ? plan.profile : null
  readonly property var cpu: hw ? hw.cpu : ({})
  readonly property var gpus: hw ? hw.gpus : []
  readonly property var display: gpus.find(g => hw && g.slot === hw.display) || null
  readonly property var env: plan ? plan.env : ({})
  readonly property var restartBrowsers: plan ? plan.runningBrowsers.filter(b => b.needsRestart).map(b => b.command) : []

  function refresh() { planCli.run() }
  Component.onCompleted: refresh()
  // Re-read after a switch was saved (Settings writes the files, then we show the new state).
  Connections { target: Settings; function onRevisionChanged() { refreshLater.restart() } }
  Timer { id: refreshLater; interval: 700; onTriggered: page.refresh() }

  CliJson { id: planCli; command: [Paths.cli, "hardware", "plan"] }

  CliErrorBanner { sources: [planCli]; prefix: "Couldn't read this computer's hardware: " }

  function vendorName(v) { return ({ nvidia: "NVIDIA", amd: "AMD", intel: "Intel" })[v] || v }
  function gpuIcon(v) { return v === "nvidia" ? "󰾲" : "󰢮" }

  // ---- what this machine has --------------------------------------------------------
  SettingsGroup {
    title: "This computer"

    InfoRow {
      anchor: "hardware.cpu"
      icon: "󰻠"
      iconTint: Theme.blue
      title: page.cpu.model || "Processor"
      subtitle: page.cpu.cores ? `${page.cpu.cores} cores, ${page.cpu.threads} threads` +
        (page.cpu.x3d ? (page.cpu.x3dDualCcd ? " · 3D V-Cache on one of two CCDs" : " · 3D V-Cache") : "") +
        (page.cpu.hybrid ? " · performance + efficiency cores" : "") : ""
      value: page.cpu.pstate || ""
    }
    Repeater {
      model: page.gpus
      InfoRow {
        required property var modelData
        icon: page.gpuIcon(modelData.vendor)
        iconTint: modelData.vendor === "nvidia" ? Theme.green : modelData.vendor === "amd" ? Theme.red : Theme.blue
        title: page.vendorName(modelData.vendor) + " " + modelData.name
        subtitle: [
          modelData.integrated ? "Integrated" : "Dedicated",
          modelData.vramGiB ? modelData.vramGiB + " GB" : "",
          modelData.slot === (page.hw ? page.hw.display : "") ? "drives the screens" : (page.hw && page.hw.hybrid ? "used for demanding apps" : ""),
        ].filter(x => x).join(" · ")
        value: modelData.vendor === "nvidia"
          ? (modelData.proprietary ? "nvidia " + (modelData.driverVersion || "") + (modelData.openModules ? " (open)" : "") : modelData.driver)
          : modelData.driver
      }
    }
    InfoRow {
      icon: "󰍛"
      iconTint: Theme.magenta
      title: "Memory"
      value: page.hw ? page.hw.memoryGiB + " GB" : ""
    }
  }

  Banner {
    Layout.fillWidth: true
    visible: !!page.plan && page.plan.vaapi.driver !== "" && !page.plan.vaapi.installed
    dismissible: false
    icon: "󰀦"
    tint: Theme.orange
    text: page.plan ? `The video driver for your GPU isn't installed (${page.plan.vaapi.package}), so videos decode on the CPU.` : ""
    actionText: "Install…"
    onAction: Cli.term([Paths.cli, "pkg", "install", page.plan.vaapi.package], { hold: true })
  }

  // Problems detection found that HyprAzur can't fix by itself (e.g. NVIDIA without modesetting).
  Repeater {
    model: page.plan ? (page.plan.warnings || []).filter(w => !page.plan.vaapi.package || !w.includes(page.plan.vaapi.package)) : []
    Banner {
      required property string modelData
      dismissible: false
      Layout.fillWidth: true
      icon: "󰀦"
      tint: Theme.red
      text: modelData
    }
  }

  // ---- what HyprAzur does about it -------------------------------------------------
  SettingsGroup {
    title: "Tuned for your hardware"
    help: "HyprAzur reads which CPU and GPUs this computer has and picks the matching settings. If you swap your graphics card, the settings follow it at the next login."
    footer: "Session variables change at the next login. Browsers pick up their setting when restarted."

    SwitchRow {
      key: "hardware.sessionEnv"
      icon: "󰾲"
      iconTint: Theme.green
      title: "Graphics drivers for apps"
      subtitle: Object.keys(page.env).filter(k => k !== "__GL_SHADER_DISK_CACHE_SIZE" && k !== "MESA_SHADER_CACHE_MAX_SIZE").map(k => k + "=" + page.env[k]).join("   ") || "Nothing needed for this GPU"
    }
    SwitchRow {
      key: "hardware.browserVideo"
      icon: "󰕧"
      iconTint: Theme.red
      title: "Video decoding on the GPU in browsers"
      subtitle: !page.plan ? "" : page.plan.browserFeatures.length
        ? "On for " + page.hw.browsers.map(b => b.command).join(", ") + (page.restartBrowsers.length ? " — restart " + page.restartBrowsers.join(", ") + " to use it" : "")
        : page.display && page.display.vendor !== "nvidia" ? "Chromium does this on " + page.vendorName(page.display.vendor) + " GPUs by default" : "Off"
      PushButton {
        visible: page.restartBrowsers.length > 0
        text: "Restart browser"
        onClicked: Quickshell.execDetached(["sh", "-c", 'for b in "$@"; do pkill -x "$b"; done; sleep 1.5; for b in "$@"; do app2unit -- "$b" & done', "sh"].concat(page.restartBrowsers))
      }
    }
    SwitchRow {
      key: "hardware.shaderCache"
      icon: "󰊗"
      iconTint: Theme.orange
      title: "Bigger shader cache for games"
      subtitle: page.env.__GL_SHADER_DISK_CACHE_SIZE || page.env.MESA_SHADER_CACHE_MAX_SIZE ? "12 GB instead of the driver's default" : "Off"
    }
    SwitchRow {
      visible: !!page.plan && !!page.plan.offload
      key: "hardware.offloadApps"
      icon: "󰍹"
      iconTint: Theme.magenta
      title: "Demanding apps on the " + (page.plan && page.plan.offload ? page.plan.offload.gpu : "dedicated GPU")
      subtitle: page.plan && page.plan.offload ? (page.plan.offload.installed ? "Apps that ask for it start with " + page.plan.offload.command
                                                                                : "Needs the nvidia-prime package") : ""
      PushButton {
        visible: !!page.plan && !!page.plan.offload && !page.plan.offload.installed
        text: "Install…"
        onClicked: Cli.term([Paths.cli, "pkg", "install", "nvidia-prime"], { hold: true })
      }
    }
  }

  // ---- processor ----------------------------------------------------------------------
  SettingsGroup {
    title: "Processor"
    InfoRow {
      title: "Boost"
      help: "Lets the cores run above their base clock when there's headroom. Off means the BIOS has it disabled — the Power page explains how to turn it on."
      value: page.cpu.boost ? "Available" : "Turned off in the BIOS"
    }
    InfoRow {
      visible: !!page.cpu.x3d
      title: "3D V-Cache"
      help: page.cpu.x3dDualCcd
        ? "Your CPU has two core groups (CCDs) and only one has the extra cache. <b>Cache</b> mode sends games to the cache CCD first (best for most games); <b>frequency</b> prefers the faster CCD (best for other work). Needs the CPPC option set to “Driver” in the BIOS."
        : "Every core of your CPU shares the extra 3D cache, so games benefit automatically — there's nothing to tune."
      value: page.cpu.x3dDualCcd ? (page.cpu.x3dMode ? "Mode: " + page.cpu.x3dMode : "Mode switch not available (BIOS CPPC: Driver)") : "Shared by all cores"
    }
    SettingsRow {
      visible: !!page.cpu.x3dDualCcd && page.cpu.x3dMode !== ""
      title: "Prefer"
      resettable: false
      PushButton { text: "Cache (games)"; onClicked: Cli.term(["sh", "-c", "echo cache | sudo tee /sys/bus/platform/drivers/amd_x3d_vcache/AMDI*/amd_x3d_mode"], { hold: true }) }
      PushButton { text: "Frequency"; onClicked: Cli.term(["sh", "-c", "echo frequency | sudo tee /sys/bus/platform/drivers/amd_x3d_vcache/AMDI*/amd_x3d_mode"], { hold: true }) }
    }
    InfoRow {
      visible: !!page.cpu.hybrid
      title: "Performance and efficiency cores"
      help: "Your CPU mixes fast and power-saving cores. The LAVD and bpfland schedulers (Power page) place games and interactive apps on the fast ones."
      value: "Handled by the scheduler"
    }
    NavRow {
      title: "Power mode and CPU scheduler"
      onClicked: page.nav.open("power", "")
    }
  }

  // ---- games -----------------------------------------------------------------------
  SettingsGroup {
    title: "Games on this computer"
    help: "<b>game-performance</b> switches to the Performance power mode while a game runs. " +
          "<b>dlss-swapper</b> (RTX cards) makes games use the newest DLSS version. " +
          "<b>prime-run</b> (two-GPU laptops) runs the game on the dedicated GPU."
    ButtonRow {
      anchor: "hardware.launch"
      title: "Steam launch options for this hardware"
      subtitle: page.plan ? page.plan.gaming.launch : ""
      buttonText: "Copy"
      buttonIcon: "󰆏"
      onPressed: { Quickshell.execDetached(["wl-copy", page.plan.gaming.launch]); buttonText = "Copied" }
    }
    NavRow {
      title: "Gaming settings"
      onClicked: page.nav.open("gaming", "")
    }
  }
}
