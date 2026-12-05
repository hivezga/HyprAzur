pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons

// Weather from Open-Meteo (free, no account). The location is the one picked in
// System Settings > Bar > Weather, or — when none is picked — looked up from
// your internet address (ipinfo.io). Refreshes every 30 minutes while
// something shows it; the last forecast is cached so the bar has it at startup.
Singleton {
  id: root

  property int users: 0
  readonly property var picked: Config.weather.location || {}
  readonly property bool automatic: typeof picked.lat !== "number"
  readonly property bool fahrenheit: Config.weather.units === "fahrenheit"

  property var place: ({})        // { name, lat, lon }
  property var data: null         // Open-Meteo forecast response
  property string error: ""
  property bool loading: false
  property real updated: 0

  readonly property var now: data && data.current ? data.current : null
  readonly property bool ready: now !== null
  readonly property string unit: fahrenheit ? "°F" : "°C"
  readonly property string temp: ready ? Math.round(now.temperature_2m) + "°" : "–"
  readonly property string icon: ready ? glyph(now.weather_code, now.is_day) : "󰖐"
  readonly property string summary: ready ? describe(now.weather_code) : (error || "Loading…")

  // WMO weather codes -> words and Nerd Font glyphs.
  function describe(code) {
    if (code === 0) return "Clear"
    if (code === 1) return "Mostly clear"
    if (code === 2) return "Partly cloudy"
    if (code === 3) return "Overcast"
    if (code === 45 || code === 48) return "Fog"
    if (code >= 51 && code <= 55) return "Drizzle"
    if (code === 56 || code === 57) return "Freezing drizzle"
    if (code === 61) return "Light rain"
    if (code === 63) return "Rain"
    if (code === 65) return "Heavy rain"
    if (code === 66 || code === 67) return "Freezing rain"
    if (code === 71) return "Light snow"
    if (code === 73) return "Snow"
    if (code === 75) return "Heavy snow"
    if (code === 77) return "Snow grains"
    if (code >= 80 && code <= 82) return "Rain showers"
    if (code === 85 || code === 86) return "Snow showers"
    if (code === 95) return "Thunderstorm"
    if (code === 96 || code === 99) return "Thunderstorm with hail"
    return "—"
  }
  function glyph(code, isDay) {
    const day = isDay === undefined || isDay === 1
    if (code === 0 || code === 1) return day ? "\u{F0599}" : "\u{F0594}"
    if (code === 2) return day ? "\u{F0595}" : "\u{F0F31}"
    if (code === 3) return "\u{F0590}"
    if (code === 45 || code === 48) return "\u{F0591}"
    if (code >= 51 && code <= 57) return "\u{F0597}"
    if (code === 61 || code === 63 || code === 80 || code === 81) return "\u{F0597}"
    if (code === 65 || code === 82) return "\u{F0596}"
    if (code === 66 || code === 67) return "\u{F067F}"
    if (code >= 71 && code <= 77 || code === 85 || code === 86) return "\u{F0598}"
    if (code === 95) return "\u{F067E}"
    if (code === 96 || code === 99) return "\u{F0593}"
    return "\u{F0590}"
  }

  function get(url, done) {
    const xhr = new XMLHttpRequest()
    xhr.onreadystatechange = () => {
      if (xhr.readyState !== XMLHttpRequest.DONE) return
      requestLimit.stop()
      if (xhr.status === 200) {
        try { done(JSON.parse(xhr.responseText)); return } catch (e) { console.warn("Weather:", e) }
      }
      root.loading = false
      root.error = xhr.status ? "Weather service error " + xhr.status : "Offline"
    }
    xhr.open("GET", url)
    xhr.send()
    // A request that never answers would otherwise block every later refresh (loading).
    requestLimit.xhr = xhr
    requestLimit.restart()
  }
  Timer {
    id: requestLimit
    property var xhr: null
    interval: 20000
    onTriggered: if (xhr) xhr.abort()   // ends as status 0: "Offline", loading cleared
  }

  function refresh() {
    if (loading) return
    loading = true
    if (!automatic) { place = { name: picked.name || "", lat: picked.lat, lon: picked.lon }; fetch(); return }
    get("https://ipinfo.io/json", d => {
      const [lat, lon] = String(d.loc || "").split(",").map(Number)
      if (isNaN(lat) || isNaN(lon)) { loading = false; error = "Couldn't find your location"; return }
      place = { name: [d.city, d.country].filter(x => x).join(", "), lat: lat, lon: lon }
      fetch()
    })
  }

  function fetch() {
    const p = place
    const url = "https://api.open-meteo.com/v1/forecast?latitude=" + p.lat.toFixed(3) + "&longitude=" + p.lon.toFixed(3)
      + "&current=temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,is_day,wind_speed_10m"
      + "&hourly=temperature_2m,weather_code,precipitation_probability,is_day&forecast_hours=24"
      + "&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset"
      + "&timezone=auto&forecast_days=7"
      + (fahrenheit ? "&temperature_unit=fahrenheit&wind_speed_unit=mph" : "")
    get(url, d => {
      root.data = d
      root.error = ""
      root.loading = false
      root.updated = Date.now()
      cache.setText(JSON.stringify({ place: root.place, data: d, updated: root.updated, fahrenheit: root.fahrenheit }) + "\n")
    })
  }

  // Refetch when the location or units change.
  onPickedChanged: if (users > 0) Qt.callLater(refresh)
  onFahrenheitChanged: if (users > 0) Qt.callLater(refresh)
  onUsersChanged: if (users > 0 && Date.now() - updated > 10 * 60 * 1000) Qt.callLater(refresh)

  Timer {
    interval: 30 * 60 * 1000
    repeat: true
    running: root.users > 0
    onTriggered: root.refresh()
  }
  // After a failure, try again sooner than the half-hourly refresh, and right away when
  // the network comes back.
  Timer {
    interval: 2 * 60 * 1000
    repeat: true
    running: root.users > 0 && root.error !== "" && !root.loading
    onTriggered: root.refresh()
  }
  Connections {
    target: Net
    function onOnlineChanged() { if (Net.online && root.users > 0 && root.error !== "") Qt.callLater(root.refresh) }
  }

  FileView {
    id: cache
    path: Paths.state + "/weather.json"
    printErrors: false
    atomicWrites: true
    onLoaded: {
      try {
        const c = JSON.parse(text())
        if (c.fahrenheit === root.fahrenheit) { root.place = c.place; root.data = c.data; root.updated = c.updated }
      } catch (e) { console.warn("Weather:", e) }
    }
  }
}
