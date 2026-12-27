pragma Singleton
import QtQuick
import Quickshell

// Text from outside (notifications, window titles, songs, devices) where the shell shows markup.
Singleton {
  id: root

  // Shown as it is: nothing in it counts as a tag.
  function plain(text) {
    return String(text ?? "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;")
  }

  // The characters that &lt; &#39; and the like stand for.
  function decode(text) {
    const names = { lt: "<", gt: ">", amp: "&", quot: "\"", apos: "'", nbsp: "\u00a0" }
    return String(text ?? "").replace(/&(?:#(\d{1,7})|#x([0-9a-f]{1,6})|(lt|gt|amp|quot|apos|nbsp));/gi, (all, dec, hex, name) => {
      if (name) return names[name.toLowerCase()]
      const code = dec ? parseInt(dec, 10) : parseInt(hex, 16)
      return code > 0 && code <= 0x10ffff ? String.fromCodePoint(code) : all
    })
  }

  // Web and mail links only: text from outside must not open files or other programs.
  function safeLink(url) { return /^(https?:\/\/|mailto:)/i.test(url) }

  function attribute(attributes, name) {
    const m = attributes.match(new RegExp("(?:^|\\s)" + name + "\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s\"'>]+))", "i"))
    return m ? decode(m[1] ?? m[2] ?? m[3] ?? "").trim() : ""
  }

  // A notification's markup for Text.StyledText. The result is put together from our own b, i,
  // u, a and br tags (and img, only with `images`) and escaped text, so nothing the sender
  // wrote gets through as a tag, however it is nested or left open.
  function clean(text, images) {
    const src = String(text ?? "").slice(0, 4000)      // far more than a card shows
    const tag = /<(\/?)(b|i|u|a|br|img)((?:\s(?:"[^"]*"|'[^']*'|[^<>"'])*)?)\/?>/gi
    const open = []
    let out = "", at = 0, m
    while ((m = tag.exec(src)) !== null) {
      out += plain(decode(src.slice(at, m.index)))
      at = tag.lastIndex
      const closing = m[1] !== "", name = m[2].toLowerCase(), attributes = m[3] || ""
      if (name === "br") out += "<br>"
      else if (name === "img") {
        const url = images && !closing ? attribute(attributes, "src") : ""
        if (/^(https?|file):\/\//i.test(url)) out += "<img src=\"" + plain(url) + "\">"
      } else if (closing) {
        // Also closes what was opened inside it; a tag that isn't open is dropped.
        const depth = open.lastIndexOf(name)
        while (depth >= 0 && open.length > depth) out += "</" + open.pop() + ">"
      } else if (name === "a") {
        const url = attribute(attributes, "href")
        if (safeLink(url) && open.indexOf("a") < 0) { out += "<a href=\"" + plain(url) + "\">"; open.push("a") }
      } else { out += "<" + name + ">"; open.push(name) }
    }
    out += plain(decode(src.slice(at)))
    while (open.length) out += "</" + open.pop() + ">"
    return out
  }
}
