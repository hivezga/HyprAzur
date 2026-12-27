-- Volume, media and brightness keys. The shell's OSD reacts to PipeWire
-- changes on its own, so these just change the values.

az.section("Media & volume")
local opts = { locked = true, repeating = true }

-- Volume can go above 100% when System Settings > Sound allows it.
local limit = string.format("%.2f", ((az.settings.sound or {}).maxVolume or 100) / 100)
az.def("media.volume-up", "XF86AudioRaiseVolume", "Volume up", "wpctl set-volume -l " .. limit .. " @DEFAULT_AUDIO_SINK@ 5%+", opts)
az.def("media.volume-down", "XF86AudioLowerVolume", "Volume down", "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-", opts)
az.def("media.volume-up-fine", "ALT + XF86AudioRaiseVolume", "Volume up (fine)", "wpctl set-volume -l " .. limit .. " @DEFAULT_AUDIO_SINK@ 1%+", opts)
az.def("media.volume-down-fine", "ALT + XF86AudioLowerVolume", "Volume down (fine)", "wpctl set-volume @DEFAULT_AUDIO_SINK@ 1%-", opts)
az.def("media.mute", "XF86AudioMute", "Mute", "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle", { locked = true })
az.def("media.mic-mute", "XF86AudioMicMute", "Mute microphone", "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle", { locked = true })
az.def("media.mute-window", "SUPER + ALT + M", "Mute the focused window", "hyprazur toggle mute-window")

az.def("media.play", "XF86AudioPlay", "Play/pause", "playerctl play-pause", { locked = true })
az.def("media.pause", "XF86AudioPause", "Play/pause", "playerctl play-pause", { locked = true })
az.def("media.next", "XF86AudioNext", "Next track", "playerctl next", { locked = true })
az.def("media.previous", "XF86AudioPrev", "Previous track", "playerctl previous", { locked = true })

-- A laptop's own screen (brightnessctl) and external monitors over DDC/CI (ddcutil, slow-ish).
az.def("media.brightness-up", "XF86MonBrightnessUp", "Brightness up", "hyprazur brightness +10", opts)
az.def("media.brightness-down", "XF86MonBrightnessDown", "Brightness down", "hyprazur brightness -10", opts)
