# Releasing a HyprAzur version

The version lives in `VERSION` (for example `0.2.0`). `hyprazur --version` and System Settings >
About show it. A test checks that `core/Cargo.toml` and `CHANGELOG.md` name the same version,
and CI runs that test.

While HyprAzur is 0.x: raise the minor version (0.1.0 → 0.2.0) for new features or changed
behaviour, and the patch version (0.2.0 → 0.2.1) for fixes only.

1. Throughout the work, add each user-visible change under `## [Unreleased]` in `CHANGELOG.md`.
2. On a branch, bump the version:
   - `VERSION`
   - `version = "…"` in `core/Cargo.toml`, then `cargo build` in `core/` (this updates `Cargo.lock`)
   - in `CHANGELOG.md`, rename `## [Unreleased]` to `## [0.2.0] - YYYY-MM-DD`, add a new empty
     `## [Unreleased]` above it, and update the links at the bottom
3. Open a pull request and merge it once CI passes.
4. Tag the merge commit on main and push the tag:

   ```bash
   git switch main && git pull --ff-only
   git tag -a v0.2.0 -m "HyprAzur 0.2.0"
   git push origin v0.2.0
   ```

`.github/workflows/release.yml` then checks that the tag matches `VERSION` and publishes the
GitHub release, using that version's CHANGELOG section as the notes.
