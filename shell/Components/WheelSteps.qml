import QtQuick

// Turns wheel events into whole notches. A mouse wheel sends one 120-unit event per
// click; touchpads and high-resolution wheels send many small ones, which add up here
// so one flick doesn't skip several tracks or workspaces.
//   WheelSteps { id: notches }
//   onWheel: w => { const n = notches.take(w.angleDelta.y); if (n) step(n) }   // n > 0: up
QtObject {
  property real _acc: 0
  property double _last: 0

  function take(delta) {
    const now = Date.now()
    // A pause or a change of direction starts a new gesture.
    if (now - _last > 500 || (delta > 0) !== (_acc > 0)) _acc = 0
    _last = now
    _acc += delta
    const n = Math.trunc(_acc / 120)
    _acc -= n * 120
    return n
  }
}
