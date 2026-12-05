pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons

// You: name, picture (~/.face, also given to AccountsService for the login
// screen), groups. Changed from System Settings > Your Account.
Singleton {
  id: root

  property var info: ({})
  property int revision: 0          // bumps when the picture changes (breaks image caching)
  property string error: ""

  readonly property string user: info.user || Quickshell.env("USER") || ""
  readonly property string name: info.realName || user
  readonly property string picture: info.picture ? "file://" + info.picture + "?v=" + revision : ""
  readonly property string initials: name.split(/\s+/).filter(w => w).slice(0, 2).map(w => w[0]).join("").toUpperCase() || "?"

  function refresh() { readProc.running = true }
  function setName(n) { run(["account-name", n]) }
  function setPicture(path) { run(["account-picture", path]) }
  function useInitials() { run(["account-picture", "--initials"]) }
  function removePicture() { run(["account-picture", "--remove"]) }
  function choosePicture() { picker.running = true }

  function run(args) {
    writeCli.command = [Paths.cli, "settings"].concat(args)
    writeCli.run()
  }

  Component.onCompleted: refresh()

  Process {
    id: readProc
    command: [Paths.cli, "settings", "account"]
    stdout: StdioCollector { onStreamFinished: { try { root.info = JSON.parse(text) } catch (e) { console.warn("Account:", e) } } }
  }
  CliJson {
    id: writeCli
    onLoaded: data => { root.error = (data.errors || []).join("\n"); root.revision++; root.refresh() }
    onFailed: error => { root.error = error; root.revision++; root.refresh() }
  }
  Process {
    id: picker
    command: ["zenity", "--file-selection", "--title=Your picture", "--file-filter=Images | *.png *.jpg *.jpeg *.webp *.gif *.bmp *.svg"]
    stdout: StdioCollector { onStreamFinished: { const f = text.trim(); if (f) root.setPicture(f) } }
  }
}
