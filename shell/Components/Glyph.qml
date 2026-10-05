import QtQuick
import qs.Commons

// A Nerd Font icon glyph.
Text {
  property real size: Theme.fontLg
  color: Theme.foreground
  font.family: Theme.fontFamily
  font.pixelSize: size
  horizontalAlignment: Text.AlignHCenter
  verticalAlignment: Text.AlignVCenter
  renderType: Text.NativeRendering
  Behavior on color { ColorAnimation { duration: Theme.animFast } }
}
