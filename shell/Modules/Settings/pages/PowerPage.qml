import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// Power mode (and what it really changes), the power button, and the CPU
// scheduler (sched-ext) with a description of every scheduler and mode.
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  property string scxStatus: ""
  property var schedulers: []
  property var modes: []
  property string scxSched: ""
  property string scxMode: ""
  property string pickSched: ""
  property string pickMode: ""

  readonly property var cpu: Power.cpu
  readonly property bool followsPowerMode: (cpu.lavd || "").indexOf("--autopower") >= 0

  // What each scheduler is good at (CachyOS wiki + each scheduler's --help).
  readonly property var schedInfo: ({
    lavd: { label: "LAVD", short: "Gaming & responsive desktop (recommended)",
            text: "<b>Latency-criticality Aware Virtual Deadline.</b> Watches which tasks wake each other up to find the latency-critical ones — game threads, audio, input, the compositor — and runs them first. Built for the Steam Deck. With little load it packs work onto fewer cores so the rest can sleep (core compaction).<br><b>Good for:</b> gaming, a smooth desktop under load, audio." },
    bpfland: { label: "bpfland", short: "Interactive apps first; great under heavy load",
               text: "Gives priority to <b>interactive</b> tasks (ones that run briefly and often wait for input) over background CPU hogs, and places tasks on cores that share cache.<br><b>Good for:</b> staying responsive while compiling, rendering or encoding in the background; gaming; audio." },
    cosmos: { label: "cosmos", short: "Lightweight; keeps tasks on the same core",
              text: "A lightweight scheduler that keeps each task on the <b>same CPU core</b> when the system isn't busy, so caches stay warm and there's little overhead.<br><b>Good for:</b> general use, desktop or server." },
    flash: { label: "flash", short: "Fair and predictable; steady frame times",
             text: "An <b>earliest-deadline-first</b> scheduler: tasks that give the CPU back early are trusted more and run sooner. Aims for fairness and consistent performance.<br><b>Good for:</b> consistent frame times, real-time audio and multimedia, responsiveness when the system is overloaded." },
    beerland: { label: "beerland", short: "Cache locality and many-core scalability",
                text: "Keeps tasks on the same CPU to preserve <b>cache locality</b> and scales well across many cores.<br><b>Good for:</b> cache-heavy work and many-core machines; works well in some games." },
    p2dq: { label: "p2dq", short: "General purpose; balances load between caches",
            text: "<b>“Pick two”</b> load balancing: compares two random CPU groups and sends work to the less busy one, keeping tasks near their cache.<br><b>Good for:</b> servers and desktops; gaming with some tuning." },
    rusty: { label: "rusty", short: "Highly tunable, for many-core / multi-CCD CPUs",
             text: "A user-space Rust part rebalances load between CPU groups (CCDs, NUMA nodes) ten times a second. Very <b>tunable</b>.<br><b>Good for:</b> servers and big many-core CPUs; needs tuning to shine." },
    rustland: { label: "rustland", short: "Decisions made in user space; experimental",
                text: "Makes every scheduling decision in a <b>user-space</b> Rust program and favors interactive work. Mainly a readable template for experimenting — slightly slower than the BPF schedulers.<br><b>Good for:</b> curiosity, low-latency experiments." },
    cake: { label: "cake", short: "Gaming-first, no knobs (experimental)",
            text: "Adapts the CAKE network queueing algorithm to the CPU: sorts tasks into four tiers (critical, interactive, frame, bulk) and keeps work local to each cache on multi-chiplet CPUs. <b>Experimental.</b><br><b>Good for:</b> gaming." },
    pandemonium: { label: "pandemonium", short: "Self-tuning; learns your workload",
                   text: "Classifies tasks by how they behave and a control loop <b>retunes the scheduler every second</b>; it remembers task types across reboots.<br><b>Good for:</b> mixed desktop use, gaming, compiling." },
    flow: { label: "flow", short: "Simple, predictable budget tiers",
            text: "Gives each task a time budget and runs tasks in four tiers by what's left of it — no heuristics or auto-tuning, so behaviour is <b>predictable</b>.<br><b>Good for:</b> desktop multitasking, gaming with apps open in the background." },
    tickless: { label: "tickless", short: "Servers / HPC only (experimental)",
                text: "Routes scheduling to a few CPUs so the others can run without timer interrupts (needs the <i>nohz_full</i> boot option). <b>Experimental, server-oriented</b> — not meant for desktops." },
    forge: { label: "forge", short: "AI-agent tuned (experimental)",
             text: "A base scheduler meant to be tuned by an AI agent for one specific workload. <b>Not production-ready.</b>" },
    mlfq: { label: "mlfq", short: "Multi-level feedback queue (experimental)",
            text: "The classic textbook design: tasks that use a lot of CPU drop to lower-priority queues, short interactive tasks stay on top. <b>Experimental.</b>" }
  })
  readonly property var modeInfo: ({
    Auto: "The scheduler's own default tuning." ,
    Gaming: "Favors consistent game performance: all cores, fast cores first.",
    LowLatency: "Shortest response times, at some cost in throughput (audio, streaming).",
    PowerSave: "Prefers fewer / efficient cores so the rest can sleep. Saves power, costs some speed.",
    Server: "Maximum throughput for background work; responsiveness matters less."
  })

  function sched(name) { return schedInfo[name] || { label: name, short: "", text: "" } }
  function ghz(khz) { return khz ? (Number(khz) / 1e6).toFixed(2) + " GHz" : "" }

  function refreshScx() { scxGet.running = true }
  Component.onCompleted: { refreshScx(); scxList.running = true; Power.refresh() }

  Process {
    id: scxGet
    command: ["scxctl", "get"]
    stdout: StdioCollector {
      onStreamFinished: {
        page.scxStatus = text.trim()
        const m = text.match(/running (\w+)(?: in (\w+) mode)?/i)
        page.scxSched = m ? m[1].toLowerCase() : ""
        page.scxMode = m && m[2] ? m[2] : ""
        if (!page.pickSched) page.pickSched = page.scxSched
        if (!page.pickMode) page.pickMode = page.scxMode
      }
    }
  }
  Process {
    id: scxList
    command: ["scxctl", "list"]
    stdout: StdioCollector { onStreamFinished: { const m = text.match(/\[(.*)\]/); page.schedulers = m ? m[1].split(",").map(s => s.trim().replace(/"/g, "")) : [] } }
  }
  Process {
    id: scxModes
    command: ["scxctl", "modes", "--sched", page.pickSched || "lavd"]
    stdout: StdioCollector { onStreamFinished: { const m = text.match(/\[(.*)\]/); page.modes = m ? m[1].split(",").map(s => s.trim()) : [] } }
  }
  onPickSchedChanged: if (pickSched) scxModes.running = true
  Process {
    id: scxSwitch
    onExited: { page.refreshScx(); Power.refresh() }
  }

  // ---- power mode -------------------------------------------------------------
  Banner {
    Layout.fillWidth: true
    visible: Power.error !== ""
    icon: "󰀦"
    tint: Theme.orange
    text: Power.error
    onDismissed: Power.error = ""
  }

  SettingsGroup {
    title: "Power mode"
    help: "Power modes tell the CPU how eagerly to speed up (its <b>energy performance preference</b>), and Power saver also turns CPU boost off.<br>They <b>don't</b> change your graphics card: NVIDIA cards pick their own clocks from the load. On a desktop there's no fan or power-limit profile either (laptops may have one)."
    footer: Power.effective >= 0 && Power.effective !== Power.profile
      ? "The CPU is still in its previous mode — switching didn't take effect."
      : ""

    Repeater {
      model: [
        { profile: PowerProfile.PowerSaver, icon: "󰌪", tint: "green", label: "Power saver", sub: "Speeds up reluctantly, boost off. Quieter and cooler.",
          help: "Energy preference <b>power</b>: the CPU stays at low clocks unless there's sustained work, and boost is turned off. Lowest heat, noise and power draw; things feel a bit slower." },
        { profile: PowerProfile.Balanced, icon: "󰾅", tint: "blue", label: "Balanced", sub: "Speeds up quickly when there's work. The everyday default.",
          help: "Energy preference <b>balance_performance</b>: the CPU ramps up fast when you do something and drops back when idle. Full boost is available. Best for nearly everything, including games." },
        { profile: PowerProfile.Performance, icon: "󰓅", tint: "red", label: "Performance", sub: "Runs at top clocks as soon as possible. More heat and power.",
          help: "Energy preference <b>performance</b>: the CPU jumps to its highest clocks immediately and stays there longer. A few percent faster in some workloads, at noticeably more heat and power. Steam games launched with <i>game-performance</i> switch to it automatically." }
      ]
      SettingsRow {
        required property var modelData
        anchor: "power.profile"
        visible: modelData.profile !== PowerProfile.Performance || Power.hasPerformance
        icon: modelData.icon
        iconTint: Theme[modelData.tint]
        title: modelData.label
        subtitle: modelData.sub
        help: modelData.help
        resettable: false
        clickable: !Power.switching
        onClicked: Power.set(modelData.profile)
        Glyph { text: Power.profile === modelData.profile ? "󰄬" : ""; color: Theme.accent; size: Theme.fontLg }
      }
    }
  }

  SettingsGroup {
    title: "What the CPU is doing"
    help: "Read live from the kernel, so you can see whether the power mode actually took effect."

    InfoRow {
      anchor: "power.cpu"
      title: "Energy preference"
      help: "The hint the CPU uses to choose clocks: <b>performance</b> → <b>balance_performance</b> → <b>balance_power</b> → <b>power</b>. The power mode sets it."
      value: page.cpu.epp || "not available"
    }
    InfoRow {
      title: "Boost"
      help: "Boost (AMD Precision Boost / Intel Turbo Boost) lets cores run well above their base clock when there's thermal headroom. Without it, the CPU never goes above its base clock."
      value: Power.boostBlocked ? "Unavailable — turned off in the BIOS"
           : page.cpu.boost === "1" ? "On" : page.cpu.boost === "0" ? "Off" : "—"
    }
    InfoRow {
      title: "Clock speed"
      help: "Base: the clock the CPU guarantees. Max: the highest boost clock it reports. Highest now: the fastest core at this moment (idle cores run slower)."
      value: (page.cpu.nominalmhz ? "Base " + (page.cpu.nominalmhz / 1000).toFixed(2) + " GHz" : "")
           + (page.cpu.maxkhz && !Power.boostBlocked ? " · max " + page.ghz(page.cpu.maxkhz) : "")
           + (page.cpu.nowkhz ? " · highest now " + page.ghz(page.cpu.nowkhz) : "")
    }
    InfoRow {
      title: "Driver"
      help: "<b>amd-pstate-epp</b> (AMD) or <b>intel_pstate</b> lets the CPU pick its own clocks from the energy preference — the most efficient way. The governor shown after it is mostly a formality in this mode."
      value: (page.cpu.driver || "—") + (page.cpu.governor ? " · " + page.cpu.governor : "")
    }
    SettingsRow {
      visible: Power.boostBlocked
      icon: "󰀦"
      iconTint: Theme.orange
      title: "Your CPU is running without boost"
      subtitle: "In the BIOS setup: set the base clock (BCLK) back to 100 MHz — on ASUS any other value turns on “OC Mode”, which disables boost — and make sure Core Performance Boost is enabled. Your power modes should work again too."
      resettable: false
      PushButton { text: "Check again"; onClicked: Power.refresh() }
    }
  }

  SettingsGroup {
    title: "Buttons"
    ChoiceRow {
      key: "power.powerButton"
      title: "When the power button is pressed"
      options: [
        { value: "menu", label: "Show the power menu" }, { value: "lock", label: "Lock the screen" },
        { value: "suspend", label: "Sleep" }, { value: "poweroff", label: "Shut down" }, { value: "ignore", label: "Do nothing" }
      ].filter(o => o.value !== "suspend" || Power.canSuspend)
    }
    NavRow {
      visible: Power.canSuspend
      title: "Sleep when idle"
      value: Settings.get("idle.suspendAfter") ? Math.round(Settings.get("idle.suspendAfter") / 60) + " min" : "Never"
      onClicked: page.nav.open("lock", "idle.suspendAfter")
    }
  }

  // ---- scheduler --------------------------------------------------------------
  SettingsGroup {
    title: "CPU scheduler (sched-ext)"
    help: "The <b>scheduler</b> decides which program runs on which CPU core, and for how long — thousands of times a second. CachyOS's kernel ships a good one (<b>BORE</b>); <b>sched-ext</b> lets you swap in specialised schedulers while the system runs, e.g. one that prioritises game threads.<br>If anything misbehaves, the kernel falls back to BORE on its own."
    footer: "Switching asks for your password and lasts until the next restart (Login & Boot sets the one used at startup)."

    InfoRow {
      anchor: "power.scheduler"
      title: "Running"
      value: page.scxSched ? "scx_" + page.scxSched + (page.scxMode ? " · " + page.scxMode + " mode" : "") : (page.scxStatus ? "Kernel default (BORE)" : "…")
    }
    InfoRow {
      visible: page.scxSched === "lavd"
      title: "Follows the power mode"
      help: "In Auto mode, LAVD can either judge from the CPU load (<b>autopilot</b>) or follow your power mode (<b>autopower</b>): Power saver → saves power, Balanced → balanced, Performance → performance."
      value: page.followsPowerMode ? "Yes (autopower)" : "No — it adapts to the CPU load (autopilot)"
    }
    SettingsRow {
      title: "Switch to"
      resettable: false
      Dropdown {
        options: page.schedulers.map(s => ({ value: s, label: "scx_" + s, sublabel: page.sched(s).short }))
        value: page.pickSched
        popupWidth: 360
        onActivated: v => { page.pickSched = v; page.pickMode = "" }
      }
      Dropdown {
        visible: page.modes.length > 0
        options: page.modes.map(m => ({ value: m, label: m, sublabel: page.modeInfo[m] || "" }))
        value: page.pickMode
        popupWidth: 360
        placeholder: "Mode…"
        onActivated: v => page.pickMode = v
      }
      PushButton {
        text: "Switch"
        enabled: page.pickSched !== "" && !scxSwitch.running && (page.pickSched !== page.scxSched || (page.pickMode && page.pickMode !== page.scxMode))
        onClicked: {
          scxSwitch.command = ["scxctl", "switch", "--sched", page.pickSched].concat(page.pickMode ? ["--mode", page.pickMode] : [])
          scxSwitch.running = true
        }
      }
    }
    // About the scheduler (and mode) picked above.
    Item {
      readonly property bool isRow: true
      Layout.fillWidth: true
      visible: page.sched(page.pickSched).text !== ""
      implicitHeight: about.implicitHeight + 24
      Rectangle { anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right; anchors.leftMargin: 14; height: 1; color: Theme.border }
      Text {
        id: about
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: 14
        anchors.rightMargin: 14
        text: page.sched(page.pickSched).text
              + (page.pickMode && page.modeInfo[page.pickMode] ? "<br><b>" + page.pickMode + " mode:</b> " + page.modeInfo[page.pickMode] : "")
        textFormat: Text.StyledText
        wrapMode: Text.Wrap
        color: Theme.foregroundDim
        lineHeight: 1.15
        font.family: Theme.fontFamilyUi
        font.pixelSize: Theme.fontSm + 1
      }
    }
  }
}
