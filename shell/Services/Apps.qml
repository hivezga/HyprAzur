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

  function launch(entry) {
    const usage = Object.assign({}, root.usage)
    usage[entry.id] = (usage[entry.id] || 0) + 1
    root.usage = usage
    usageFile.setText(JSON.stringify(usage))
    const args = ["app2unit"]
    if (entry.runInTerminal) args.push("-T")
    args.push(entry.id + ".desktop")
    Quickshell.execDetached(args)
  }

  function icon(entry) {
    return Quickshell.iconPath(entry.icon, "application-x-executable")
  }
}
