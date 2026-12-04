# Moving HyprAzur to Rust: evaluation and plan

Surveyed 2026-12-03 at commit `0919544`.

## Verdict

**Don't rewrite the project in Rust.** About 80% of the code is written in languages that the host programs themselves load: QML for Quickshell and SDDM, Lua for Hyprland, and the Plymouth script language. Rust can't replace any of that. Most of the rest is bash that glues external tools together, and bash is already the right tool for that job.

**Rust only fits the Python backend** (`lib/*.py`, about 3.4k lines). A port there is reasonable but optional. It would get a typed settings schema, a single binary, and a safer apply/revert path. It would cost a build toolchain in the install and update path, slower iteration, and the loss of the "edit it and it's live" hackability that ricers expect.

If you go ahead, migrate one module at a time behind the existing CLI contract (strangler pattern). Port `theme.py` first, port `settings.py` last, and leave everything else alone.

**Re-evaluated 2026-12-04 for the long term** (see "Long-term re-evaluation" below): the verdict on QML, Lua and the installer is unchanged. The backend verdict moves from "optional" to "worth it if other people will install HyprAzur, not worth it if it stays a personal setup". The target also grows: over a longer horizon the Rust binary should take over the JSON and state handling inside `bin/hyprazur`, not only `lib/*.py`.

## What's in the repo

| Language | Lines | Where |
|---|---:|---|
| QML | 15,811 | `shell/` (149 files), `system/sddm/` |
| Python | 3,394 (+~470 tests) | `lib/`, `system/*.py` |
| Bash | 2,077 | `bin/hyprazur`, `install.sh`, `system/apply.sh`, `migrations/` |
| Lua | 1,198 | `default/hypr/` |
| Data | — | `themes/*/colors.toml`, `default/themed/*.tpl`, `config/` stubs, packages |

The Python code uses only the standard library and has no third-party dependencies. A Python process starts in about 57 ms. The shell only calls the backend on debounced settings patches and on page loads, so startup time doesn't cause any visible lag today.

## Module by module

### 1. `shell/`: Quickshell desktop (QML, 15.8k lines). **Keep.**
- Quickshell provides the shell's foundations: layer-shell windows, PipeWire, MPRIS, the notification server, the tray, Hyprland IPC, PAM and `ext-session-lock` for the lock screen, and hot reload. `Stats.qml` already reads `/proc` and sysfs through `FileView` instead of starting processes, so it is already efficient.
- A Rust replacement would need gtk4-rs with gtk4-layer-shell, or iced/libcosmic. Either way, every one of those services would have to be rebuilt, along with roughly 28 settings pages and all the panels. That is months of work, and the end result would look the same.
- If a specific service ever needs native code, use **cxx-qt** to expose a Rust QObject to QML. Nothing needs that today.

### 2. `default/hypr/*.lua`: Hyprland config (1.2k lines). **Must stay Lua.**
Hyprland runs this code itself. The Lua that `settings.py` generates stays generated Lua, whichever language generates it.

### 3. `themes/`, `default/themed/*.tpl`, `config/`, `packages/`: data. **Unchanged.**
Rust can read the same TOML and templates. The file formats are the stable contract.

### 4. `lib/theme.py`: palettes, color math, template render, from-image (388 lines). **Port first.**
- This module is pure functions with clear inputs and outputs: TOML in, rendered files out. `toml`, `serde` and a small color module cover it.
- The `image` crate could replace the `magick` calls in `from_image` and `make_preview`, which would drop ImageMagick as a runtime dependency.
- `system/render-system.py` imports `load_palette`, so system rendering is the second user of this code.
- Effort: 1–2 days, including porting its tests.

### 5. `lib/hardware.py`: sysfs/PCI detection and the gaming/hardware plan (429 lines). **Port second.**
- Reading sysfs and building a plan maps well onto Rust structs. The hardware plan JSON that drives the Gaming and Hardware pages becomes a typed `serde` struct.
- The payoff is small, since the code works and changes rarely. Effort: about 1 day.

### 6. `lib/webapps.py`: `.desktop` web apps and favicon download (245 lines). **Optional.**
- Downloading favicons in Rust needs an HTTP and TLS crate (`ureq` + rustls), which adds dependency weight for a minor feature. Starting `curl` with `Command` is fine.
- Effort: about 1 day. Low value.

### 7. `lib/settings.py`: the settings engine (2.1k lines, 36 tests). **The real candidate, ported last.**
- It covers schema load and validation, flatten/unflatten, cross-key constraints, about 12 config generators (Hyprland Lua, hypridle, hyprlock, hyprsunset, kitty, fish, env, WirePlumber, EQ…), the Hyprland socket client, the `fcntl` lock, backup, the revert timer, the Applier, and about 30 subcommands.
- **Rust helps here:**
  - A typed schema catches bad keys and values at compile time.
  - `Applier` and the revert/confirm path are where a mistake can break someone's session. Exhaustive `match` and `Result` make that code harder to get wrong.
  - It replaces the hand-rolled Hyprland socket code (`std::os::unix::net`).
- **Rust hurts here:** most of this file builds strings for other config formats, and that is where the project changes most often. Every new setting would mean a recompile.
- Effort: 1.5–3 weeks to reach parity, mainly because of the generators and the edge cases the tests encode.

### 8. `bin/hyprazur`: the CLI (bash, 1.2k lines). **Keep bash. Change its backend calls.**
- About 90% of it runs other programs: `hyprctl`, `notify-send`, `app2unit`, grim/slurp, the recorder, `systemctl`, `qs ipc`. In Rust, each of those becomes a `Command::new` chain, which is longer to write and gains nothing.
- The only change it needs is to replace `python3 "$HYPRAZUR_PATH/lib/…"` (33 call sites) with the Rust binary, one module at a time.
- If clap's help and completion ever matter, a later option is to turn the entry point into Rust that keeps running the bash helpers. It isn't worth doing now.

### 9. `install.sh`, `system/apply.sh`, `migrations/`: bootstrap and root steps. **Must stay bash.**
- These run before anything has been built, and some run under sudo. A compiled binary can't be the thing that installs its own toolchain.
- Migrations that call `hyprazur settings …` keep working as long as the CLI contract doesn't change.

### 10. `system/limine-theme.py`, `system/render-system.py` (small, run as root). **Port along with theme.**
These become `hyprazur-core system render` and `hyprazur-core system limine` once the theme code is in Rust, so only one copy of the palette logic remains.

### 11. `system/sddm/Main.qml`, Plymouth script. **Must stay.**
SDDM and Plymouth require these formats.

## Costs that apply to any Rust port

1. **Distribution and updates (the biggest decision).** Right now `hyprazur update` swaps in a git checkout and the code runs immediately. A Rust binary needs one of these:
   - (a) `cargo build --release` during install and update. Rust is in the CachyOS repos, but it adds a ~1 GB toolchain and a ~1–2 minute build to every update. A failed build also needs the same rollback that the swap already has.
   - (b) Prebuilt binaries from GitHub Releases, which means CI, signing, and a check that the binary version matches the checkout.
   - (c) A PKGBUILD/AUR package for the binary. This is the cleanest fit for Arch, but it makes HyprAzur a two-part install.
2. **Hackability.** Today users can edit `lib/settings.py` and the change takes effect. Most of the rices you benchmark against (ML4W, end-4, HyDE) are script-based for the same reason.
3. **Iteration speed.** `settings.py` changes in most feature commits. Compile times and Rust's verbosity slow that loop down.
4. **Rewrite risk.** About 50 Python tests and a lot of behavior that only lives in the code (quoting, Hyprland quirks, migrations) all have to be reproduced exactly.

## Plan, if you go ahead

**Phase 0: lock in the contract (1–2 days, worth doing even without Rust)**
- Write down every `hyprazur settings|theme|hardware|webapps` subcommand along with its JSON input and output, since this is what QML and bash depend on.
- Add golden tests that run a subcommand on fixture inputs and snapshot its stdout and the files it generates. The Rust version later has to pass the same snapshots.
- Choose a distribution option (a, b or c above).

**Phase 1: scaffold (1 day)**
- Create a `core/` Cargo workspace with one `hyprazur-core` binary and one subcommand per module, using clap and serde. Add `cargo build` to `install.sh` and the update path, with rollback if the build fails.
- Make `bin/hyprazur` call the Rust binary when it exists and a module flag is enabled, and fall back to Python otherwise.

**Phase 2: theme + system renderers (2–3 days)**
- Port `theme.py`, `render-system.py` and `limine-theme.py`, replacing `magick` with the `image` crate. Delete the Python files once the golden tests pass and you've used it daily for a week.

**Phase 3: hardware (1 day), then webapps if you want it (1 day)**

**Phase 4: settings (1.5–3 weeks)**
- Do the read side first: schema, validate, `get`, `effective`, `check`. Then the generators, one config format at a time, each compared against the Python output. Do `patch`, `Applier`, revert/confirm and locking last.
- Before deleting Python, run both implementations side by side, compare the files they generate, and log any difference.

**Phase 5: clean up**
- Remove `python3` from the core packages if nothing else needs it, update the README architecture section, and add a migration that removes the stale `lib/`.

**Total:** about 4–6 weeks part-time to replace all the Python. The shell, configs, CLI and installer stay as they are.

## Long-term re-evaluation (2026-12-04)

The first pass asked "what does a port cost and return now?". This pass asks what the backend looks like in one to two years under each choice.

### What the history shows

- **The backend is three languages, not two.** `bin/hyprazur` contains 11 inline `python3 -c` snippets that parse JSON from `hyprctl`, `pactl`, `faillock` and the settings file. Bash can't do that work, so it borrows Python a line at a time. Those snippets have no tests and no shared code.
- **`settings.py` is the hub of feature work.** 20 of the 79 commits touch it, and it has grown with every settings phase into one 2,092-line file. The two most recent settings commits ("a value that can't be applied is refused, not saved", "a malformed display gets one clear error") fix validation gaps, which is the class of bug a typed schema prevents.
- **The scope is still moving.** 18 of the 79 commits built Android support, about 2,600 lines of Python, and all of it was removed on 2026-12-02. Python made that experiment cheap to write and cheap to delete. The same experiment in Rust would have cost more both ways.
- **Nothing is slow.** The shell reads `/proc` directly, backend calls are debounced, and Python starts in 57 ms. No long-term performance problem is building up.

### Gains that grow over time

| Gain | Who it helps | Needs Rust? |
|---|---|---|
| One typed settings schema, so a new setting can't be half-wired (validated, generated, applied, migrated) | You, on every settings feature | No. Typed Python (dataclasses + a strict type checker) gets most of it. Rust enforces it at compile time. |
| One backend language instead of bash + inline Python + Python | You, on every CLI change | No. Moving the 11 snippets into `lib/` fixes it in Python too. |
| A single binary with no interpreter, so a Python upgrade on a rolling distro can't break a user's session | Other users | Yes |
| A proper package (PKGBUILD) with versioned releases | Other users | No, but a Rust binary forces it, and it is needed anyway once people install this |
| Hardware detection that fails loudly on machines you don't own (`hardware.py` has only been run on one PC) | Other users | Partly. Typed parsing helps; real coverage needs test fixtures from other machines either way. |
| Fewer `sh -c` strings (21 in QML) and less string-built shell, in line with the project's security goals | Everyone | No, but typed subcommands in one binary are the natural place to move them |
| Compiler as a reviewer: fewer review rounds spent on type and missing-case bugs | You, given the AI-assisted workflow | Yes. It does not help with process-lifecycle bugs, which were the hard part of the Android work. |
| A Rust systems component in a public portfolio project | You | Yes |

### Costs that also grow over time

- **Feature speed.** HyprAzur trails end-4 on shell polish, and that work is all QML. Every week on a backend port is a week not spent on the part users see.
- **Experiments get more expensive.** The Android episode shows the project still tries and discards large features.
- **Two-step updates forever.** Every update builds or downloads a binary and must roll back if that fails.
- **Fewer people can tinker.** Rice users edit scripts. Fewer will edit and rebuild Rust.

### How the two paths compare

| | Stay Python, tidy it | Rust core |
|---|---|---|
| Up-front cost | About 1 week | 4–6 weeks part-time, plus packaging |
| Settings bugs caught before runtime | Most, with a strict type checker in CI | Nearly all |
| Backend languages | 2 (bash, Python) | 2 (bash, Rust) |
| Runtime dependency | `python3` (present on almost every Arch install) | None |
| Install and update | Unchanged | Needs a build or a package |
| Cost of a thrown-away experiment | Low | Higher |
| Portfolio value | Some | More |

Typed, tidied Python gets roughly two thirds of the maintainability gain for about a fifth of the cost. Rust's own gains are the single binary, compile-time checks, and the portfolio signal. Those matter mainly once strangers install the project.

### Revised target, if Rust is chosen

The earlier plan kept all of `bin/hyprazur` in bash. Over the long term that leaves the inline-Python problem in place, so the target changes:

- **One `hyprazur` binary** owns settings, theme, hardware, web apps, and every subcommand that parses JSON or keeps state (`toggle`, `keys`, `lockout_status`, `update_review`, the capture geometry lookups).
- **Bash keeps** only what is pure tool launching (`term`, `launch`, `capture` pipelines) plus `install.sh`, `system/apply.sh` and the migrations. The binary can run these helpers itself.
- **QML, Lua, SDDM and Plymouth** are unchanged, as before.
- **Distribution** is a PKGBUILD from the start. It is the only option that also serves other users.

## Decision (2026-12-04)

**Go with the Rust core and remove Python entirely.** The owner would rather not maintain Python, and that is a valid reason on its own: the port's gains are about maintainability, and a language you dislike is a maintenance cost. This replaces the "tidy Python first" step, which would now be wasted work.

Order of work:

1. **Golden tests for the CLI contract.** Snapshot what every `settings`, `theme`, `hardware` and `webapps` subcommand prints and generates, using the current Python as the reference. Write the test runner in bash or Rust, not Python, so it survives the port.
2. **Scaffold** a `core/` Cargo workspace with one `hyprazur-core` binary. `bin/hyprazur` uses it per module and falls back to Python until that module passes its snapshots.
3. **Theme and the system renderers** (`theme.py`, `render-system.py`, `limine-theme.py`).
4. **The 11 inline `python3 -c` snippets** in `bin/hyprazur`, as typed subcommands.
5. **Hardware, then web apps.**
6. **Settings**, read side first, then generators one format at a time, then patch/apply/revert. Run both implementations side by side before deleting the Python.
7. **Remove Python:** delete `lib/*.py` and the Python tests, drop `python3` from the package lists, add a migration that removes the stale `lib/` from installed copies.

Still to decide before step 2: how the binary reaches an installed system (build with `cargo` during install and update, or a PKGBUILD). Building during install is the simpler start and can become a PKGBUILD later.

The earlier caution still applies to step 6: the settings port goes faster and safer if no large settings feature lands while it is in progress.

## Progress

| Step | State |
|---|---|
| 1. Golden tests | Done 2026-12-04: `tests/golden/run.sh`, 18 cases. |
| 2. Scaffold | Done 2026-12-04: `core/` (`hyprazur-core`). `bin/hyprazur` calls it through `backend <module>` and falls back to `lib/<module>.py` when the binary is missing or answers 3 (module not ported). |
| 3. Theme | Ported 2026-12-04 (`core/src/theme.rs`); `bin/hyprazur` uses it. `lib/theme.py` stays until `system/render-system.py` is ported and the Rust version has had a week of daily use. |
| 4. Inline `python3 -c` snippets | Done 2026-12-04. The 8 that only picked a value out of JSON are `jq` one-liners in `bin/hyprazur` (`jq` is in `packages/desktop.txt`). The 3 with real logic (`keys`, `lockout-status`, `toggle mute-window`) are `core/src/tools.rs`, with the old code moved unchanged to `lib/tools.py` as the fallback. Golden cases cover all three. |
| 5. Hardware | Ported 2026-12-04 (`core/src/hardware.rs`); `hyprazur hardware detect` and `plan` use it. `lib/hardware.py` stays because `lib/settings.py` imports it for `hardware apply`. |
| 5b. Web apps | Ported 2026-12-04 (`core/src/webapps.rs`); `hyprazur webapp` uses it. Icons are fetched with `curl` (limited to http/https, also after redirects) instead of a Rust HTTP library, which keeps the build small. |
| 6. Settings | Ported: every `settings` command runs in the core (`settings.rs` reading, `generate.rs` the 13 generated files, `apply.rs` patch/apply/revert/confirm, `pages.rs` the Settings pages' data: xkb, hypr-options, displays-import, default apps, software, updates, packages, qt-check, games, account, about, import-legacy). The core no longer answers exit 3 for settings. Compared with Python: golden cases, a 55-command change scenario and a 48-command pages scenario in homes of stand-in programs (same output and files), and every read-only command on this machine's real data. Not yet run against a live Hyprland socket for applying (cursor, reload, config errors). `lib/settings.py` stays until the QML shell and the migrations call the core instead of it. |
| 6b. System scripts | Ported: `hyprazur-core system render / limine-theme / assets / status` (`core/src/system.rs`) replace `system/render-system.py`, `system/limine-theme.py`, `system/assets/build.py` and the inline Python in `system/apply.sh`, which now uses the core and falls back to the scripts when it isn't built. Text output (theme.conf, Plymouth script, limine-colors.json, limine.conf, status) is byte-identical on all 22 themes; images are drawn by ImageMagick instead of Pillow, so they match by eye and measurement (wallpapers RMSE 0.3%, logo 2.7%), not byte for byte. Not run for real: the sudo install steps and `/boot/limine.conf` (tested in a pretend /boot). |
| 7. Remove Python | Not started. The migrations no longer use Python (they call `hyprazur settings` and edit JSON with `jq`). Left to do first: point the QML shell (5 files) at the core, run `settings apply` once against live Hyprland, then delete `lib/*.py`, the three `system/*.py`, the Python tests, the fallbacks in `bin/hyprazur` and `system/apply.sh`, and `python3`/Pillow from the package lists. |

Install and update (done 2026-12-04): `install.sh` builds `core/` with `cargo build --release --locked` before it replaces anything, so a failed build changes nothing, and `hyprazur update` gets the same step because it re-runs `install.sh`. Without Rust it says so and installs no binary, so Python answers. `rust` is in `packages/core.txt`.

CI and ready-made builds (2026-12-04): `.github/workflows/ci.yml` builds, lints and tests the backend on a clean Arch Linux for every push and pull request, builds it with the oldest supported Rust, and checks the shell scripts. `.github/workflows/backend-release.yml` publishes the binary for every change to `core/` on `main`, named after the git tree hash of `core/`; `install.sh` downloads the one for its own source when Rust isn't installed, and checks its SHA-256.

Open points:
- Done 2026-12-04: a fresh machine runs `install.sh` before `system/apply.sh` installs the packages, so `install.sh` now offers to install Rust itself (`sudo pacman -S --needed rust`, asked on a terminal) before it builds. Declined or not on a terminal, it still installs without the binary and Python answers; once Python is removed (step 7) that case has to stop instead.
- The build downloads its libraries from crates.io (versions and checksums pinned by `core/Cargo.lock`). Vendoring them into the repo would make the build work offline.
- Done 2026-12-04: on a `--dev` install `hyprazur update` rebuilds the backend when `core/` is newer than the binary, and every `hyprazur` command warns while it is stale.
- `theme.rs` still calls ImageMagick for previews and picture colors, to stay identical to the Python while both exist. Replacing it with the `image` crate is a later, separate change.
