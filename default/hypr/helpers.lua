-- Shared helpers for HyprAzur's Hyprland config (global `az`).
-- Every binding carries a description so the SUPER+K cheatsheet can list it.

az = az or {}

-- True while `Hyprland --verify-config` only checks a config (System Settings and install.sh do
-- that): it must not write files the running desktop reads.
az.verifying = (os.getenv("HYPRAZUR_VERIFY_STATE") or "") ~= ""

function az.quote(value)
  return "'" .. tostring(value):gsub("'", "'\\''") .. "'"
end

function az.file_exists(path)
  local file = io.open(path, "r")
  if file then
    file:close()
    return true
  end
  return false
end

function az.cmd_present(command)
  for dir in ((os.getenv("PATH") or "/usr/bin") .. ":"):gmatch("([^:]*):") do
    if dir ~= "" and az.file_exists(dir .. "/" .. command) then
      return true
    end
  end
  return false
end

-- Run a command as its own systemd scope (uwsm-friendly, survives the launcher).
function az.launch(command)
  return "app2unit -- " .. command
end

-- The shell is up when one of its layers exists (its wallpaper layer always does).
-- Cheap and non-blocking: no process is spawned.
function az.shell_alive()
  for _, layer in ipairs(hl.get_layers() or {}) do
    if type(layer.namespace) == "string" and layer.namespace:sub(1, 9) == "hyprazur-" then
      return true
    end
  end
  return false
end

-- A shell shortcut that still does something useful when the shell is down:
-- it starts the shell again (and the app launcher opens wofi meanwhile).
local function shell_action(name)
  local shortcut = hl.dsp.global("hyprazur:" .. name)
  return function()
    if az.shell_alive() then
      hl.dispatch(shortcut)
      return
    end
    hl.dispatch(hl.dsp.exec_cmd("hyprazur session shell-revive"))
    if name == "launcher" and az.cmd_present("wofi") then
      hl.dispatch(hl.dsp.exec_cmd("wofi --show drun"))
    end
  end
end

-- Resolve the action forms accepted by az.bind:
--   "command"            run through the shell
--   { launch = "cmd" }   launch an app as a systemd scope
--   { shell = "name" }   trigger a HyprAzur Shell global shortcut (no process spawned;
--                        restarts the shell if it's down)
--   hl.dsp.* / function  passed through untouched
local function dispatcher_for(action)
  if type(action) == "string" then
    return hl.dsp.exec_cmd(action)
  end
  if type(action) == "table" and action.launch then
    return hl.dsp.exec_cmd(az.launch(action.launch))
  end
  if type(action) == "table" and action.shell then
    return shell_action(action.shell)
  end
  return action
end

local function copy(t)
  local out = {}
  for k, v in pairs(t or {}) do
    out[k] = v
  end
  return out
end

-- Bindings made from your own files (after the defaults) are listed in
-- System Settings > Shortcuts as "defined in bindings.lua".
function az.bind(keys, description, action, options)
  local opts = copy(options)
  opts.description = description
  local handle = hl.bind(keys, dispatcher_for(action), opts)
  if az._phase == "user" then
    table.insert(az.user_binds, { keys = keys, desc = description })
  end
  return handle
end

-- ---- Keybinding registry (System Settings > Shortcuts) ----------------------
-- Default bindings are declared with az.def(id, ...) so Settings can rebind or
-- disable them by id; the generated settings file calls az.keybinds_apply.
-- Fresh tables on every (re)load: helpers.lua re-runs each time.
az.keybinds = {}
az.keybind_order = {}
az.user_binds = {}
az._section = "General"
az._phase = "default"

function az.section(name)
  az._section = name
end

function az.def(id, keys, description, action, options)
  local entry = {
    id = id, keys = keys, default_keys = keys, desc = description, action = action,
    options = options, section = az._section, source = "default",
  }
  entry.handle = az.bind(keys, description, action, options)
  if not az.keybinds[id] then
    table.insert(az.keybind_order, id)
  end
  az.keybinds[id] = entry
  return entry.handle
end

-- Actions a custom shortcut (made in Settings) can run.
local function custom_action(spec)
  if type(spec) ~= "table" or spec.value == nil or spec.value == "" then
    return nil
  end
  if spec.type == "launch" then
    -- An app picked from the list is a desktop entry id; app2unit starts those directly.
    if spec.value:match("%.desktop$") then
      return "app2unit " .. az.quote(spec.value)
    end
    return { launch = spec.value }
  elseif spec.type == "exec" then
    return spec.value
  elseif spec.type == "shell" then
    return { shell = spec.value }
  elseif spec.type == "workspace" then
    return hl.dsp.focus({ workspace = tostring(spec.value) })
  end
end

local function unbind_entry(entry)
  if entry.handle then
    if not pcall(function() entry.handle:remove() end) then
      hl.unbind(entry.keys)
    end
    entry.handle = nil
  end
end

-- overrides: { [id] = { keys = "...", disabled = true, action = <az.bind action> } }
-- custom:    { { id, keys, desc, action = { type, value } } }
function az.keybinds_apply(overrides, custom)
  local changed = {}
  for id, o in pairs(overrides or {}) do
    local entry = az.keybinds[id]
    if entry then
      unbind_entry(entry)
      table.insert(changed, { entry, o })
    end
  end
  -- Bind after every old one is gone, so moved keys don't collide.
  for _, pair in ipairs(changed) do
    local entry, o = pair[1], pair[2]
    if o.action ~= nil then entry.action = o.action end
    if o.keys then entry.keys = o.keys end
    entry.disabled = o.disabled == true
    entry.source = "settings"
    if not entry.disabled then
      entry.handle = az.bind(entry.keys, entry.desc, entry.action, entry.options)
    end
  end
  for _, c in ipairs(custom or {}) do
    local action = custom_action(c.action)
    if action and c.keys and c.keys ~= "" then
      local entry = { id = c.id, keys = c.keys, default_keys = "", desc = c.desc or c.keys, section = "Custom",
                      source = "custom", spec = c.action }
      entry.handle = az.bind(c.keys, entry.desc, action)
      az.keybinds[c.id] = entry
      table.insert(az.keybind_order, c.id)
    end
  end
end

-- Minimal JSON for the dump below (strings, numbers, booleans, arrays, objects).
local function json(value)
  local t = type(value)
  if t == "string" then
    return '"' .. value:gsub('[%c"\\]', function(ch)
      return ({ ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\t"] = "\\t" })[ch] or string.format("\\u%04x", ch:byte())
    end) .. '"'
  elseif t == "number" or t == "boolean" then
    return tostring(value)
  elseif t == "table" then
    local parts = {}
    if #value > 0 or next(value) == nil then
      for _, v in ipairs(value) do table.insert(parts, json(v)) end
      return "[" .. table.concat(parts, ",") .. "]"
    end
    for k, v in pairs(value) do table.insert(parts, json(tostring(k)) .. ":" .. json(v)) end
    return "{" .. table.concat(parts, ",") .. "}"
  end
  return "null"
end

-- Write every binding Settings knows about to ~/.local/state/hyprazur/keybinds.json.
-- Called at the very end of the config (settings/late.lua), after your own files.
function az.dump_keybinds()
  if az.verifying then
    return
  end
  local list = {}
  for _, id in ipairs(az.keybind_order) do
    local e = az.keybinds[id]
    local opts = e.options or {}
    table.insert(list, {
      id = e.id, keys = e.keys, default_keys = e.default_keys, desc = e.desc, section = e.section,
      source = e.source, disabled = e.disabled == true, locked = opts.locked == true,
      repeating = opts.repeating == true, spec = e.spec,
    })
  end
  local path = os.getenv("HOME") .. "/.local/state/hyprazur/keybinds.json"
  local file = io.open(path .. ".tmp", "w")
  if not file then
    return
  end
  file:write(json({ bindings = list, user = az.user_binds }))
  file:close()
  os.rename(path .. ".tmp", path)
end

-- Replace a default binding from the user's bindings.lua.
function az.rebind(keys, description, action, options)
  hl.unbind(keys)
  return az.bind(keys, description, action, options)
end

-- Window rule shorthand: a string matches the window class.
function az.window(match, rules)
  local rule = copy(rules)
  rule.match = copy(rules.match)
  if type(match) == "string" then
    rule.match.class = match
  else
    for key, value in pairs(match) do
      rule.match[key] = value
    end
  end
  return hl.window_rule(rule)
end

-- Require a module only if it exists (theme files, optional user modules).
function az.require_optional(module)
  if package.searchpath(module, package.path) then
    return require(module)
  end
end

-- Load one of your own config files (~/.config/hypr/*.lua). An error in it is shown
-- on screen and skips just that file, so the rest of the config still loads.
function az.require_user(module)
  local ok, err = pcall(require, module)
  if not ok then
    local text = "Your " .. module:gsub("^hypr%.", "") .. ".lua has an error and was skipped: " .. tostring(err)
    hl.notification.create({ text = text, timeout = 20000 })
  end
  return ok
end

-- Size/position as a fraction of the monitor, for floating-window rules:
--   size = az.pct(60, 65)  ->  60% of monitor width, 65% of height
function az.pct(w, h)
  return { string.format("monitor_w*%.2f", w / 100), string.format("monitor_h*%.2f", h / 100) }
end

-- ---- Shortcut recorder ----------------------------------------------------------
-- System Settings records a new shortcut while Hyprland sits in an empty submap,
-- so combos like SUPER + T reach the Settings window instead of running. Hyprland
-- leaves the submap by itself after 15 s, or on SUPER + CTRL + ALT + ESCAPE.
hl.define_submap("hyprazur-keyrecord", function()
  hl.bind("SUPER + CTRL + ALT + ESCAPE", function() az.keyrecord_stop() end)
end)

function az.keyrecord_start()
  if AZ_KEYRECORD_TIMER then
    AZ_KEYRECORD_TIMER:set_enabled(false)
  end
  hl.dispatch(hl.dsp.submap("hyprazur-keyrecord"))
  AZ_KEYRECORD_TIMER = hl.timer(function() az.keyrecord_stop() end, { timeout = 15000, type = "oneshot" })
end

function az.keyrecord_stop()
  if AZ_KEYRECORD_TIMER then
    AZ_KEYRECORD_TIMER:set_enabled(false)
    AZ_KEYRECORD_TIMER = nil
  end
  if hl.get_current_submap() == "hyprazur-keyrecord" then
    hl.dispatch(hl.dsp.submap("reset"))
  end
end
