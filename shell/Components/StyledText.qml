import QtQuick
import qs.Commons

// Text in the shell's interface font and palette. mono: the monospace font
// (code, commands); numbers that change use tabular figures either way.
Text {
  property bool mono: false
  color: Theme.foreground
  font.family: mono ? Theme.fontFamily : Theme.fontFamilyUi
  font.pixelSize: Theme.fontMd
  font.features: { "tnum": 1 }
  elide: Text.ElideRight
  verticalAlignment: Text.AlignVCenter
  // Qt's own renderer: native (hinted) glyphs jitter while panels scale in and out.
  renderType: Text.QtRendering
}
