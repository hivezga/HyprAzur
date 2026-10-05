-- Universal clipboard: SUPER+C/V/X/A work everywhere, including terminals
-- (which need CTRL+SHIFT). Key down/up are sent separately to avoid stuck keys.

local function send_once(mods, key)
  return function()
    hl.dispatch(hl.dsp.send_key_state({ mods = mods, key = key, state = "down" }))
    hl.timer(function()
      hl.dispatch(hl.dsp.send_key_state({ mods = mods, key = key, state = "up" }))
    end, { timeout = 50, type = "oneshot" })
  end
end

local function is_terminal()
  local window = hl.get_active_window()
  for _, tag in ipairs((window and window.tags) or {}) do
    if tag:gsub("%*$", "") == "terminal" then
      return true
    end
  end
  return false
end

local function universal(key)
  return function()
    if is_terminal() then
      send_once("CTRL SHIFT", key)()
    else
      send_once("CTRL", key)()
    end
  end
end

az.bind("SUPER + C", "Copy", universal("C"))
az.bind("SUPER + V", "Paste", universal("V"))
az.bind("SUPER + X", "Cut", send_once("CTRL", "X"))
az.bind("SUPER + A", "Select all", send_once("CTRL", "A"))
