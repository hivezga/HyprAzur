import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.Commons
import qs.Services

// Notification popups on the focused monitor, in the corner picked in
// System Settings > Notifications. The compositor already keeps layer surfaces
// with exclusiveZone 0 clear of the bar's reserved space, so the margins only
// add the gap between the bar and the popups (adding the bar's height again
// left a big empty band).
PanelWindow {
  id: root

  // A chosen screen (System Settings > Notifications), else the one you were using when
  // the first popup arrived: they stay put while any are showing, not chase the pointer.
  property string shownOn: ""
  readonly property bool active: Notifs.popups.length > 0
  // (A chosen screen that isn't connected counts as none.)
  onActiveChanged: shownOn = active ? (ShellState.screenNamed(Config.get("notifications.monitor") || "")?.name ?? "") : ""
  screen: ShellState.screenNamed(shownOn || Config.get("notifications.monitor") || "")
  visible: active

  readonly property string position: Config.notifications.position || "top-right"
  readonly property bool atTop: position.startsWith("top")
  readonly property bool atLeft: position.endsWith("left")

  anchors { top: atTop; bottom: !atTop; left: atLeft; right: !atLeft }
  margins {
    top: Theme.gap
    bottom: Theme.gap
    left: Config.bar.floating ? Config.bar.margin : Theme.windowGap
    right: Config.bar.floating ? Config.bar.margin : Theme.windowGap
  }
  implicitWidth: 380
  implicitHeight: Math.max(1, column.implicitHeight)
  exclusiveZone: 0
  color: "transparent"

  WlrLayershell.namespace: "hyprazur-notifications"
  WlrLayershell.layer: WlrLayer.Overlay

  HoverHandler {
    onHoveredChanged: Notifs.hoverHold = hovered
  }

  Column {
    id: column
    width: parent.width
    spacing: Theme.gap
    // The others glide into place when one leaves.
    move: Transition { NumberAnimation { properties: "y"; duration: Theme.anim; easing.type: Theme.easing } }

    Repeater {
      // A ScriptModel keeps existing cards (a plain array rebuilt them all, replaying
      // every slide-in) and lets the Column's move transition run.
      model: ScriptModel { values: Notifs.popups }

      NotificationCard {
        id: card
        required property var modelData
        notification: modelData
        popup: true
        width: column.width

        // Out toward the screen edge (timed out), or the way it was swiped.
        readonly property bool leaving: Notifs.leaving.indexOf(modelData) >= 0
        readonly property int outward: root.atLeft ? -1 : 1
        onLeavingChanged: if (leaving) { slideOut.to = outward * 60; out.start() }

        // Slide in from the screen edge.
        Component.onCompleted: { x = outward * 48; opacity = 0; arrive.start() }
        ParallelAnimation {
          id: arrive
          NumberAnimation { target: card; property: "x"; to: 0; duration: Theme.animSlow; easing.type: Theme.easingEmphasized; easing.overshoot: Theme.overshoot * 0.7 }
          NumberAnimation { target: card; property: "opacity"; to: 1; duration: Theme.anim; easing.type: Theme.easing }
        }
        ParallelAnimation {
          id: out
          NumberAnimation { id: slideOut; target: card; property: "x"; duration: Theme.animExit; easing.type: Theme.easingExit }
          NumberAnimation { target: card; property: "opacity"; to: 0; duration: Theme.animExit; easing.type: Theme.easingExit }
        }

        // Swipe sideways to dismiss; let go early and it settles back.
        DragHandler {
          id: swipe
          xAxis.enabled: true
          yAxis.enabled: false
          onActiveChanged: {
            if (active) { arrive.stop(); return }
            if (Math.abs(card.x) > 110) {
              slideOut.to = (card.x > 0 ? 1 : -1) * (card.width + 40)
              out.start()
              dismissLater.start()
            } else settle.start()
          }
        }
        NumberAnimation { id: settle; target: card; property: "x"; to: 0; duration: Theme.anim; easing.type: Theme.easingEmphasized; easing.overshoot: Theme.overshoot }
        Timer { id: dismissLater; interval: Theme.animExit; onTriggered: Notifs.dismiss(card.notification) }
      }
    }
  }
}
