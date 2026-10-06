import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.Commons
import qs.Components
import qs.Services

// Dropdown panels under the bar (one at a time, on the focused monitor).
Scope {
  id: root

  readonly property string name: ShellState.panel
  readonly property bool centered: name === "calendar"

  LazyLoader {
    active: root.name !== ""

    PanelWindow {
      id: window
      screen: Quickshell.screens.find(s => s.name === ShellState.focusedMonitor) || Quickshell.screens[0]

      anchors { top: true; right: !root.centered }
      // The bar's reserved space already pushes this surface below it (exclusiveZone 0).
      margins {
        top: Theme.gap
        right: root.centered ? 0 : (Config.bar.floating ? Config.bar.margin : Theme.gap)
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
        width: root.name === "calendar" ? 340 : 400
        height: Math.min(content.implicitHeight + 2 * Theme.padLg, (window.screen ? window.screen.height : 1080) - 120)
        color: Theme.surfaceStrong
        focus: true
        Keys.onEscapePressed: ShellState.panel = ""

        opacity: 0
        transform: Translate { id: slide; y: -12 }
        Component.onCompleted: { opacity = 1; slide.y = 0 }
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
            sourceComponent: ({
              audio: audioPanel,
              network: networkPanel,
              bluetooth: bluetoothPanel,
              power: powerPanel,
              calendar: calendarPanel,
              notifications: notificationCenter
            })[root.name] || null
          }
        }
      }

      Component { id: audioPanel; AudioPanel {} }
      Component { id: networkPanel; NetworkPanel {} }
      Component { id: bluetoothPanel; BluetoothPanel {} }
      Component { id: powerPanel; PowerPanel {} }
      Component { id: calendarPanel; CalendarPanel {} }
      Component { id: notificationCenter; NotificationCenter {} }
    }
  }
}
