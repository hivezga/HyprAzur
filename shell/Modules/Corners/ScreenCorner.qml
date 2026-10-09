import QtQuick
import QtQuick.Shapes

// One rounded screen corner: the square of `size` minus a quarter circle, in black,
// drawn for the top-left corner and rotated into place for the others.
Shape {
  id: root
  property int size: 16
  property int corner: 0          // 0 top-left, 1 top-right, 2 bottom-right, 3 bottom-left

  width: size
  height: size
  rotation: corner * 90
  preferredRendererType: Shape.CurveRenderer

  ShapePath {
    fillColor: "black"
    strokeWidth: -1
    startX: 0
    startY: 0
    PathLine { x: root.size; y: 0 }
    PathArc { x: 0; y: root.size; radiusX: root.size; radiusY: root.size; direction: PathArc.Counterclockwise }
    PathLine { x: 0; y: 0 }
  }
}
