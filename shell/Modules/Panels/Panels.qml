import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.Commons
import qs.Components
import qs.Services

// Dropdown panels next to the bar (one at a time, on the focused monitor):
// under a top bar, above a bottom one, beside a side bar. A panel grows out of
// the button that opened it and fades back into it when it closes.
Scope {
  id: root

  readonly property string name: ShellState.panel
  // What's on screen: the open panel, or the one fading out after closing.
  property string view: ""
  property string onScreen: ""
  onNameChanged: {
    if (name !== "") { if (view === "") onScreen = ShellState.targetScreenName(); view = name; closing.stop() }
    else if (view !== "") closing.restart()
  }
  Timer { id: closing; interval: Theme.animExit + 20; onTriggered: root.view = "" }

  // Sound, network, Bluetooth and power live in the control center as detail views.
  readonly property var ccDetails: ({ control: "", audio: "audio", network: "network", bluetooth: "bluetooth", power: "power" })
  readonly property bool isControl: view in ccDetails
  readonly property bool centered: view === "calendar" || view === "weather"
  readonly property string side: Config.bar.position || "top"
  readonly property bool sideBar: side === "left" || side === "right"
  // Gap to the screen edges that aren't the bar's: line up with a floating bar.
  readonly property int inset: Config.bar.floating ? Config.bar.margin : Theme.windowGap
  readonly property int barEdge: Config.bar.floating ? Config.bar.margin : 0

  LazyLoader {
    active: root.view !== ""

    PanelWindow {
      id: window
      screen: ShellState.screenNamed(root.onScreen)

      // The bar's reserved space already pushes this surface clear of it (exclusiveZone 0),
      // so the margin on the bar's side is just the gap.
      anchors {
        top: root.side !== "bottom"
        bottom: root.side === "bottom"
        left: root.side === "left"
        right: root.side === "right" || (!root.sideBar && !root.centered)
      }
      margins {
        top: root.side === "top" ? Theme.gap : root.inset
        bottom: root.side === "bottom" ? Theme.gap : root.inset
        left: root.side === "left" ? Theme.gap : root.inset
        right: root.side === "right" ? Theme.gap : root.inset
      }
      implicitWidth: card.width
      implicitHeight: card.height
      exclusiveZone: 0
      color: "transparent"

      WlrLayershell.namespace: "hyprazur-panel"
      WlrLayershell.layer: WlrLayer.Overlay
      // OnDemand: typing works (Wi-Fi password) without stealing focus from apps.
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

      // Clicking anywhere else closes the panel.
      HyprlandFocusGrab {
        active: root.name !== ""
        windows: [window]
        onCleared: ShellState.panelDismissed()
      }

      // Where the panel grows from: the clicked bar button, in the card's coordinates
      // (the card's own corner nearest the bar when it was opened from the keyboard).
      readonly property real screenW: screen ? screen.width : 1920
      readonly property real screenH: screen ? screen.height : 1080
      property point origin: Qt.point(card.width - 24, 0)
      function placeOrigin() {
        const btn = Date.now() - ShellState.clickOriginAt < 600 ? ShellState.clickOrigin : null
        const near = root.side === "bottom" ? card.height : 0
        // Those in the middle come from above it, where the island is.
        if (!btn || !btn.visible) { origin = Qt.point(root.side === "left" ? 0 : root.centered && !root.sideBar ? card.width / 2 : card.width - 24, near); return }
        let p
        try { p = btn.mapToItem(null, btn.width / 2, btn.height / 2) } catch (e) { return }
        // Card's top-left on screen (the bar window starts at the bar's margin).
        const cardX = root.side === "left" ? root.barEdge + Config.bar.height + Theme.gap
                    : root.centered && !root.sideBar ? (screenW - card.width) / 2
                    : screenW - root.inset - card.width
        const cardY = root.sideBar ? root.inset : 0
        origin = root.sideBar ? Qt.point(root.side === "left" ? 0 : card.width, Math.max(0, Math.min(card.height, root.barEdge + p.y - cardY)))
                              : Qt.point(Math.max(0, Math.min(card.width, root.barEdge + p.x - cardX)), near)
      }

      Card {
        id: card
        width: root.view === "calendar" ? 340 : root.view === "weather" || root.isControl ? 420 : 400
        height: Math.min(content.implicitHeight + 2 * Theme.padLg, window.screenH - 120)
        color: Theme.surfaceStrong
        focus: true
        Keys.onEscapePressed: ShellState.panel = ""

        readonly property bool showing: root.name !== ""
        opacity: 0
        transform: Scale {
          id: grow
          origin.x: window.origin.x
          origin.y: window.origin.y
          xScale: 0.9
          yScale: 0.86
        }
        Component.onCompleted: { window.placeOrigin(); appear.start() }
        ParallelAnimation {
          id: appear
          NumberAnimation { target: card; property: "opacity"; to: 1; duration: Theme.anim; easing.type: Theme.easing }
          NumberAnimation { target: grow; property: "xScale"; to: 1; duration: Theme.animSlow; easing.type: Theme.easingEmphasized; easing.overshoot: Theme.overshoot * 0.6 }
          NumberAnimation { target: grow; property: "yScale"; to: 1; duration: Theme.animSlow; easing.type: Theme.easingEmphasized; easing.overshoot: Theme.overshoot * 0.6 }
        }
        onShowingChanged: if (!showing) { appear.stop(); disappear.start() } else if (opacity < 1) { disappear.stop(); appear.start() }
        ParallelAnimation {
          id: disappear
          NumberAnimation { target: card; property: "opacity"; to: 0; duration: Theme.animExit; easing.type: Theme.easingExit }
          NumberAnimation { target: grow; property: "xScale"; to: 0.94; duration: Theme.animExit; easing.type: Theme.easingExit }
          NumberAnimation { target: grow; property: "yScale"; to: 0.9; duration: Theme.animExit; easing.type: Theme.easingExit }
        }
        // Not while it's being created: the window follows this height, and growing from
        // nothing would resize the surface on every frame.
        property bool settled: false
        Timer { interval: 200; running: true; onTriggered: card.settled = true }
        Behavior on height { enabled: card.settled; NumberAnimation { duration: Theme.anim; easing.type: Theme.easing } }

        Flickable {
          anchors.fill: parent
          anchors.margins: Theme.padLg
          contentHeight: content.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds

          Loader {
            id: content
            width: parent.width
            sourceComponent: root.isControl ? controlCenter : ({
              calendar: calendarPanel,
              weather: weatherPanel,
              notifications: notificationCenter
            })[root.view] || null
          }
        }
      }

      Component {
        id: controlCenter
        ControlCenter {
          id: ccItem
          detail: root.ccDetails[root.view] || ""
          // Opening another of its views while it's open switches the view.
          Connections {
            target: root
            function onNameChanged() { if (root.name !== "" && root.name in root.ccDetails) ccItem.detail = root.ccDetails[root.name] || "" }
          }
        }
      }
      Component { id: calendarPanel; CalendarPanel {} }
      Component { id: weatherPanel; WeatherPanel {} }
      Component { id: notificationCenter; NotificationCenter {} }
    }
  }
}
