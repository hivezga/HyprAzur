import QtQuick
import qs.Commons
import "modules.js" as Modules

// Loads one bar module by id and hands it the bar it lives in (`bar`: position,
// vertical, monitorName, the window). A module that has nothing to show sets
// `shown: false` and takes no space (an own `visible` can't be used for that:
// it reads false while its parent is hidden, so it could never come back).
Loader {
  id: loader

  property string moduleId: ""
  property var bar: null

  readonly property var info: Modules.modules[moduleId] || null
  source: info ? Qt.resolvedUrl("widgets/" + info.file) : ""
  readonly property bool shown: status === Loader.Ready && !!item && item.shown !== false
  // Modules that come and go (now playing, privacy, recording…) fade in and out;
  // a hidden one takes no space once it has faded.
  visible: shown || opacity > 0.01
  opacity: shown ? 1 : 0
  Behavior on opacity { NumberAnimation { duration: Theme.anim; easing.type: Theme.easing } }
  asynchronous: false

  onLoaded: if ("bar" in item) item.bar = Qt.binding(() => loader.bar)
}
