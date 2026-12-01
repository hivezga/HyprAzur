-- Your look & feel overrides (gaps, rounding, blur, animations).
-- Theme colors come from `hyprazur theme set <name>`.

-- hl.config({ general = { gaps_in = 3, gaps_out = 6 } })
-- hl.config({ decoration = { rounding = 0 } })

-- Native Wayland Proton games (Cities: Skylines II) flicker with direct scanout on NVIDIA.
hl.config({ render = { direct_scanout = 0 } })
