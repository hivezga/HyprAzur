import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Components
import qs.Services

// Weather: now, the next hours, and the week (Open-Meteo).
ColumnLayout {
  id: root
  spacing: Theme.pad

  Component.onCompleted: { Weather.users++; if (!Weather.ready) Weather.refresh() }
  Component.onDestruction: Weather.users--

  readonly property var d: Weather.data
  function hour(iso) { return Qt.formatDateTime(new Date(iso), "HH") }
  function day(iso, i) { return i === 0 ? "Today" : Qt.formatDate(new Date(iso + "T12:00"), "ddd") }
  function time(iso) { return Qt.formatDateTime(new Date(iso), "HH:mm") }

  PanelHeader { icon: "󰖐"; title: Weather.place.name || "Weather" }

  StyledText {
    visible: !Weather.ready
    Layout.fillWidth: true
    text: Weather.loading ? "Loading the forecast…" : Weather.error || "No forecast yet."
    color: Theme.foregroundDim
    wrapMode: Text.Wrap
  }

  // Now.
  RowLayout {
    visible: Weather.ready
    Layout.fillWidth: true
    spacing: 14
    Glyph { text: Weather.icon; size: 48; color: Theme.yellow }
    ColumnLayout {
      spacing: 0
      StyledText { text: Weather.ready ? Math.round(Weather.now.temperature_2m) + Weather.unit : ""; font.pixelSize: Theme.fontXl + 6; font.weight: Font.Bold }
      StyledText { text: Weather.summary; color: Theme.foregroundDim; font.pixelSize: Theme.fontSm + 1 }
    }
    Item { Layout.fillWidth: true }
    ColumnLayout {
      spacing: 2
      StyledText { Layout.alignment: Qt.AlignRight; text: Weather.ready ? "Feels like " + Math.round(Weather.now.apparent_temperature) + "°" : ""; font.pixelSize: Theme.fontSm; color: Theme.foregroundDim }
      StyledText { Layout.alignment: Qt.AlignRight; text: Weather.ready ? "󰖎 " + Weather.now.relative_humidity_2m + "%   󰖝 " + Math.round(Weather.now.wind_speed_10m) + (Weather.fahrenheit ? " mph" : " km/h") : ""; font.pixelSize: Theme.fontSm; color: Theme.foregroundDim }
      StyledText {
        Layout.alignment: Qt.AlignRight
        visible: !!(root.d && root.d.daily)
        text: root.d && root.d.daily ? "󰖜 " + root.time(root.d.daily.sunrise[0]) + "   󰖛 " + root.time(root.d.daily.sunset[0]) : ""
        font.pixelSize: Theme.fontSm
        color: Theme.foregroundDim
      }
    }
  }

  // Next hours.
  SectionLabel { visible: !!(root.d && root.d.hourly); text: "Next hours"; Layout.topMargin: 4 }
  RowLayout {
    visible: !!(root.d && root.d.hourly)
    Layout.fillWidth: true
    spacing: 0
    Repeater {
      model: root.d && root.d.hourly ? [0, 2, 4, 6, 8, 10, 12, 14] : []
      ColumnLayout {
        required property int modelData
        readonly property var h: root.d.hourly
        Layout.fillWidth: true
        Layout.preferredWidth: 1      // equal columns (their labels fill them)
        spacing: 3
        StyledText { Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; text: root.hour(h.time[modelData]); font.pixelSize: Theme.fontXs; color: Theme.foregroundDim }
        Glyph { Layout.fillWidth: true; text: Weather.glyph(h.weather_code[modelData], h.is_day[modelData]); size: Theme.fontLg; color: Theme.foreground }
        StyledText { Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; text: Math.round(h.temperature_2m[modelData]) + "°"; font.pixelSize: Theme.fontSm }
        StyledText { Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; text: (h.precipitation_probability[modelData] || 0) + "%"; font.pixelSize: Theme.fontXs; color: (h.precipitation_probability[modelData] || 0) >= 40 ? Theme.blue : Theme.textMuted }
      }
    }
  }

  // The week.
  SectionLabel { visible: !!(root.d && root.d.daily); text: "This week"; Layout.topMargin: 4 }
  Repeater {
    model: root.d && root.d.daily ? root.d.daily.time.length : 0
    RowLayout {
      required property int index
      readonly property var dd: root.d.daily
      Layout.fillWidth: true
      spacing: 10
      StyledText { Layout.preferredWidth: 52; text: root.day(dd.time[index], index); font.pixelSize: Theme.fontSm }
      Glyph { Layout.preferredWidth: 22; text: Weather.glyph(dd.weather_code[index], 1); size: Theme.fontMd }
      StyledText { Layout.fillWidth: true; text: Weather.describe(dd.weather_code[index]); font.pixelSize: Theme.fontSm; color: Theme.foregroundDim }
      StyledText { text: (dd.precipitation_probability_max[index] || 0) >= 20 ? "󰖗 " + dd.precipitation_probability_max[index] + "%" : ""; font.pixelSize: Theme.fontXs; color: Theme.blue }
      StyledText { Layout.preferredWidth: 70; horizontalAlignment: Text.AlignRight; text: Math.round(dd.temperature_2m_min[index]) + "° / " + Math.round(dd.temperature_2m_max[index]) + "°"; font.pixelSize: Theme.fontSm }
    }
  }

  RowLayout {
    Layout.fillWidth: true
    StyledText {
      Layout.fillWidth: true
      text: Weather.updated ? "Updated " + Qt.formatDateTime(new Date(Weather.updated), "HH:mm") + " · Open-Meteo" : ""
      font.pixelSize: Theme.fontXs
      color: Theme.textMuted
    }
    IconButton { icon: "󰑓"; iconSize: Theme.fontMd; implicitWidth: 28; implicitHeight: 28; onClicked: Weather.refresh() }
  }
  SettingsLink { page: "bar"; label: "Weather settings…" }
}
