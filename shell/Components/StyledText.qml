import QtQuick
import qs.Commons

// Text in the shell's font and palette.
Text {
  color: Theme.foreground
  font.family: Theme.fontFamily
  font.pixelSize: Theme.fontMd
  elide: Text.ElideRight
  verticalAlignment: Text.AlignVCenter
  renderType: Text.NativeRendering
}
