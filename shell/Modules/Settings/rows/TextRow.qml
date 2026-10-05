import QtQuick
import QtQuick.Layouts
import qs.Components
import qs.Services

// Free text, saved on Enter or when the field loses focus.
SettingsRow {
  id: row
  property string value: { const v = Settings.get(key); return v === undefined || v === null ? "" : String(v) }
  property alias placeholder: field.placeholder
  property alias mono: field.mono
  property int fieldWidth: 240
  signal committed(string text)

  TextField {
    id: field
    Layout.preferredWidth: row.fieldWidth
    text: row.value
    onCommitted: t => {
      if (t === row.value) return
      if (row.key !== "") Settings.set(row.key, t)
      row.committed(t)
    }
  }
}
