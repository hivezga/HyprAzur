-- Layer rules: blur behind the HyprAzur Shell surfaces (namespaces set in QML).

hl.layer_rule({ match = { namespace = "^hyprazur-(bar|launcher|menu|panel|notifications|osd|cheatsheet)$" }, blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "^hyprazur-(launcher|menu|cheatsheet|power)$" }, dim_around = true })
hl.layer_rule({ match = { namespace = "^hyprazur-wallpaper$" }, no_anim = true })
hl.layer_rule({ match = { namespace = "^selection$" }, no_anim = true })
