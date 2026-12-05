-- Look & feel. Colors are placeholders: the active theme overrides them
-- (~/.local/state/hyprazur/current/theme/hyprland.lua).
-- https://wiki.hypr.land/Configuring/Basics/Variables/

hl.config({
  general = {
    gaps_in = 5,
    gaps_out = 12,
    border_size = 2,
    col = {
      active_border = "rgb(7fbbb3)",
      inactive_border = "rgba(47525899)",
    },
    resize_on_border = true,
    extend_border_grab_area = 12,
    layout = "dwindle",
  },

  decoration = {
    rounding = 10,
    rounding_power = 2.5,
    active_opacity = 1.0,
    inactive_opacity = 1.0,
    dim_special = 0.25,
    shadow = {
      enabled = true,
      range = 18,
      render_power = 3,
      color = 0x66101418,
    },
    blur = {
      enabled = true,
      size = 6,
      passes = 3,
      vibrancy = 0.18,
      noise = 0.015,
      popups = true,
      new_optimizations = true,
    },
  },

  group = {
    groupbar = {
      font_family = "JetBrainsMono Nerd Font",
      font_size = 11,
      height = 20,
      indicator_height = 2,
      gradients = false,
      rounding = 6,
    },
  },

  animations = {
    enabled = true,
  },

  dwindle = {
    preserve_split = true,
    force_split = 2,
  },

  master = {
    new_status = "master",
  },

  misc = {
    disable_hyprland_logo = true,
    disable_splash_rendering = true,
    focus_on_activate = true,
    on_focus_under_fullscreen = 1,
    -- A restarted shell may re-acquire the session lock if the lock client died.
    allow_session_lock_restore = true,
    key_press_enables_dpms = true,
    mouse_move_enables_dpms = true,
    -- Variable refresh rate only for fullscreen games and video (no desktop flicker on
    -- NVIDIA). System Settings > Displays changes it; 2 = any fullscreen app.
    vrr = 3,
  },

  cursor = {
    hide_on_key_press = true,
    -- Below most monitors' VRR floor (~48 Hz) the cursor would make fullscreen VRR stutter.
    min_refresh_rate = 48,
  },

  binds = {
    hide_special_on_workspace_change = true,
  },

  xwayland = {
    force_zero_scaling = true,
  },

  ecosystem = {
    no_update_news = true,
    no_donation_nag = true,
  },
})

-- Motion: one language with the shell (default/motion.json, checked by core/src/generate.rs tests):
-- azEase for everyday moves and fades, azArrive for arrivals (a small bounce), azExit
-- for leaving. Windows and workspaces use springs in the default "springy" style.
hl.curve("azEase", { type = "bezier", points = { { 0.33, 1 }, { 0.68, 1 } } })
hl.curve("azArrive", { type = "bezier", points = { { 0.34, 1.32 }, { 0.64, 1 } } })
hl.curve("azExit", { type = "bezier", points = { { 0.32, 0 }, { 0.67, 0 } } })
hl.curve("azSpring", { type = "spring", mass = 1, stiffness = 220, dampening = 22 })
hl.curve("azSpringSoft", { type = "spring", mass = 1, stiffness = 170, dampening = 21 })

hl.animation({ leaf = "global", enabled = true, speed = 10, bezier = "default" })
hl.animation({ leaf = "border", enabled = true, speed = 5.4, bezier = "azEase" })
hl.animation({ leaf = "windows", enabled = true, speed = 4.8, spring = "azSpring" })
hl.animation({ leaf = "windowsIn", enabled = true, speed = 4.2, spring = "azSpring", style = "popin 88%" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 1.5, bezier = "azExit", style = "popin 88%" })
hl.animation({ leaf = "fadeIn", enabled = true, speed = 1.7, bezier = "azEase" })
hl.animation({ leaf = "fadeOut", enabled = true, speed = 1.5, bezier = "azEase" })
hl.animation({ leaf = "fade", enabled = true, speed = 3, bezier = "azEase" })
hl.animation({ leaf = "layers", enabled = true, speed = 3.8, bezier = "azEase" })
hl.animation({ leaf = "layersIn", enabled = true, speed = 4, bezier = "azEase", style = "fade" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 1.5, bezier = "azExit", style = "fade" })
hl.animation({ leaf = "fadeLayersIn", enabled = true, speed = 1.8, bezier = "azEase" })
hl.animation({ leaf = "fadeLayersOut", enabled = true, speed = 1.4, bezier = "azEase" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 4.2, spring = "azSpringSoft", style = "slide" })
hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 4, spring = "azSpringSoft", style = "slidevert" })
hl.animation({ leaf = "zoomFactor", enabled = true, speed = 7, bezier = "azEase" })
