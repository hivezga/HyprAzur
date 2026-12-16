pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons

// Installed applications with search ranked by match quality and launch frequency.
Singleton {
  id: root

  readonly property var all: DesktopEntries.applications.values
    .filter(e => !e.noDisplay)
    .sort((a, b) => a.name.localeCompare(b.name))

  property var usage: ({})

  FileView {
    id: usageFile
    path: Paths.state + "/app-usage.json"
    printErrors: false
    atomicWrites: true
    onLoaded: {
      try { root.usage = JSON.parse(text() || "{}") } catch (e) { root.usage = {} }
    }
  }

  function score(entry, q) {
    const name = entry.name.toLowerCase()
    let s = -1
    if (name === q) s = 1000
    else if (name.startsWith(q)) s = 800
    else if (name.split(/[\s\-_.]+/).some(w => w.startsWith(q))) s = 600
    else if (name.includes(q)) s = 400
    else {
      const extra = [entry.genericName || "", entry.comment || "", (entry.keywords || []).join(" "), entry.id || ""].join(" ").toLowerCase()
      if (extra.includes(q)) s = 250
      else {
        // Subsequence match ("ffx" -> "Firefox").
        let i = 0
        for (const ch of name) if (ch === q[i]) i++
        if (i === q.length) s = 100
      }
    }
    if (s < 0) return -1
    return s + Math.min(200, (root.usage[entry.id] || 0) * 10)
  }

  function search(query) {
    const q = query.trim().toLowerCase()
    if (!q) {
      // Empty query: most used first, then alphabetical.
      return root.all.slice().sort((a, b) => (root.usage[b.id] || 0) - (root.usage[a.id] || 0))
    }
    return root.all
      .map(e => ({ e: e, s: score(e, q) }))
      .filter(x => x.s >= 0)
      .sort((a, b) => b.s - a.s)
      .map(x => x.e)
  }

  // Hybrid laptops: apps that ask for the powerful GPU start on it (prime-run /
  // DRI_PRIME=1), from System Settings > Graphics & Hardware (core/src/hardware.rs).
  property var offload: ({ offloadCommand: [], offloadApps: [] })
  FileView {
    path: Paths.state + "/settings/hardware.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: { try { root.offload = JSON.parse(text()) } catch (e) { console.warn("Apps:", e) } }
  }

  // Games whose store made no menu entry (Steam and Lutris games, Epic shortcuts that only
  // went on the Desktop) get one from the backend; the list above picks it up as it lands.
  property real _gamesSyncedAt: 0
  function syncGames() {
    if (Date.now() - root._gamesSyncedAt < 60000) return
    root._gamesSyncedAt = Date.now()
    Quickshell.execDetached([Paths.cli, "settings", "game-shortcuts"])
  }
  Component.onCompleted: syncGames()

  function launch(entry) {
    const usage = Object.assign({}, root.usage)
    usage[entry.id] = (usage[entry.id] || 0) + 1
    root.usage = usage
    usageFile.setText(JSON.stringify(usage))
    const wrap = root.offload.offloadCommand || []
    if (wrap.length && (root.offload.offloadApps || []).indexOf(entry.id) >= 0 && entry.command.length) {
      Quickshell.execDetached(["app2unit", "--"].concat(wrap, entry.command))
      return
    }
    const args = ["app2unit"]
    if (entry.runInTerminal) args.push("-T")
    // app2unit only takes spec-valid IDs; Steam names its shortcuts after the game
    // ("Total War WARHAMMER III.desktop"), so those run from their Exec line instead.
    if (/^[A-Za-z0-9_.-]+$/.test(entry.id)) args.push(entry.id + ".desktop")
    else if (entry.command.length) args.push.apply(args, ["--"].concat(entry.command))
    else return
    Quickshell.execDetached(args)
  }

  function icon(entry) {
    return Quickshell.iconPath(entry.icon, "application-x-executable")
  }
}
