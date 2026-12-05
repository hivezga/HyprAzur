import QtQuick
import QtQuick.Layouts
import qs.Commons

// Says why a page couldn't load something: shows the `error` of each of `sources`
// (CliJson objects, or services with `error` and clearError()). Dismissing clears them.
Banner {
  id: root

  property var sources: []
  property string prefix: ""
  readonly property string message: sources.map(s => s ? s.error : "").filter(e => e).join("\n")

  Layout.fillWidth: true
  visible: message !== ""
  icon: "󰀦"
  tint: Theme.red
  text: prefix + message
  onDismissed: { for (const s of sources) if (s && s.clearError) s.clearError() }
}
