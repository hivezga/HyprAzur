import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.Commons
import qs.Components
import qs.Services

// Dropdown panels next to the bar (one at a time, on the focused monitor):
// under a top bar, above a bottom one, beside a side bar.
Scope {
  id: root

  readonly property string name: ShellState.panel
  // Sound, network, Bluetooth and power live in the control center as detail views.
  readonly property var ccDetails: ({ control: "", audio: "audio", network: "network", bluetooth: "bluetooth", power: "power" })
  readonly property bool isControl: name in ccDetails
  readonly property bool centered: name === "calendar" || name === "weather"
  readonly property string side: Config.bar.position || "top"
  readonly property bool sideBar: side === "left" || side === "right"
  // Gap to the screen edges that aren't the bar's: line up with a floating bar.
  readonly property int inset: Config.bar.floating ? Config.bar.margin : Theme.gap

  LazyLoader {
    active: root.name !== ""

    PanelWindow {
      id: window
      screen: Quickshell.screens.find(s => s.name === ShellState.focusedMonitor) || Quickshell.screens[0]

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
        active: true
        windows: [window]
        onCleared: ShellState.panelDismissed()
      }

      Card {
        id: card
        width: root.name === "calendar" ? 340 : root.name === "weather" || root.isControl ? 420 : 400
        height: Math.min(content.implicitHeight + 2 * Theme.padLg, (window.screen ? window.screen.height : 1080) - 120)
        color: Theme.surfaceStrong
        focus: true
        Keys.onEscapePressed: ShellState.panel = ""

        opacity: 0
        // Slide in from the bar's side.
        transform: Translate {
          id: slide
          x: root.side === "left" ? -12 : root.side === "right" ? 12 : 0
          y: root.side === "top" ? -12 : root.side === "bottom" ? 12 : 0
          Behavior on x { NumberAnimation { duration: Theme.anim; easing.type: Theme.easing } }
          Behavior on y { NumberAnimation { duration: Theme.anim; easing.type: Theme.easing } }
        }
        Component.onCompleted: { opacity = 1; slide.x = 0; slide.y = 0 }
        Behavior on opacity { NumberAnimation { duration: Theme.anim } }
        Behavior on height { NumberAnimation { duration: Theme.anim; easing.type: Theme.easing } }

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
            })[root.name] || null
          }
        }
      }

      Component {
        id: controlCenter
        ControlCenter {
          id: ccItem
          detail: root.ccDetails[root.name] || ""
          // Opening another of its views while it's open switches the view.
          Connections {
            target: root
            function onNameChanged() { if (root.isControl) ccItem.detail = root.ccDetails[root.name] || "" }
          }
        }
      }
      Component { id: calendarPanel; CalendarPanel {} }
      Component { id: weatherPanel; WeatherPanel {} }
      Component { id: notificationCenter; NotificationCenter {} }
    }
  }
}
