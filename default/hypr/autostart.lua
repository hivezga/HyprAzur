-- Session startup.
-- Under uwsm, long-running helpers are systemd user units started by
-- graphical-session.target (enabled by install.sh): hyprazur-shell, hyprpolkitagent,
-- hypridle, hyprpaper, hyprsunset, cliphist. Without uwsm, start them ourselves.

hl.on("hyprland.start", function()
  if not az.under_uwsm then
    hl.exec_cmd("hyprazur session fallback")
  end
  hl.exec_cmd(az.launch("udiskie --automount --no-tray"))
  hl.exec_cmd("hyprazur welcome")
end)
