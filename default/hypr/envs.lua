-- Session environment.
-- The source of truth is ~/.config/uwsm/env (+ env-hyprland), which uwsm loads
-- before Hyprland starts and shares with every systemd user unit. When Hyprland
-- is started without uwsm (the plain "Hyprland" fallback session), those files
-- haven't been loaded, so read them here instead. They set HYPRAZUR_ENV=1.

-- After the fallback below runs, HYPRAZUR_ENV is in Hyprland's own environment
-- (which, unlike the Lua state, survives a reload), so a reload doesn't load the
-- files again (PATH would grow every time).
if HYPRAZUR_UNDER_UWSM == nil then
  HYPRAZUR_UNDER_UWSM = os.getenv("HYPRAZUR_ENV") ~= nil
end
az.under_uwsm = HYPRAZUR_UNDER_UWSM

local function load_env_file(path)
  local file = io.open(path, "r")
  if not file then
    return
  end
  for line in file:lines() do
    -- Only plain `export KEY=value` lines; anything fancier needs a real shell.
    local key, value = line:match("^%s*export%s+([%w_]+)=(.*)$")
    if key then
      local single_quoted = value:match("^'.*'$") ~= nil
      value = value:gsub("^\"(.*)\"$", "%1"):gsub("^'(.*)'$", "%1")
      if not single_quoted then
        -- Expand $VAR and ${VAR} like sh would (earlier lines are visible via hl.env).
        value = value:gsub("%${([%w_]+)}", function(name) return os.getenv(name) or "" end)
        value = value:gsub("%$([%w_]+)", function(name) return os.getenv(name) or "" end)
      end
      hl.env(key, value)
    else
      -- `. /path/to/file` includes another env file (our defaults), optionally
      -- guarded as `[ -r "file" ] && . "file"`.
      local include = line:match("^%s*%.%s+\"?([^\"]+)\"?%s*$")
        or line:match("^%s*%[%s+%-r%s+.-%]%s*&&%s*%.%s+\"?([^\"]+)\"?%s*$")
      if include then
        load_env_file((include:gsub("%$HOME", os.getenv("HOME")):gsub("%${HOME}", os.getenv("HOME"))))
      end
    end
  end
  file:close()
end

-- Load once per session (see above): re-running would prepend $HOME/.local/bin to PATH again.
if not az.under_uwsm and not HYPRAZUR_ENV_LOADED then
  local config = os.getenv("HOME") .. "/.config/uwsm/"
  load_env_file(config .. "env")
  load_env_file(config .. "env-hyprland")
  HYPRAZUR_ENV_LOADED = true
end
