# Migrations

Small, idempotent shell scripts that bring an existing install up to date when
HyprAzur changes something that `install.sh` would only set up fresh (renamed
files, retired services, new defaults in user stubs, …).

- Name them `NNNN-short-description.sh` (e.g. `0001-retire-hyprpaper.sh`); they run in order.
- `hyprazur update` (and `hyprazur migrate`) runs each one once per user and records it in
  `~/.local/state/hyprazur/migrations/`.
- A fresh `install.sh` marks every existing migration as done.
- Never require sudo here; system changes belong in `system/apply.sh`.
