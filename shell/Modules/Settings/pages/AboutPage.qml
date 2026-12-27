import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// Versions, hardware, and a "copy system info" button for bug reports.
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  readonly property var info: aboutCli.data || ({})

  CliJson { id: aboutCli; command: [Paths.cli, "settings", "about"]; Component.onCompleted: run() }
  CliErrorBanner { sources: [aboutCli] }

  function report() {
    const i = info
    return [
      `HyprAzur ${i.version}${i.build ? ", build " + i.build : ""} (${i.mode})`, `OS: ${i.os}, kernel ${i.kernel}`,
      `Hyprland ${i.hyprland}, Quickshell ${i.quickshell}`, `CPU: ${i.cpu}`, `GPU: ${i.gpu}`,
      `Memory: ${i.memory}`, `Displays: ${i.displays}`, `Theme: ${i.theme}`
    ].join("\n")
  }

  // Header: logo (with the wordmark) and version.
  Item {
    Layout.fillWidth: true
    implicitHeight: header.implicitHeight + 8
    Column {
      id: header
      anchors.horizontalCenter: parent.horizontalCenter
      y: 8
      spacing: 8
      Image {
        anchors.horizontalCenter: parent.horizontalCenter
        width: 120
        height: 120
        source: "file://" + Paths.root + "/system/assets/logo.png"
        fillMode: Image.PreserveAspectFit
        sourceSize: Qt.size(240, 240)
        smooth: true
      }
      Text {
        textFormat: Text.PlainText
        anchors.horizontalCenter: parent.horizontalCenter
        text: page.info.version ? "Version " + page.info.version + (page.info.updated ? "  ·  " + page.info.updated : "") : ""
        color: Theme.foregroundDim
        font.family: Theme.fontFamilyUi
        font.pixelSize: Theme.fontSm + 1
      }
    }
  }

  SettingsGroup {
    title: "This computer"
    InfoRow { title: "Name"; value: page.info.host || "" }
    InfoRow { title: "Processor"; value: page.info.cpu || "" }
    InfoRow { title: "Graphics"; value: page.info.gpu || "" }
    InfoRow { title: "Memory"; value: page.info.memory || "" }
    InfoRow { title: "Displays"; value: page.info.displays || "" }
    InfoRow { title: "Up for"; value: page.info.uptime || "" }
  }

  SettingsGroup {
    title: "Software"
    InfoRow { anchor: "about.version"; title: "HyprAzur"; value: (page.info.version || "") + (page.info.mode ? "  ·  " + page.info.mode : "") }
    InfoRow { title: "Build"; value: page.info.build || ""; visible: !!page.info.build }
    InfoRow { title: "Operating system"; value: page.info.os || "" }
    InfoRow { title: "Kernel"; value: page.info.kernel || "" }
    InfoRow { title: "Hyprland"; value: page.info.hyprland || "" }
    InfoRow { title: "Quickshell"; value: page.info.quickshell || "" }
  }

  SettingsGroup {
    ButtonRow {
      anchor: "about.copy"
      title: "System information"
      subtitle: "Paste it into a bug report or a help request"
      buttonText: "Copy"
      buttonIcon: "󰆏"
      onPressed: {
        Quickshell.execDetached(["wl-copy", page.report()])
        buttonText = "Copied"
      }
    }
    ButtonRow {
      title: "Keyboard shortcuts"
      subtitle: "SUPER + K"
      buttonText: "Show"
      onPressed: ShellState.toggleCheatsheet()
    }
  }
}
