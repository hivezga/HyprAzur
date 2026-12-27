import QtQuick
import qs.Commons

// A Nerd Font icon glyph.
Text {
  property real size: Theme.fontLg
  textFormat: Text.PlainText
  color: Theme.foreground
  font.family: Theme.fontFamily
  font.pixelSize: size
  horizontalAlignment: Text.AlignHCenter
  verticalAlignment: Text.AlignVCenter
  // Qt's own renderer: native (hinted) glyphs jitter while panels scale in and out.
  renderType: Text.QtRendering
  Behavior on color { ColorAnimation { duration: Theme.animFast } }
}
