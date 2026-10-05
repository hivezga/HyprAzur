-- Picture-in-picture, viewers and capture tools.

-- Browser picture-in-picture: small, pinned, bottom-right, keeps aspect ratio.
az.window({ title = "^(Picture.in.[Pp]icture)$" }, {
  float = true,
  pin = true,
  keep_aspect_ratio = true,
  size = az.pct(28, 28),
  move = az.pct(71, 69),
  opacity = "1 1",
})

-- Image/video viewers open floating and centered.
az.window("(imv|mpv)", { float = true, center = true, size = az.pct(70, 75) })

-- Screenshot annotation (satty) floats over the desktop.
az.window("com.gabm.satty", { float = true, center = true, size = az.pct(75, 80) })
