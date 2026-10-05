-- HyprAzur defaults, loaded by ~/.config/hypr/hyprland.lua.
-- Don't edit these files; override in ~/.config/hypr/*.lua instead.

require("default.hypr.helpers")
require("default.hypr.envs")
require("default.hypr.looknfeel")
require("default.hypr.input")
require("default.hypr.windows")
require("default.hypr.layers")
require("default.hypr.autostart")

if _G.hyprazur_default_bindings ~= false then
  require("default.hypr.bindings.tiling")
  require("default.hypr.bindings.applications")
  require("default.hypr.bindings.utilities")
  require("default.hypr.bindings.clipboard")
  require("default.hypr.bindings.media")
end

-- Active theme (rendered by `hyprazur theme set`).
az.require_optional("hyprazur.current.theme.hyprland")
