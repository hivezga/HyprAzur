import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Components

// A selectable row: icon, label, sublabel, trailing state.
HoverButton {
  id: row
  property string icon: ""
  property string label: ""
  property string sublabel: ""
  property string trailing: ""
  property bool current: false

  Layout.fillWidth: true
  implicitHeight: sublabel ? 46 : 38
  active: current

  RowLayout {
    anchors.fill: parent
    anchors.leftMargin: 10
    anchors.rightMargin: 10
    spacing: 10

    Glyph { text: row.icon; size: Theme.fontLg; color: row.current ? Theme.accent : Theme.foregroundDim }
    ColumnLayout {
      Layout.fillWidth: true
      spacing: 0
      StyledText { Layout.fillWidth: true; text: row.label; font.weight: row.current ? Font.DemiBold : Font.Normal; color: row.current ? Theme.accent : Theme.foreground }
      StyledText { Layout.fillWidth: true; visible: row.sublabel !== ""; text: row.sublabel; font.pixelSize: Theme.fontXs; color: Theme.foregroundDim }
    }
    StyledText { text: row.trailing; font.pixelSize: Theme.fontSm; color: Theme.foregroundDim; visible: text !== "" }
  }
}
