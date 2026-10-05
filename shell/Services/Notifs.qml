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

  property var _expiry: ({})

  NotificationServer {
    id: server
    keepOnReload: true
    persistenceSupported: true
    bodySupported: true
    bodyMarkupSupported: true
    bodyHyperlinksSupported: true
    bodyImagesSupported: true
    actionsSupported: true
    actionIconsSupported: true
    imageSupported: true

    onNotification: notification => {
      notification.tracked = true
      if (notification.lastGeneration) return
      if (root.dnd && notification.urgency !== NotificationUrgency.Critical) return
      root.showPopup(notification)
    }
  }

  function showPopup(n) {
    const limit = Config.notifications.maxPopups
    root.popups = [n].concat(root.popups.filter(p => p !== n)).slice(0, limit)
    if (n.urgency !== NotificationUrgency.Critical) {
      // expireTimeout is passed through from D-Bus unchanged, i.e. in milliseconds.
      const ms = n.expireTimeout > 0 ? n.expireTimeout : Config.notifications.timeout
      const expiry = Object.assign({}, root._expiry)
      expiry[n.id] = Date.now() + ms
      root._expiry = expiry
    }
  }

  function hidePopup(n) {
    root.popups = root.popups.filter(p => p !== n)
  }

  // When the last popup goes, its window unmaps under the pointer and never
  // gets a hover-leave, so release the expiry hold here.
  onPopupsChanged: if (root.popups.length === 0) root.hoverHold = false

  // Close the popup and remove it from history.
  function dismiss(n) {
    hidePopup(n)
    n.dismiss()
  }

  function dismissLatest() {
    if (root.popups.length) dismiss(root.popups[0])
    else if (root.history.length) root.history[0].dismiss()
  }

  function dismissAll() {
    root.popups = []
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
    const actions = actionsOf(n)
    const action = actions.find(a => a.identifier === "default")
    if (action) invoke(n, action)
    else dismiss(n)
  }

  function toggleDnd() {
    root.dnd = !root.dnd
    if (root.dnd) root.popups = []
  }

  // image/appIcon may be a file path, a URL, or a freedesktop icon name.
  function resolveIcon(value) {
    if (!value) return ""
    if (value.startsWith("/")) return "file://" + value
    if (/^(file:|image:|data:|qrc:|https?:)/.test(value)) return value
    return Quickshell.iconPath(value, true)
  }

  function icon(n) {
    return resolveIcon(n.image) || resolveIcon(n.appIcon) || resolveIcon(n.desktopEntry)
  }

  // Drop expired popups.
  Timer {
    interval: 250
    repeat: true
    running: root.popups.length > 0
    onTriggered: {
      if (root.hoverHold) return
      const now = Date.now()
      const keep = root.popups.filter(p => !(root._expiry[p.id] && root._expiry[p.id] <= now))
      if (keep.length !== root.popups.length) root.popups = keep
    }
  }

  IpcHandler {
    target: "notifications"
    function dismiss(): void { root.dismissLatest() }
    function dismissAll(): void { root.dismissAll() }
    function toggleDnd(): void { root.toggleDnd() }
  }
}
