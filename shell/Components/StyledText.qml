import QtQuick
import qs.Commons

// Text in the shell's interface font and palette. mono: the monospace font
// (code, commands); numbers that change use tabular figures either way.
// Plain text: a title or a name from outside must not count as markup (which can load
// pictures from the web). Set textFormat where the shell's own text has tags.
Text {
  property bool mono: false
  textFormat: Text.PlainText
  color: Theme.foreground
  font.family: mono ? Theme.fontFamily : Theme.fontFamilyUi
  font.pixelSize: Theme.fontMd
  font.features: { "tnum": 1 }
  elide: Text.ElideRight
  verticalAlignment: Text.AlignVCenter
  // Qt's own renderer: native (hinted) glyphs jitter while panels scale in and out.
  renderType: Text.QtRendering
}
