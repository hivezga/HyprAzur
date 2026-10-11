-- Android apps (Waydroid, and the emulator below). Waydroid's screen size is fixed by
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

-- Android Studio's emulator (`hyprazur android launch`): the game screen ("Android
-- Emulator - <avd>:<port>") and its side toolbar ("Emulator") share the class. Its
-- screen size comes from the AVD (same settings keys), not the window, so no size here:
-- forcing one only stretches the picture. Floating keeps the toolbar beside the screen.
az.window({ class = "^(Emulator)$" }, {
  float = true,
  render_unfocused = true,
})
az.window({ class = "^(Emulator)$", title = "^(Android Emulator - .+)$" }, { center = true })
