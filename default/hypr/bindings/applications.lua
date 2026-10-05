-- Applications (SUPER + SHIFT = apps).

az.section("Apps")
az.def("app.terminal", "SUPER + RETURN", "Terminal", "hyprazur term")
az.def("app.browser", "SUPER + SHIFT + RETURN", "Browser", "hyprazur launch browser")
az.def("app.browser-alt", "SUPER + SHIFT + B", "Browser", "hyprazur launch browser")
az.def("app.browser-private", "SUPER + SHIFT + ALT + B", "Browser (private)", "hyprazur launch browser --private")
az.def("app.files", "SUPER + SHIFT + F", "File manager", { launch = "nautilus --new-window" })
az.def("app.editor", "SUPER + SHIFT + N", "Editor", "hyprazur launch editor")
az.def("app.btop", "SUPER + SHIFT + T", "Activity monitor (btop)", "hyprazur term --class hyprazur.btop -- btop")
az.def("app.dropdown", "SUPER + grave", "Drop-down terminal", "hyprazur dropdown")
