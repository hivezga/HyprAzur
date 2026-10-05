import QtQuick
import qs.Components
import qs.Services

// Small numeric range with − / + buttons.
SettingsRow {
  id: row
  readonly property var spec: Settings.spec(key)
  property real value: Number(Settings.get(key))
  property string suffix: spec.unit ? " " + spec.unit : ""

  Stepper {
    value: row.value
    from: row.spec.min !== undefined ? row.spec.min : 0
    to: row.spec.max !== undefined ? row.spec.max : 100
    step: row.spec.step || 1
    decimals: row.spec.type === "float" ? 1 : 0
    suffix: row.suffix
    onChanged: v => Settings.set(row.key, v)
  }
}
