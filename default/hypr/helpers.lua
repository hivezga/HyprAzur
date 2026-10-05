-- Shared helpers for HyprAzur's Hyprland config (global `az`).
-- Every binding carries a description so the SUPER+K cheatsheet can list it.

az = az or {}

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

-- Resolve the action forms accepted by az.bind:
--   "command"            run through the shell
--   { launch = "cmd" }   launch an app as a systemd scope
--   { shell = "name" }   trigger a HyprAzur Shell global shortcut (no process spawned)
--   hl.dsp.* / function  passed through untouched
local function dispatcher_for(action)
  if type(action) == "string" then
    return hl.dsp.exec_cmd(action)
  end
  if type(action) == "table" and action.launch then
    return hl.dsp.exec_cmd(az.launch(action.launch))
  end
  if type(action) == "table" and action.shell then
    return hl.dsp.global("hyprazur:" .. action.shell)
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

function az.bind(keys, description, action, options)
  local opts = copy(options)
  opts.description = description
  return hl.bind(keys, dispatcher_for(action), opts)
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

-- Size/position as a fraction of the monitor, for floating-window rules:
--   size = az.pct(60, 65)  ->  60% of monitor width, 65% of height
function az.pct(w, h)
  return { string.format("monitor_w*%.2f", w / 100), string.format("monitor_h*%.2f", h / 100) }
end
