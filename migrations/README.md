# Migrations

Small, idempotent shell scripts that bring an existing install up to date when
HyprAzur changes something that `install.sh` would only set up fresh (renamed
files, retired services, new defaults in user stubs, …).

- Name them `NNNN-short-description.sh` (e.g. `0001-retire-hyprpaper.sh`); they run in order.
- `hyprazur update` (and `hyprazur migrate`) runs each one once per user and records it in
  `~/.local/state/hyprazur/migrations/`.
- A fresh `install.sh` marks every existing migration as done.
- Never require sudo here; system changes belong in `system/apply.sh`.
- A failing migration stops the ones after it (they run again next time), so tolerate what an
  update over SSH or a TTY lacks: `systemctl --user ...` needs a session bus, so add `|| true`.
- Numbers are never reused. Gaps (0010, 0012–0015) are migrations that were deleted with the
  feature they served (Android, 2026-12-02); done-markers are per file name, so that's harmless.
- `tests/migrations/run.sh` runs each one twice in a throwaway home: it must succeed and the second
  run must change nothing.
