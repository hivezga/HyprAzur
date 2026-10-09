import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// Notification popups, do not disturb, and the on-screen volume/brightness indicator.
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  SettingsGroup {
    SwitchRow {
      anchor: "notif.dnd"
      icon: "󰂛"
      iconTint: Theme.magenta
      title: "Do not disturb"
      subtitle: "Notifications go straight to the notification center, without popups"
      checked: Notifs.dnd
      onToggled: c => { if (Notifs.dnd !== c) Notifs.toggleDnd() }
    }
  }

  SettingsGroup {
    title: "Popups"

    SegmentedRow {
      key: "notifications.position"
      title: "Position"
      options: [
        { value: "top-left", label: "Top left" }, { value: "top-right", label: "Top right" },
        { value: "bottom-left", label: "Bottom left" }, { value: "bottom-right", label: "Bottom right" }
      ]
    }
    SliderRow {
      key: "notifications.timeout"
      title: "Show popups for"
      format: v => (v / 1000).toFixed(v % 1000 ? 1 : 0) + " s"
    }
    StepperRow { key: "notifications.maxPopups"; title: "Popups on screen at once"; suffix: "" }
    ChoiceRow {
      key: "notifications.monitor"
      title: "Show popups on"
      options: [{ value: "", label: "Where you're working" }].concat(Quickshell.screens.map(s => ({ value: s.name, label: s.name + (s.model ? " · " + s.model : "") })))
    }
    ButtonRow {
      title: "Try it"
      buttonText: "Send a test notification"
      onPressed: Quickshell.execDetached(["notify-send", "-a", "System Settings", "Hello from HyprAzur", "This is how notifications look."])
    }
  }

  SettingsGroup {
    title: "History"
    NavRow {
      title: "Notification center"
      subtitle: Notifs.count === 1 ? "1 notification" : Notifs.count + " notifications"
      onClicked: ShellState.togglePanel("notifications")
    }
    ButtonRow {
      title: "Clear all notifications"
      buttonText: "Clear"
      destructive: true
      enabled: Notifs.count > 0
      onPressed: Notifs.dismissAll()
    }
  }

  SettingsGroup {
    title: "Volume & brightness indicator"
    SliderRow {
      key: "osd.timeout"
      title: "Show for"
      format: v => (v / 1000).toFixed(1) + " s"
    }
  }
}
