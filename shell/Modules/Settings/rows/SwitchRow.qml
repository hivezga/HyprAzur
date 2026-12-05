import QtQuick
import qs.Components
import qs.Services

// On/off setting. Without a key, bind `checked` and handle toggled() yourself.
SettingsRow {
  id: row
  property bool checked: !!Settings.get(key)
  signal toggled(bool checked)

  clickable: true
  onClicked: sw.toggled(!sw.checked)

  StyledSwitch {
    id: sw
    checked: row.checked
    accessibleName: row.title
    onToggled: c => {
      if (row.key !== "") Settings.set(row.key, c)
      row.toggled(c)
    }
  }
}
