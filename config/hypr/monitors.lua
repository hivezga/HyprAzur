-- Monitors. Easiest: System Settings > Displays (SUPER + I), which arranges them,
-- sets refresh rates and VRR, and keeps workspaces on the right screen.
-- Once Settings manages your displays, its layout is used and the rules here are not.
-- List outputs and modes with: hyprctl monitors all
-- https://wiki.hypr.land/Configuring/Monitors/
--
-- Examples:
--   hl.monitor({ output = "DP-1", mode = "3440x1440@180", position = "0x0", scale = 1 })
--   hl.workspace_rule({ workspace = "6", monitor = "DP-3", default = true })

-- Anything plugged in: its best mode, placed automatically.
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "auto" })
