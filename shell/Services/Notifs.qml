pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import qs.Commons

// Notification daemon: popups + history (the notification center) + do-not-disturb.
Singleton {
  id: root

  // Everything still tracked (shown in the notification center), newest first.
  readonly property var history: server.trackedNotifications.values.slice().reverse()
  readonly property int count: history.length

  // Notifications currently shown as popups, newest first.
  property var popups: []
  property bool dnd: false
  // Popups don't expire while the pointer is over them.
  property bool hoverHold: false

  // When each notification arrived (by id), for "5 min ago" in the cards.
  property var receivedAt: ({})
  property real now: Date.now()
  Timer { interval: 30000; repeat: true; running: root.count > 0; onTriggered: root.now = Date.now() }
  function ago(n) {
    const t = n ? root.receivedAt[n.id] : 0
    if (!t) return ""
    const min = Math.floor((root.now - t) / 60000)
    if (min < 1) return "now"
    if (min < 60) return min + " min"
    const d = new Date(t)
    return new Date(root.now).toDateString() === d.toDateString() ? Qt.formatTime(d, "HH:mm") : Qt.formatDateTime(d, "ddd HH:mm")
  }

  property var _expiry: ({})
  // Expired popups play their exit animation before they're removed.
  property var leaving: []
  property var _leaveAt: ({})

  NotificationServer {
    id: server
    keepOnReload: true
    persistenceSupported: true
    bodySupported: true
    bodyMarkupSupported: true
    bodyHyperlinksSupported: true
    // Pictures linked from a notification's text are fetched from the web: off unless
    // allowed (System Settings > Privacy & Security). App icons and attached images still show.
    bodyImagesSupported: Config.get("privacy.notifications.images") === true
    actionsSupported: true
    actionIconsSupported: true
    imageSupported: true

    onNotification: notification => {
      notification.tracked = true
      // Its app took it back, or it was dismissed: it is destroyed right after this.
      notification.closed.connect(() => root._gone(notification))
      // Its app changed it (a finished download): shown again, or for longer.
      notification.summaryChanged.connect(() => root._changed(notification))
      notification.bodyChanged.connect(() => root._changed(notification))
      // Keep only the arrival times of notifications still tracked (the map grew all session).
      const at = {}
      for (const n of server.trackedNotifications.values) if (root.receivedAt[n.id]) at[n.id] = root.receivedAt[n.id]
      at[notification.id] = Date.now()
      root.receivedAt = at
      if (notification.lastGeneration) return
      if (root._popsUp(notification)) root.showPopup(notification)
    }
  }

  function _popsUp(n) {
    if (n.urgency === NotificationUrgency.Critical) return true
    // One picked for the island comes up there instead (a critical one in both).
    return !root.dnd && !Island.notifies(n)
  }

  // Title and text change one after the other: both count as one change, a moment later.
  property var _updated: []
  function _changed(n) {
    if (root._updated.indexOf(n) < 0) root._updated = root._updated.concat([n])
    Qt.callLater(root._showUpdated)
  }
  function _showUpdated() {
    const list = root._updated
    root._updated = []
    for (const n of list) {
      const at = Object.assign({}, root.receivedAt)
      at[n.id] = Date.now()
      root.receivedAt = at
      root.now = Date.now()
      if (!root._popsUp(n)) continue
      // One that is already on its way out comes in again as a new card.
      if (root.leaving.indexOf(n) >= 0) hidePopup(n)
      if (root.popups.indexOf(n) < 0) root.showPopup(n)
      else { root._expireLater(n); Qt.callLater(root._schedule) }
    }
  }

  function _gone(n) {
    root._updated = root._updated.filter(p => p !== n)
    if (root.popups.indexOf(n) >= 0 || root.leaving.indexOf(n) >= 0) hidePopup(n)
    const expiry = Object.assign({}, root._expiry), leaveAt = Object.assign({}, root._leaveAt)
    delete expiry[n.id]
    delete leaveAt[n.id]
    root._expiry = expiry
    root._leaveAt = leaveAt
  }

  function showPopup(n) {
    const limit = Config.notifications.maxPopups
    root.popups = [n].concat(root.popups.filter(p => p !== n)).slice(0, limit)
    root._expireLater(n)
  }

  function _expireLater(n) {
    const expiry = Object.assign({}, root._expiry)
    // expireTimeout is passed through from D-Bus unchanged, i.e. in milliseconds.
    if (n.urgency === NotificationUrgency.Critical) delete expiry[n.id]
    else expiry[n.id] = Date.now() + (n.expireTimeout > 0 ? n.expireTimeout : Config.notifications.timeout)
    root._expiry = expiry
  }

  function hidePopup(n) {
    root.popups = root.popups.filter(p => p !== n)
    root.leaving = root.leaving.filter(p => p !== n)
  }

  // When the last popup goes, its window unmaps under the pointer and never
  // gets a hover-leave, so release the expiry hold here.
  onPopupsChanged: {
    if (root.popups.length === 0) root.hoverHold = false
    Qt.callLater(root._schedule)
  }

  // Close the popup and remove it from history.
  function dismiss(n) {
    if (!n) return
    hidePopup(n)
    n.dismiss()
  }

  function dismissLatest() {
    if (root.popups.length) dismiss(root.popups[0])
    else if (root.history.length) root.history[0].dismiss()
  }

  function dismissAll() {
    root.popups = []
    root.leaving = []
    for (const n of server.trackedNotifications.values.slice()) n.dismiss()
  }

  // Notification.actions is a QML list, not a JS array: copy it before using array methods.
  function actionsOf(n) {
    const out = []
    if (!n || !n.actions) return out
    for (let i = 0; i < n.actions.length; i++) out.push(n.actions[i])
    return out
  }

  // Run an action. The server closes non-resident notifications itself after
  // an action; resident ones are meant to stay. Hide the popup first, since n
  // may be destroyed by invoke().
  function invoke(n, action) {
    hidePopup(n)
    action.invoke()
  }

  // What clicking a notification does: its default action, else just dismiss.
  function activate(n) {
    if (!n) return
    const actions = actionsOf(n)
    const action = actions.find(a => a.identifier === "default")
    if (action) invoke(n, action)
    else dismiss(n)
  }

  function toggleDnd() {
    root.dnd = !root.dnd
    if (root.dnd) { root.popups = []; root.leaving = [] }
  }

  // image/appIcon may be a file path, a URL, or a freedesktop icon name.
  function resolveIcon(value) {
    if (!value) return ""
    if (value.startsWith("/")) return "file://" + value
    // From the web only when pictures may be (Privacy & Security): fetching one tells its site.
    if (/^https?:/i.test(value)) return Config.get("privacy.notifications.images") === true ? value : ""
    if (/^(file:|image:|data:|qrc:)/.test(value)) return value
    return Quickshell.iconPath(value, true)
  }

  function icon(n) {
    return resolveIcon(n.image) || resolveIcon(n.appIcon) || resolveIcon(n.desktopEntry)
  }

  // Expired popups first slide out (leaving), then go. One single-shot timer is set for
  // whatever is due next — a popup's expiry or the end of a leaving popup's exit — and
  // is set again whenever the popups or the hover hold change.
  function _schedule() {
    let next = Infinity
    for (const p of root.popups) {
      if (root.leaving.indexOf(p) >= 0) next = Math.min(next, (root._leaveAt[p.id] || 0) + Theme.animExit + 40)
      else if (!root.hoverHold && root._expiry[p.id]) next = Math.min(next, root._expiry[p.id])
    }
    if (next === Infinity) { expiryTimer.stop(); return }
    expiryTimer.interval = Math.max(1, next - Date.now())
    expiryTimer.restart()
  }
  onHoverHoldChanged: Qt.callLater(root._schedule)
  Timer {
    id: expiryTimer
    onTriggered: {
      const now = Date.now()
      if (!root.hoverHold) {
        const expired = root.popups.filter(p => root._expiry[p.id] && root._expiry[p.id] <= now && root.leaving.indexOf(p) < 0)
        if (expired.length) {
          const at = Object.assign({}, root._leaveAt)
          for (const p of expired) at[p.id] = now
          root._leaveAt = at
          root.leaving = root.leaving.concat(expired)
        }
      }
      const gone = root.leaving.filter(p => now - (root._leaveAt[p.id] || 0) >= Theme.animExit + 40)
      if (gone.length) {
        root.popups = root.popups.filter(p => gone.indexOf(p) < 0)
        root.leaving = root.leaving.filter(p => gone.indexOf(p) < 0)
      }
      root._schedule()
    }
  }

  IpcHandler {
    target: "notifications"
    function dismiss(): void { root.dismissLatest() }
    function dismissAll(): void { root.dismissAll() }
    function toggleDnd(): void { root.toggleDnd() }
  }
}
