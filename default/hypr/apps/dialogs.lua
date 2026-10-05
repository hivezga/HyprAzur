-- Floating, centered dialogs and pickers.

local float_center = { float = true, center = true }

-- XDG portal file pickers and generic Open/Save dialogs.
az.window("(xdg-desktop-portal-gtk|org.freedesktop.impl.portal.desktop.kde)", { float = true, center = true, size = az.pct(60, 65) })
az.window({ title = "^(Open File|Open Folder|Save As|Save File|Select a File|Choose Files|File Upload)(.*)$" }, { float = true, center = true, size = az.pct(60, 65) })

-- Polkit, keyring and auth prompts always on top and focused.
az.window("(hyprpolkitagent|org.hyprland.polkitagent|gcr-prompter|org.gnome.Seahorse)", { float = true, center = true, pin = true, stay_focused = true })

-- Small utility windows.
az.window("(org.gnome.FileRoller|file-roller|org.gnome.NautilusPreviewer|nm-connection-editor|blueman-manager|org.pulseaudio.pavucontrol|com.saivert.pwvucontrol)", float_center)
az.window({ class = "org.gnome.Nautilus", title = "^(Properties|.*Properties)$" }, float_center)
