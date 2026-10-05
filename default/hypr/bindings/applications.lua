-- Applications (SUPER + SHIFT = apps).

az.bind("SUPER + RETURN", "Terminal", { launch = "kitty" })
az.bind("SUPER + SHIFT + RETURN", "Browser", "hyprazur launch browser")
az.bind("SUPER + SHIFT + B", "Browser", "hyprazur launch browser")
az.bind("SUPER + SHIFT + ALT + B", "Browser (private)", "hyprazur launch browser --private")
az.bind("SUPER + SHIFT + F", "File manager", { launch = "nautilus --new-window" })
az.bind("SUPER + SHIFT + N", "Editor", "hyprazur launch editor")
az.bind("SUPER + SHIFT + T", "Activity monitor (btop)", { launch = "kitty --class hyprazur.btop -e btop" })
az.bind("SUPER + grave", "Drop-down terminal", "hyprazur dropdown")
