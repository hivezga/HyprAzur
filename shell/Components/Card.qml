import QtQuick
import QtQuick.Effects
import qs.Commons

// A rounded, translucent surface with a hairline border. `shadow: true` lifts a
// floating card (launcher, panels, popups) off what's behind it: an analytic,
// cached shadow (RectangularShadow), cheap enough for NVIDIA. It needs room around
// the card inside its window.
Rectangle {
  id: card
  property bool shadow: false

  color: Theme.surface
  radius: Theme.radiusLg
  border.width: 1
  border.color: Theme.border

  RectangularShadow {
    visible: card.shadow && !Theme.reduceMotion
    z: -1
    anchors.fill: parent
    radius: card.radius
    offset.y: Theme.shadowOffset
    blur: Theme.shadowBlur
    color: Theme.shadowColor
    cached: true
  }
}
