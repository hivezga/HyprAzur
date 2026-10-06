import QtQuick
import QtQuick.Layouts

// One zone of the bar: its modules in a row (horizontal bar) or a column (vertical bar).
GridLayout {
  id: section

  required property var bar
  required property var modules

  flow: bar.vertical ? GridLayout.LeftToRight : GridLayout.TopToBottom
  columns: bar.vertical ? 1 : -1
  rows: bar.vertical ? -1 : 1
  rowSpacing: 4
  columnSpacing: 4

  Repeater {
    model: section.modules
    BarModule {
      required property string modelData
      moduleId: modelData
      bar: section.bar
      Layout.alignment: Qt.AlignCenter
    }
  }
}
