-- Android apps (Waydroid). Its screen size is fixed by
-- props (System Settings keys android.width/height; lib/android.py sets them), and its
-- window gets the same size here, so the picture isn't scaled and bots see exactly the
-- resolution they expect.

local android = az.settings.android or {}
local size = { android.width or 1280, android.height or 720 }

-- Full UI window ("Waydroid") and single apps in multi-window mode ("waydroid.<package>").
az.window({ class = "^([Ww]aydroid(\\..+)?)$" }, {
  float = true,
  center = true,
  size = size,
  -- Keep drawing frames on another workspace: otherwise Android stalls, and so does
  -- anything automating the game (screenshots stop changing).
  render_unfocused = true,
})
