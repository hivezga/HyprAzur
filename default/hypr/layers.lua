-- Layer rules: blur behind the HyprAzur Shell surfaces (namespaces set in QML).
-- ignore_alpha: pixels at or below this opacity aren't blurred, so a fullscreen
-- overlay's translucent backdrop (alpha 0.4) stays sharp while its card (0.94) blurs.

hl.layer_rule({ match = { namespace = "^hyprazur-(bar|panel|notifications|osd)$" }, blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "^hyprazur-(launcher|cheatsheet|overview)$" }, blur = true, ignore_alpha = 0.5 })
hl.layer_rule({ match = { namespace = "^hyprazur-(wallpaper|corners)$" }, no_anim = true })
-- These animate themselves in QML (grow from the button, slide, fade out): a second,
-- slower Hyprland fade on top made them feel laggy.
hl.layer_rule({ match = { namespace = "^hyprazur-(panel|launcher|cheatsheet|overview|osd|notifications|lock-preview)$" }, no_anim = true })
hl.layer_rule({ match = { namespace = "^selection$" }, no_anim = true })

-- The island animates itself. Its glass is clear, and this is what blurs behind it.
hl.layer_rule({ match = { namespace = "^hyprazur-island$" }, blur = true, ignore_alpha = 0.3, no_anim = true })
