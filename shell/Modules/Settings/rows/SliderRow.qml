import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Components
import qs.Services

// Numeric setting on a slider; range, step and unit come from the schema.
SettingsRow {
  id: row

  readonly property var spec: Settings.spec(key)
  property real from: spec.min !== undefined ? spec.min : 0
  property real to: spec.max !== undefined ? spec.max : 1
  property real step: spec.step !== undefined ? spec.step : (spec.type === "int" ? 1 : 0.01)
  property string unit: spec.unit || ""
  // Show 0..1 values as percentages.
  property bool percent: false
  property var format: null       // function(value) -> string
  property real value: { const v = Settings.get(key); return v === undefined || v === null ? from : Number(v) }
  property int sliderWidth: 200

  function snap(v) {
    const s = Math.round((v - from) / step) * step + from
    const clamped = Math.max(from, Math.min(to, s))
    return spec.type === "int" ? Math.round(clamped) : Number(clamped.toFixed(4))
  }

  function label(v) {
    if (format) return format(v)
    if (percent) return Math.round(v * 100) + "%"
    const digits = step >= 1 ? 0 : step >= 0.1 ? 1 : step >= 0.01 ? 2 : 3
    return Number(v).toFixed(digits) + (unit && unit !== "×" ? " " + unit : unit)
  }

  StyledSlider {
    Layout.preferredWidth: row.sliderWidth
    value: (row.value - row.from) / (row.to - row.from)
    onMoved: t => {
      const v = row.snap(row.from + t * (row.to - row.from))
      if (v !== row.value) Settings.set(row.key, v)
    }
  }

  Text {
    textFormat: Text.PlainText
    Layout.preferredWidth: 58
    horizontalAlignment: Text.AlignRight
    text: row.label(row.value)
    color: Theme.foregroundDim
    font.family: Theme.fontFamilyUi
    font.pixelSize: Theme.fontSm + 1
    font.features: { "tnum": 1 }
  }
}
