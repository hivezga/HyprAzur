import QtQuick
import QtQuick.Layouts
import Quickshell.Bluetooth
import qs.Commons
import qs.Components
import qs.Services

// Bluetooth power, paired/nearby devices; click connects or pairs.
ColumnLayout {
  // True inside System Settings (hides the "Settings…" link).
  property bool embedded: false
  spacing: Theme.pad

  // Asked again until it searches: an adapter that was just turned on isn't ready for a moment.
  Timer {
    interval: 1500
    repeat: true
    running: Bt.enabled && !Bt.adapter.discovering
    onTriggered: Bt.scan(true)
  }
  Component.onCompleted: Bt.scan(true)
  Component.onDestruction: Bt.scan(false)

  PanelHeader {
    icon: Bt.icon
    title: "Bluetooth"
    showSwitch: Bt.available
    checked: Bt.enabled
    onToggled: c => Bt.setEnabled(c)
  }

  StyledText {
    visible: !Bt.available
    text: "No Bluetooth adapter found"
    color: Theme.foregroundDim
  }

  SectionLabel { text: Bt.adapter && Bt.adapter.discovering ? "Devices · scanning…" : "Devices"; visible: Bt.enabled }

  Repeater {
    model: Bt.enabled ? Bt.devices.filter(d => d.paired || d.name).slice(0, 14) : []

    DeviceRow {
      required property BluetoothDevice modelData
      icon: Bt.deviceIcon(modelData)
      label: modelData.name || modelData.address
      sublabel: modelData.pairing ? "Pairing…" : modelData.connected ? "Connected" : modelData.paired ? "Paired" : "Available"
      trailing: modelData.batteryAvailable ? Math.round(modelData.battery * 100) + "%" : ""
      current: modelData.connected
      onClicked: {
        if (modelData.connected) modelData.disconnect()
        else if (modelData.paired) modelData.connect()
        else modelData.pair()
      }
      onRightClicked: if (modelData.paired) modelData.forget()
    }
  }

  StyledText {
    visible: Bt.enabled
    Layout.fillWidth: true
    text: Bt.devices.length ? "Click to connect or pair · right click to forget"
                            : "No devices yet — put your headphones, controller or mouse in pairing mode and it shows up here."
    wrapMode: Text.Wrap
    font.pixelSize: Theme.fontXs
    color: Theme.foregroundDim
    horizontalAlignment: Text.AlignHCenter
  }

  SettingsLink { visible: !parent.embedded; page: "bluetooth"; label: "Bluetooth Settings…" }
}
