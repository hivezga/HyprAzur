-- HyprAzur defaults, loaded by ~/.config/hypr/hyprland.lua.
-- Don't edit these files; override in ~/.config/hypr/*.lua instead.

require("default.hypr.helpers")
-- Values from System Settings that the defaults below read (az.settings.desktop.opacity, ...).
az.settings = az.require_optional("hyprazur.settings.vars") or {}
require("default.hypr.envs")
require("default.hypr.looknfeel")
require("default.hypr.input")
require("default.hypr.windows")
require("default.hypr.layers")
require("default.hypr.autostart")
require("default.hypr.perf")

if _G.hyprazur_default_bindings ~= false then
  require("default.hypr.bindings.tiling")
  require("default.hypr.bindings.applications")
  require("default.hypr.bindings.utilities")
  require("default.hypr.bindings.clipboard")
  require("default.hypr.bindings.media")
end

-- Active theme (rendered by `hyprazur theme set`).
az.require_optional("hyprazur.current.theme.hyprland")

-- System Settings (generated from ~/.config/hyprazur/settings.json). Your own
-- ~/.config/hypr/*.lua files load after this, so hand edits always win.
az.require_optional("hyprazur.settings.hyprland")

-- Everything bound from here on comes from your own files (shown read-only in Settings).
az._phase = "user"
