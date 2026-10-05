import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// Which app opens links, folders, pictures… and the terminal HyprAzur uses.
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  property var roles: ({})
  property var terminals: []

  function refresh() { appsProc.running = true }
  Component.onCompleted: { refresh(); termProc.running = true }

  Process {
    id: appsProc
    command: [Paths.cli, "settings", "default-apps"]
    stdout: StdioCollector { onStreamFinished: { try { page.roles = JSON.parse(text) } catch (e) {} } }
  }
  Process {
    id: termProc
    command: [Paths.cli, "settings", "terminals"]
    stdout: StdioCollector { onStreamFinished: { try { page.terminals = JSON.parse(text) } catch (e) {} } }
  }
  Process { id: setProc; onExited: page.refresh() }

  function setDefault(role, id) {
    setProc.command = [Paths.cli, "settings", "set-default", role, id]
    setProc.running = true
  }

  component RoleRow: ChoiceRow {
    required property string role
    anchor: "apps." + role
    readonly property var info: page.roles[role] || { default: "", apps: [] }
    options: info.apps.map(a => ({ value: a.id, label: a.name }))
    value: info.default
    onChosen: v => page.setDefault(role, v)
  }

  SettingsGroup {
    title: "Open with"

    RoleRow { role: "browser"; title: "Web browser"; icon: "󰖟"; iconTint: Theme.blue }
    RoleRow { role: "files"; title: "Folders"; icon: "󰉋"; iconTint: Theme.yellow }
    RoleRow { role: "text"; title: "Text files"; icon: "󰈙"; iconTint: Theme.foregroundDim }
    RoleRow { role: "image"; title: "Pictures"; icon: "󰋩"; iconTint: Theme.green }
    RoleRow { role: "video"; title: "Videos"; icon: "󰕧"; iconTint: Theme.red }
    RoleRow { role: "audio"; title: "Music & audio"; icon: "󰝚"; iconTint: Theme.magenta }
    RoleRow { role: "pdf"; title: "PDF documents"; icon: "󰈦"; iconTint: Theme.orange }
    RoleRow { role: "mail"; title: "Email links"; icon: "󰇮"; iconTint: Theme.cyan }
  }

  SettingsGroup {
    title: "HyprAzur"
    footer: "The terminal opens with SUPER + RETURN, for the drop-down terminal and for commands run from the launcher. Terminal editors open in it."

    ChoiceRow {
      key: "apps.terminal"
      icon: "󰆍"
      iconTint: Theme.foregroundDim
      title: "Terminal"
      options: page.terminals.map(t => ({ value: t, label: t }))
    }
    TextRow {
      key: "apps.editor"
      icon: "󰏫"
      iconTint: Theme.green
      title: "Editor"
      subtitle: "Command for SUPER + SHIFT + N and $EDITOR, e.g. code, zeditor, nvim. Empty picks one automatically."
      placeholder: "automatic"
      mono: true
      fieldWidth: 180
    }
  }
}
