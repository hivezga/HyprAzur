-- Volume, media and brightness keys. The shell's OSD reacts to PipeWire
-- changes on its own, so these just change the values.

local opts = { locked = true, repeating = true }

az.bind("XF86AudioRaiseVolume", "Volume up", "wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+", opts)
az.bind("XF86AudioLowerVolume", "Volume down", "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-", opts)
az.bind("ALT + XF86AudioRaiseVolume", "Volume up (fine)", "wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 1%+", opts)
az.bind("ALT + XF86AudioLowerVolume", "Volume down (fine)", "wpctl set-volume @DEFAULT_AUDIO_SINK@ 1%-", opts)
az.bind("XF86AudioMute", "Mute", "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle", { locked = true })
az.bind("XF86AudioMicMute", "Mute microphone", "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle", { locked = true })

az.bind("XF86AudioPlay", "Play/pause", "playerctl play-pause", { locked = true })
az.bind("XF86AudioPause", "Play/pause", "playerctl play-pause", { locked = true })
az.bind("XF86AudioNext", "Next track", "playerctl next", { locked = true })
az.bind("XF86AudioPrev", "Previous track", "playerctl previous", { locked = true })

-- External monitors over DDC/CI (ddcutil); slow-ish, so it runs in the background.
az.bind("XF86MonBrightnessUp", "Brightness up", "hyprazur brightness +10", opts)
az.bind("XF86MonBrightnessDown", "Brightness down", "hyprazur brightness -10", opts)
