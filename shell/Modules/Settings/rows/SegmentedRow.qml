import QtQuick
import qs.Components
import qs.Services

// A few mutually exclusive choices side by side. options: [{ value, label, icon? }]
SettingsRow {
  id: row
  property var options: []
  property var value: Settings.get(key)
  signal chosen(var value)

  Segmented {
    options: row.options
    value: row.value
    onActivated: v => {
      if (row.key !== "") Settings.set(row.key, v)
      row.chosen(v)
    }
  }
}
