pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Shell settings. Defaults come from default/settings/schema.json; your changes
// live in ~/.config/hyprazur/settings.json (written by System Settings or
// `hyprazur settings set`), watched and applied live. An older
// ~/.config/hyprazur/shell.json is still read underneath, for hand-written setups.
Singleton {
  id: root

  // FileView.text() blocks until loaded (blockLoading) and updates like a property,
  // so every section is complete the first time anything reads it.
  readonly property var schema: parse(schemaFile.text(), "schema.json").keys || ({})   // "dotted.key" -> spec
  readonly property var user: parse(userFile.text(), "settings.json")                  // settings.json, nested
  readonly property var legacy: parse(legacyFile.text(), "shell.json")                 // shell.json, nested
  // Edits System Settings has shown but not written yet ("dotted.key" -> value,
  // null = reset). Lets sliders feel instant; cleared once settings.json catches up.
  property var pending: ({})

  readonly property var userFlat: flatten(user, "")
  readonly property var values: resolve(schema, legacy, userFlat, pending)

  // Sections, as nested objects: Config.bar.height, Config.bar.logo.icon, ...
  readonly property var bar: section(values, "bar")
  readonly property var notifications: section(values, "notifications")
  readonly property var osd: section(values, "osd")
  readonly property var idle: section(values, "idle")
  readonly property var launcher: section(values, "launcher")
  readonly property var appearance: section(values, "appearance")
  readonly property var weather: section(values, "weather")

  function get(key) {
    return values[key]
  }

  // Nested JSON -> { "a.b.c": value }. Schema keys are leaves even when their value is an object.
  function flatten(obj, prefix) {
    const out = {}
    if (!obj || typeof obj !== "object") return out
    for (const k in obj) {
      if (k === "version") continue
      const path = prefix + k
      const v = obj[k]
      if (v && typeof v === "object" && !Array.isArray(v) && !(path in root.schema)) {
        const inner = flatten(v, path + ".")
        for (const ik in inner) out[ik] = inner[ik]
      } else {
        out[path] = v
      }
    }
    return out
  }

  function resolve(schema, legacy, userFlat, pending) {
    const out = {}
    for (const k in schema) if ("default" in schema[k]) out[k] = schema[k].default
    const old = flatten(legacy, "")
    for (const k in old) if (k in schema) out[k] = old[k]
    for (const k in userFlat) out[k] = userFlat[k]
    for (const k in pending) {
      if (pending[k] !== null) out[k] = pending[k]
      else if (schema[k] && "default" in schema[k]) out[k] = schema[k].default
      else delete out[k]
    }
    return out
  }

  function section(values, name) {
    const out = {}
    const prefix = name + "."
    for (const k in values) {
      if (!k.startsWith(prefix)) continue
      const parts = k.slice(prefix.length).split(".")
      let node = out
      for (let i = 0; i < parts.length - 1; i++) node = node[parts[i]] = node[parts[i]] || {}
      node[parts[parts.length - 1]] = values[k]
    }
    return out
  }

  function parse(text, what) {
    try {
      const data = JSON.parse(text || "{}")
      return data && typeof data === "object" ? data : {}
    } catch (e) {
      console.warn(`Config: ignoring invalid ${what}:`, e)
      return {}
    }
  }

  FileView {
    id: schemaFile
    path: Paths.root + "/default/settings/schema.json"
    blockLoading: true
  }

  // settings.json is replaced atomically; System Settings also calls this after each write
  // in case the file watch didn't survive the rename.
  function reloadUser() {
    userFile.reload()
  }

  FileView {
    id: userFile
    path: Paths.config + "/settings.json"
    blockLoading: true
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
  }

  FileView {
    id: legacyFile
    path: Paths.config + "/shell.json"
    blockLoading: true
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
  }
}
