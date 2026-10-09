import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.Notifications
import qs.Commons
import qs.Components
import qs.Services

// One notification: icon/image, app, summary, body, actions. Used by popups and the center.
Rectangle {
  id: root

  required property Notification notification
  property bool popup: false
  readonly property bool critical: notification && notification.urgency === NotificationUrgency.Critical
  readonly property string iconSource: notification ? Notifs.icon(notification) : ""

  implicitWidth: 380
  implicitHeight: content.implicitHeight + 2 * Theme.pad
  radius: Theme.radiusLg
  color: popup ? Theme.surfaceStrong : Theme.surfaceRaised
  border.width: 1
  border.color: critical ? Theme.red : hover.containsMouse ? Theme.borderStrong : Theme.border
  Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

  MouseArea {
    id: hover
    anchors.fill: parent
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
    cursorShape: Qt.PointingHandCursor
    onClicked: m => m.button === Qt.MiddleButton ? Notifs.dismiss(root.notification) : Notifs.activate(root.notification)
  }

  RowLayout {
    id: content
    anchors.fill: parent
    anchors.margins: Theme.pad
    spacing: Theme.pad

    // App icon or image.
    ClippingRectangle {
      Layout.alignment: Qt.AlignTop
      Layout.preferredWidth: 40
      Layout.preferredHeight: 40
      radius: Theme.radius
      color: Theme.alpha(Theme.accent, 0.15)

      IconImage {
        anchors.fill: parent
        anchors.margins: root.notification && root.notification.image ? 0 : 6
        source: root.iconSource
        visible: root.iconSource !== ""
      }
      Glyph {
        anchors.centerIn: parent
        visible: root.iconSource === ""
        text: "󰂚"
        color: Theme.accent
      }
    }

    ColumnLayout {
      Layout.fillWidth: true
      spacing: 3

      RowLayout {
        Layout.fillWidth: true
        spacing: 6
        StyledText {
          Layout.fillWidth: true
          text: root.notification ? (root.notification.appName || "Notification") : ""
          font.pixelSize: Theme.fontXs
          color: Theme.foregroundDim
        }
        StyledText {
          text: Notifs.ago(root.notification)
          visible: text !== ""
          font.pixelSize: Theme.fontXs
          color: Theme.textMuted
        }
        Glyph {
          text: "󰅖"
          size: Theme.fontMd
          color: closeArea.containsMouse ? Theme.red : Theme.foregroundDim
          MouseArea {
            id: closeArea
            anchors.fill: parent
            anchors.margins: -4
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: Notifs.dismiss(root.notification)
          }
        }
      }

      StyledText {
        Layout.fillWidth: true
        text: root.notification ? root.notification.summary : ""
        font.weight: Font.DemiBold
        wrapMode: Text.WordWrap
        maximumLineCount: 2
        color: root.critical ? Theme.red : Theme.foreground
      }

      StyledText {
        Layout.fillWidth: true
        visible: text !== ""
        // <img> in the text would load from the web (and tell the sender you looked): only
        // when Privacy & Security allows it.
        text: !root.notification ? "" : Config.get("privacy.notifications.images") === true
          ? root.notification.body : root.notification.body.replace(/<img\b[^>]*>/gi, "")
        textFormat: Text.StyledText
        wrapMode: Text.WordWrap
        maximumLineCount: root.popup ? 4 : 8
        font.pixelSize: Theme.fontSm
        color: Theme.foregroundDim
        // Web and mail links only: a notification must not open files or custom URL schemes.
        onLinkActivated: link => { if (/^(https?|mailto):/i.test(link)) Qt.openUrlExternally(link) }
      }

      // Action buttons (excluding the implicit "default" click action).
      RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: 4
        spacing: 6
        visible: actions.count > 0

        Repeater {
          id: actions
          model: Notifs.actionsOf(root.notification).filter(a => a.identifier !== "default")

          HoverButton {
            required property NotificationAction modelData
            Layout.fillWidth: true
            implicitHeight: 28
            color: hovered ? Theme.alpha(Theme.accent, 0.18) : Theme.alpha(Theme.foreground, 0.07)
            onClicked: Notifs.invoke(root.notification, modelData)
            StyledText {
              anchors.centerIn: parent
              width: Math.min(implicitWidth, parent.width - 12)
              text: parent.modelData.text
              font.pixelSize: Theme.fontSm
            }
          }
        }
      }
    }
  }
}
