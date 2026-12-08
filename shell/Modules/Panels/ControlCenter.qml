import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.Commons
import qs.Components
import qs.Services

// Control center: you, quick toggles, volume and brightness, what's playing.
// A tile's chevron (or the volume row's) slides its detail view in — sound,
// network, Bluetooth or power — with Back to return.
Item {
  id: cc

  // "" = the overview; audio | network | bluetooth | power = a detail view.
  property string detail: ""
  readonly property bool inDetail: detail !== ""
  // The detail view stays loaded while it fades out after Back.
  property string shownDetail: ""
  onDetailChanged: if (detail) shownDetail = detail

  implicitWidth: 400
  implicitHeight: inDetail ? detailCol.implicitHeight : main.implicitHeight
  // Only once it's open (switching views, a row appearing): animating from nothing as
  // the panel is created would resize its window on every frame.
  property bool settled: false
  Behavior on implicitHeight { enabled: cc.settled; NumberAnimation { duration: Theme.anim; easing.type: Theme.easing } }

  property string uptime: ""
  Component.onCompleted: { NightLight.users++; uptimeFile.reload() }
  // Brightness is read once the panel has arrived: the read stalls drawing (see Brightness).
  Timer { interval: 200; running: true; onTriggered: cc.settled = true }
  Timer { interval: 600; running: true; onTriggered: Brightness.refresh() }
  Component.onDestruction: NightLight.users--

  FileView {
    id: uptimeFile
    path: "/proc/uptime"
    onLoaded: {
      const s = Math.floor(parseFloat(text().split(" ")[0]))
      const d = Math.floor(s / 86400), h = Math.floor(s % 86400 / 3600), m = Math.floor(s % 3600 / 60)
      cc.uptime = "Up " + (d ? d + "d " : "") + (h ? h + "h " : "") + m + "m"
    }
  }

  readonly property var modeNames: ({ [PowerProfile.PowerSaver]: "Power saver", [PowerProfile.Balanced]: "Balanced", [PowerProfile.Performance]: "Performance" })
  function nextMode() {
    const order = [PowerProfile.PowerSaver, PowerProfile.Balanced].concat(Power.hasPerformance ? [PowerProfile.Performance] : [])
    Power.set(order[(order.indexOf(Power.profile) + 1) % order.length])
  }

  // ---- overview -----------------------------------------------------------------
  ColumnLayout {
    id: main
    width: parent.width
    spacing: Theme.pad + 2
    opacity: cc.inDetail ? 0 : 1
    visible: opacity > 0
    transform: Translate { x: cc.inDetail ? -40 : 0; Behavior on x { NumberAnimation { duration: Theme.anim; easing.type: Theme.easing } } }
    Behavior on opacity { NumberAnimation { duration: Theme.animFast } }

    // You, and session buttons.
    RowLayout {
      Layout.fillWidth: true
      spacing: 12
      Avatar { size: 42 }
      ColumnLayout {
        Layout.fillWidth: true
        spacing: 0
        StyledText { Layout.fillWidth: true; text: Account.name; font.pixelSize: Theme.fontMd + 1; font.weight: Font.DemiBold }
        StyledText { Layout.fillWidth: true; text: cc.uptime; font.pixelSize: Theme.fontXs + 1; color: Theme.foregroundDim }
      }
      IconButton { icon: "󰒓"; iconSize: Theme.fontLg; implicitWidth: 36; implicitHeight: 36; onClicked: ShellState.openSettings("") }
      IconButton { icon: "󰌾"; iconSize: Theme.fontLg; implicitWidth: 36; implicitHeight: 36; onClicked: { ShellState.panel = ""; Cli.hyprazur(["power", "lock"]) } }
      IconButton { icon: "󰐥"; iconSize: Theme.fontLg; iconColor: Theme.red; implicitWidth: 36; implicitHeight: 36; onClicked: ShellState.openSession() }
    }

    GridLayout {
      Layout.fillWidth: true
      columns: 2
      columnSpacing: 8
      rowSpacing: 8

      QuickTile {
        icon: Net.icon
        // On a cable: "Ethernet", and the tile still switches Wi-Fi.
        title: Net.wiredUp ? "Ethernet" : Net.wifi ? "Wi-Fi" : "Network"
        subtitle: Net.wiredUp ? (Net.wifi ? (Net.wifiEnabled ? "Connected · Wi-Fi on" : "Connected · Wi-Fi off") : "Connected")
                : Net.wifi && !Net.wifiEnabled ? "Off" : Net.label
        on: Net.wiredUp || (Net.wifi ? Net.wifiEnabled && Net.wifiUp : Net.online)
        hasDetail: true
        onToggled: if (Net.wifi) Net.setWifiEnabled(!Net.wifiEnabled); else cc.detail = "network"
        onOpened: cc.detail = "network"
      }
      QuickTile {
        icon: Bt.icon
        title: "Bluetooth"
        subtitle: !Bt.available ? "No adapter" : !Bt.enabled ? "Off" : Bt.connected.length ? Bt.connected[0].name : "On"
        on: Bt.enabled
        hasDetail: Bt.available
        onToggled: Bt.setEnabled(!Bt.enabled)
        onOpened: cc.detail = "bluetooth"
      }
      QuickTile {
        icon: Notifs.dnd ? "󰂛" : "󰂚"
        title: "Do not disturb"
        subtitle: Notifs.dnd ? "Popups are silenced" : "Off"
        on: Notifs.dnd
        onToggled: Notifs.toggleDnd()
      }
      QuickTile {
        icon: "󰖔"
        title: "Night Light"
        subtitle: NightLight.active ? "Warmer colors" : "Off"
        on: NightLight.active
        hasDetail: true
        onToggled: NightLight.toggle()
        onOpened: { ShellState.panel = ""; ShellState.openSettings("nightlight") }
      }
      QuickTile {
        icon: Caffeine.active ? "󰅶" : "󰛊"
        title: "Caffeine"
        subtitle: Caffeine.active ? "Screen stays awake" : "Off"
        on: Caffeine.active
        onToggled: Caffeine.toggle()
      }
      QuickTile {
        icon: Power.profile === PowerProfile.Performance ? "󰓅" : Power.profile === PowerProfile.PowerSaver ? "󰌪" : "󰾅"
        title: "Power mode"
        subtitle: cc.modeNames[Power.profile] || "—"
        on: Power.profile === PowerProfile.Performance
        hasDetail: true
        onToggled: cc.nextMode()
        onOpened: cc.detail = "power"
      }
      QuickTile {
        icon: "󰊴"
        title: "Performance"
        subtitle: Perf.manual ? "On: no blur, shadows or gaps" : Perf.forGame ? "On while the game is fullscreen" : "Off"
        on: Perf.active
        onToggled: Perf.toggle()
      }
      QuickTile {
        icon: Config.get("privacy.clipboard.enabled") === false ? "󰅌" : "󰅍"
        title: "Clipboard history"
        subtitle: Config.get("privacy.clipboard.enabled") === false ? "Paused" : "Remembering copies"
        on: Config.get("privacy.clipboard.enabled") !== false
        hasDetail: true
        onToggled: Settings.set("privacy.clipboard.enabled", Config.get("privacy.clipboard.enabled") === false)
        onOpened: { ShellState.panel = ""; ShellState.openSettings("privacy") }
      }
    }

    // Volume (and the output it plays on).
    Rectangle {
      Layout.fillWidth: true
      implicitHeight: sliders.implicitHeight + 20
      radius: Theme.radius + 4
      color: Theme.alpha(Theme.foreground, 0.065)

      ColumnLayout {
        id: sliders
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: 10
        anchors.rightMargin: 6
        spacing: 6

        RowLayout {
          Layout.fillWidth: true
          spacing: 8
          IconButton {
            icon: Audio.icon(Audio.volume, Audio.muted)
            iconColor: Audio.muted ? Theme.red : Theme.foreground
            implicitWidth: 32; implicitHeight: 32
            onClicked: Audio.toggleMute()
          }
          StyledSlider {
            Layout.fillWidth: true
            value: Audio.volume / Audio.maxVolume
            fill: Audio.muted ? Theme.muted : Audio.volume > 1.001 ? Theme.orange : Theme.accent
            onMoved: v => Audio.setVolume(v * Audio.maxVolume)
          }
          StyledText { Layout.preferredWidth: 38; horizontalAlignment: Text.AlignRight; text: Math.round(Audio.volume * 100) + "%"; font.pixelSize: Theme.fontSm; color: Theme.foregroundDim }
          IconButton { icon: "󰅂"; iconSize: Theme.fontMd; implicitWidth: 30; implicitHeight: 30; onClicked: cc.detail = "audio" }
        }
        StyledText {
          Layout.fillWidth: true
          Layout.leftMargin: 40
          text: "󰓃  " + Audio.nodeName(Audio.outputDevice)
          font.pixelSize: Theme.fontXs + 1
          color: Theme.foregroundDim
        }
        RowLayout {
          visible: Brightness.available
          Layout.fillWidth: true
          Layout.topMargin: 4
          spacing: 8
          Item { implicitWidth: 32; implicitHeight: 32; Glyph { anchors.centerIn: parent; text: "󰃠"; size: Theme.fontLg; color: Theme.yellow } }
          StyledSlider {
            id: bright
            Layout.fillWidth: true
            property real local: Brightness.level / 100
            value: local
            fill: Theme.yellow
            onMoved: v => local = v
            onReleased: Brightness.set(local * 100)
          }
          StyledText { Layout.preferredWidth: 38; horizontalAlignment: Text.AlignRight; text: Math.round(bright.local * 100) + "%"; font.pixelSize: Theme.fontSm; color: Theme.foregroundDim }
          Item { implicitWidth: 30 }
        }
      }
    }

    MediaCard {}

    // Notifications, one tap away.
    HoverButton {
      Layout.fillWidth: true
      implicitHeight: 44
      radius: Theme.radius + 4
      color: Theme.alpha(Theme.foreground, 0.065)
      onClicked: ShellState.togglePanel("notifications")
      RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 14
        anchors.rightMargin: 12
        spacing: 10
        Glyph { text: Notifs.count ? "󰂚" : "󰂜"; size: Theme.fontLg; color: Notifs.count ? Theme.yellow : Theme.foregroundDim }
        StyledText { Layout.fillWidth: true; text: Notifs.count ? Notifs.count + (Notifs.count === 1 ? " notification" : " notifications") : "No notifications"; font.pixelSize: Theme.fontSm + 1 }
        Glyph { text: "󰅂"; size: Theme.fontMd; color: Theme.foregroundDim }
      }
    }
  }

  // ---- detail -------------------------------------------------------------------
  ColumnLayout {
    id: detailCol
    width: parent.width
    spacing: Theme.pad
    opacity: cc.inDetail ? 1 : 0
    visible: opacity > 0
    transform: Translate { x: cc.inDetail ? 0 : 40; Behavior on x { NumberAnimation { duration: Theme.anim; easing.type: Theme.easing } } }
    Behavior on opacity { NumberAnimation { duration: Theme.anim } }

    HoverButton {
      implicitWidth: backRow.implicitWidth + 20
      implicitHeight: 30
      onClicked: cc.detail = ""
      RowLayout {
        id: backRow
        anchors.centerIn: parent
        spacing: 6
        Glyph { text: "󰅁"; size: Theme.fontMd; color: Theme.accent }
        StyledText { text: "Control center"; font.pixelSize: Theme.fontSm; color: Theme.accent }
      }
    }

    Loader {
      Layout.fillWidth: true
      active: cc.shownDetail !== "" && (cc.inDetail || detailCol.visible)
      sourceComponent: ({ audio: audioDetail, network: networkDetail, bluetooth: bluetoothDetail, power: powerDetail })[cc.shownDetail] || null
    }
  }

  Component { id: audioDetail; AudioPanel {} }
  Component { id: networkDetail; NetworkPanel {} }
  Component { id: bluetoothDetail; BluetoothPanel {} }
  Component { id: powerDetail; PowerPanel {} }
}
