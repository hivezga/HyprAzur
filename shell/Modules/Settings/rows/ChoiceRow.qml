import QtQuick
import qs.Components
import qs.Services

// Pick one value from a pop-up list. options: [{ value, label, sublabel?, font? }]
SettingsRow {
  id: row
  property var options: []
  property var value: Settings.get(key)
  property alias searchable: dropdown.searchable
  property alias popupWidth: dropdown.popupWidth
  signal chosen(var value)

  Dropdown {
    id: dropdown
    options: row.options
    value: row.value
    onActivated: v => {
      if (row.key !== "") Settings.set(row.key, v)
      row.chosen(v)
    }
  }
}
