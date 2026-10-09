-- HyprAzur bootstrap: module search path + clean reloads.
-- Loaded with dofile() from ~/.config/hypr/hyprland.lua before anything else.

local home = os.getenv("HOME")
local hyprazur = os.getenv("HYPRAZUR_PATH")
if hyprazur == nil or hyprazur == "" then
  hyprazur = home .. "/.local/share/hyprazur"
end

-- Drop our modules from the cache so a config reload re-reads every file.
local prefixes = { "default.hypr", "hypr", "hyprazur" }
local stale = {}
for module in pairs(package.loaded) do
  for _, prefix in ipairs(prefixes) do
    if module == prefix or module:sub(1, #prefix + 1) == prefix .. "." then
      table.insert(stale, module)
      break
    end
  end
end
for _, module in ipairs(stale) do
  package.loaded[module] = nil
end

-- Lookup order:
--   ~/.local/state/?.lua         generated state (hyprazur.current.theme.hyprland)
--   ~/.config/?.lua              user overrides (hypr.monitors, hypr.bindings, ...)
--   $HYPRAZUR_PATH/?.lua         HyprAzur defaults (default.hypr.*)
-- The Lua state survives a plain reload, so remember the original path once
-- instead of prepending to an already-prefixed one.
HYPRAZUR_BASE_PACKAGE_PATH = HYPRAZUR_BASE_PACKAGE_PATH or package.path
-- System Settings checks a change before it goes live by running
-- `Hyprland --verify-config` with the new generated files staged here.
local staged = os.getenv("HYPRAZUR_VERIFY_STATE")
package.path = (staged and staged ~= "" and (staged .. "/?.lua;") or "")
  .. home .. "/.local/state/?.lua;"
  .. home .. "/.config/?.lua;"
  .. hyprazur .. "/?.lua;"
  .. HYPRAZUR_BASE_PACKAGE_PATH

HYPRAZUR_PATH = hyprazur

-- Opt-out flags the user's hyprland.lua may set; reset every load because the
-- Lua state outlives a reload.
hyprazur_default_bindings = nil
