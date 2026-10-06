import QtQuick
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
  visible: status === Loader.Ready && item && item.shown !== false
  asynchronous: false

  onLoaded: if ("bar" in item) item.bar = Qt.binding(() => loader.bar)
}
