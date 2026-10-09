-- HyprAzur — Hyprland entry point.
-- Defaults live in ~/.local/share/hyprazur/default/hypr (don't edit those).
-- Put your changes in the files required at the bottom; they load last and win.
-- Docs: https://wiki.hypr.land/Configuring/   Keys: SUPER + K

dofile(os.getenv("HOME") .. "/.local/share/hyprazur/default/hypr/bootstrap.lua")

-- Set to false (before the require below) to drop every HyprAzur keybinding.
-- hyprazur_default_bindings = false

require("default.hypr.hyprazur")

-- Each of your files loads on its own: a mistake in one is reported on screen and
-- skips only that file, not everything after it.
az.require_user("hypr.monitors")
az.require_user("hypr.input")
az.require_user("hypr.looknfeel")
az.require_user("hypr.bindings")
az.require_user("hypr.autostart")

-- Runtime toggles (SUPER+SHIFT+BACKSPACE gaps, ...). Keep this last.
az.require_optional("hyprazur.toggles")
