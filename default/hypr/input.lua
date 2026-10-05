-- Keyboard, mouse, and input-related behaviour.
-- https://wiki.hypr.land/Configuring/Basics/Variables/#input

hl.config({
  input = {
    kb_layout = "us",
    kb_variant = "",
    kb_options = "compose:caps",
    numlock_by_default = true,
    repeat_rate = 40,
    repeat_delay = 250,

    follow_mouse = 1,
    sensitivity = 0,
    -- Raw 1:1 mouse movement; gaming mice already have the DPI you chose.
    accel_profile = "flat",

    touchpad = {
      natural_scroll = false,
      clickfinger_behavior = true,
      scroll_factor = 0.4,
    },
  },
})

-- Faster wheel scrolling in terminals.
az.window({ tag = "terminal" }, { scroll_mouse = 1.5, scroll_touchpad = 1.5 })
