-- System tools and settings apps.

az.window("(nwg-look|qt6ct|hyprqt6engine|hyprland-share-picker|hyprland-dialog|hyprland-donate-screen)", { float = true, center = true })

-- btop launched as the activity monitor gets a roomy floating window.
az.window("hyprazur.btop", { float = true, center = true, size = az.pct(70, 75) })

-- Drop-down terminal shown on the scratchpad special workspace.
az.window("hyprazur.dropdown", { float = true, size = az.pct(70, 55), move = az.pct(15, 4), workspace = "special:dropdown silent" })

-- HyprAzur System Settings (a Quickshell window). Quickshell sets the title only
-- after the window maps, so match the class: the shell has no other toplevels.
az.window("^org\\.quickshell$", { float = true, center = true })
