-- Monitors. List outputs and modes with: hyprctl monitors all
-- https://wiki.hypr.land/Configuring/Monitors/

-- Main: Xiaomi 34" ultrawide.
hl.monitor({ output = "DP-1", mode = "3440x1440@180", position = "0x0", scale = 1 })
-- Right: LG UltraGear 27".
hl.monitor({ output = "DP-3", mode = "2560x1440@165", position = "3440x0", scale = 1 })
-- Anything else that gets plugged in.
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "auto" })

-- Workspaces 1-5 live on the main monitor, 6-10 on the right one.
for ws = 1, 10 do
  hl.workspace_rule({ workspace = tostring(ws), monitor = ws <= 5 and "DP-1" or "DP-3", default = (ws == 1 or ws == 6), persistent = ws <= 5 or ws == 6 })
end

-- Variable refresh rate only for fullscreen games/video (avoids desktop flicker
-- on NVIDIA). If a game doesn't get VRR, try 2 (any fullscreen app).
hl.config({ misc = { vrr = 3 } })
