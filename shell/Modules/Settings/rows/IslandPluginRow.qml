import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Components
import qs.Services

// One setting of an island plugin, which names them itself (island/docs/plugins.md).
// spec: { id, label, note, hint, kind, value, options?, from?, to?, unit?, kept? }
SettingsRow {
  id: row
  property string plugin: ""
  property var spec: ({})
  readonly property string kind: spec.kind || ""

  title: spec.label || ""
  subtitle: spec.note || ""
  resettable: false
  clickable: kind === "switch"
  onClicked: row.change(!spec.value)

  function change(value) { Island.ask({ do: "set", id: row.plugin, field: row.spec.id, value: value }) }

  StyledSwitch {
    visible: row.kind === "switch"
    checked: row.spec.value === true
    accessibleName: row.title
    onToggled: c => row.change(c)
  }
  Dropdown {
    visible: row.kind === "choice"
    options: row.spec.options || []
    value: row.spec.value
    onActivated: v => row.change(v)
  }
  Stepper {
    visible: row.kind === "number"
    value: Number(row.spec.value) || 0
    from: row.spec.from || 0
    to: row.spec.to || 100
    suffix: row.spec.unit || ""
    onChanged: v => row.change(v)
  }
  TextField {
    id: field
    readonly property bool secret: row.kind === "secret"
    visible: secret || row.kind === "text"
    Layout.preferredWidth: 240
    placeholder: secret && row.spec.kept ? "Saved. Type to replace it" : row.spec.hint || ""
    text: secret ? "" : String(row.spec.value || "")
    input.echoMode: secret ? TextInput.Password : TextInput.Normal
    onCommitted: t => {
      if (secret ? t === "" : t === String(row.spec.value || "")) return
      row.change(t)
      if (secret) input.clear()
    }
  }
  PushButton {
    visible: field.secret && row.spec.kept === true
    text: "Forget"
    onClicked: row.change("")
  }
  PushButton {
    visible: row.kind === "button"
    text: row.title
    onClicked: Island.ask({ do: "press", id: row.plugin, field: row.spec.id })
  }
}
