import QtQuick
import qs.Commons

// Keeps an overlay around while it fades out. Bind `open`; `closing` stays true for
// Theme.animExit (+20 ms) after it closes, and `active` (open or closing) is what the
// LazyLoader should follow. opened(wasClosing) fires each time it opens; wasClosing
// means it was still fading out, i.e. it's still on the screen it was on.
QtObject {
  id: root

  property bool open: false
  readonly property bool closing: _closing
  readonly property bool active: open || _closing
  signal opened(bool wasClosing)

  property bool _closing: false
  property Timer _fade: Timer { interval: Theme.animExit + 20; onTriggered: root._closing = false }

  onOpenChanged: {
    if (open) {
      const was = _closing
      _fade.stop()
      _closing = false
      opened(was)
    } else {
      _closing = true
      _fade.restart()
    }
  }
}
