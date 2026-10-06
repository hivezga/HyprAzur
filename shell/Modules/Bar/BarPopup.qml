import QtQuick
import Quickshell

// A popup next to an item in the bar, opening away from the screen edge the bar
// is on (below a top bar, to the right of a left bar, ...). Put content inside.
PopupWindow {
  id: popup

  property var bar: null
  property Item target: null
  property int gap: 6
  readonly property string side: bar ? bar.position : "top"

  color: "transparent"
  anchor.item: target
  anchor.rect.x: side === "left" ? (target ? target.width : 0) + gap : side === "right" ? -gap : 0
  anchor.rect.y: side === "top" ? (target ? target.height : 0) + gap : side === "bottom" ? -gap : 0
  anchor.rect.w: side === "left" || side === "right" ? 1 : (target ? target.width : 1)
  anchor.rect.h: side === "top" || side === "bottom" ? 1 : (target ? target.height : 1)
  anchor.edges: side === "top" ? Edges.Top : side === "bottom" ? Edges.Bottom : side === "left" ? Edges.Left : Edges.Right
  anchor.gravity: side === "top" ? Edges.Bottom : side === "bottom" ? Edges.Top : side === "left" ? Edges.Right : Edges.Left
  anchor.adjustment: PopupAdjustment.Slide
}
