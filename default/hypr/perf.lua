-- Performance mode: blur, shadows and animations off, so the GPU's time goes to the game.
-- Turned on by hand (SUPER + SHIFT + G, the control center, `hyprazur toggle perf`) it
-- also drops gaps and rounded corners. Automatically on while a game is fullscreen
-- (System Settings > Gaming); then only the costly effects go, so windows on your
-- other screen don't jump around.
--
-- The config is reloaded with a fresh Lua state, so everything that must survive a
-- reload lives in files: your choice in ~/.local/state, the current state (read by
-- the shell) in $XDG_RUNTIME_DIR. The settings applied last (settings/late.lua) call
-- az.perf_update(), so the "before" values are captured after your own files ran.

local MANUAL = os.getenv("HOME") .. "/.local/state/hyprazur/perf-manual"
local STATE = (os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/hyprazur-perf.json"

local EFFECTS = { "decoration.blur.enabled", "decoration.shadow.enabled", "animations.enabled" }
local LAYOUT = { "general.gaps_in", "general.gaps_out", "decoration.rounding", "general.border_size" }
local OFF = {
  ["decoration.blur.enabled"] = false, ["decoration.shadow.enabled"] = false, ["animations.enabled"] = false,
  ["general.gaps_in"] = 0, ["general.gaps_out"] = 0, ["decoration.rounding"] = 0, ["general.border_size"] = 1,
}

az.perf = { active = false, manual = false, saved = nil, reason = "" }

local function set_all(values)
  local cfg = {}
  for path, value in pairs(values) do
    local node, parts = cfg, {}
    for part in path:gmatch("[^.]+") do
      parts[#parts + 1] = part
    end
    for i = 1, #parts - 1 do
      node[parts[i]] = node[parts[i]] or {}
      node = node[parts[i]]
    end
    node[parts[#parts]] = value
  end
  hl.config(cfg)
end

local function is_game(window)
  if not window or type(window.tags) ~= "table" then
    return false
  end
  for _, tag in ipairs(window.tags) do
    if tag == "game" or tag == "game*" then
      return true
    end
  end
  return false
end

-- A game (tagged "game" in apps/gaming.lua) fullscreen on any screen.
local function fullscreen_game()
  for _, monitor in ipairs(hl.get_monitors() or {}) do
    local ws = monitor.active_workspace
    if ws and ws.has_fullscreen and is_game(ws.fullscreen_window) then
      return ws.fullscreen_window
    end
  end
  return nil
end

local function write_state()
  if az.verifying then
    return
  end
  -- Written in place (one short line), so the shell's file watch keeps working.
  local file = io.open(STATE, "w")
  if not file then
    return
  end
  file:write(string.format('{ "active": %s, "manual": %s, "reason": "%s" }\n',
    tostring(az.perf.active), tostring(az.perf.manual), az.perf.reason))
  file:close()
end

local function restore()
  if az.perf.saved then
    set_all(az.perf.saved)
  end
  az.perf.active, az.perf.saved = false, nil
end

local function apply(keys)
  az.perf.saved = {}
  local off = {}
  for _, key in ipairs(keys) do
    az.perf.saved[key] = hl.get_config(key)
    off[key] = OFF[key]
  end
  set_all(off)
  az.perf.active = true
end

function az.perf_update()
  local manual = az.file_exists(MANUAL)
  local auto = ((az.settings or {}).gaming or {}).performanceAuto ~= false
  local game = (not manual and auto) and fullscreen_game() or nil
  local want = manual or game ~= nil
  -- Switching between automatic and by-hand changes what's turned off: start over.
  if az.perf.active and (not want or manual ~= az.perf.manual) then
    restore()
  end
  if want and not az.perf.active then
    local keys = {}
    for _, key in ipairs(EFFECTS) do
      keys[#keys + 1] = key
    end
    if manual then
      for _, key in ipairs(LAYOUT) do
        keys[#keys + 1] = key
      end
    end
    apply(keys)
  end
  az.perf.manual = manual
  az.perf.reason = manual and "manual" or (game and "game" or "")
  write_state()
end

function az.perf_toggle()
  if az.file_exists(MANUAL) then
    os.remove(MANUAL)
  else
    local file = io.open(MANUAL, "w")
    if file then
      file:write("on\n")
      file:close()
    end
  end
  az.perf_update()
end

-- Follow games going fullscreen, leaving it, closing, or moving between workspaces.
for _, sub in ipairs(AZ_PERF_SUBSCRIPTIONS or {}) do
  pcall(function() sub:remove() end)
end
AZ_PERF_SUBSCRIPTIONS = {}
for _, event in ipairs({ "window.fullscreen", "window.active", "window.close", "window.destroy",
                         "window.move_to_workspace", "workspace.active", "monitor.removed" }) do
  table.insert(AZ_PERF_SUBSCRIPTIONS, hl.on(event, function() az.perf_update() end))
end
