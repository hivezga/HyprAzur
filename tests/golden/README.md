# Golden tests

These record what the backend (`core/`) prints and writes, command by command. They were
recorded from the Python scripts it replaced, so they are also the proof that it still
behaves the same. The history is in `docs/rust-evaluation.md`.

```bash
tests/golden/run.sh
```

```bash
tests/golden/run.sh theme      # only the cases whose name starts with "theme"
```

- Every case runs in a throwaway home with an empty `PATH`, so nothing touches the running
  desktop and nothing depends on which programs are installed.
- JSON on stdout is compared by value. Files a command writes are compared byte for byte.
- The `tools` cases feed recorded `hyprctl`, `faillock` and `pactl` output on stdin, with a fixed
  clock (`HYPRAZUR_NOW`, `TZ=UTC`) and a stand-in `pactl` that writes down what it is asked.
- Hardware cases describe a machine in `fixtures/hw-*.json` (`HYPRAZUR_HW_PROFILE`) and name
  its VA-API drivers (`HYPRAZUR_HW_VA`) instead of reading this PC.
- Not covered yet, because they need other programs or the network: `theme from-image` and
  theme previews (ImageMagick), a web app's icon download (`HYPRAZUR_OFFLINE` skips it), and the
  Settings pages' `about`, `xkb` and `hypr-options`, which read this PC. The commands that start
  other programs (applying settings, `updates`, `software`, `games`, `account`, `default-apps`,
  `displays-import`, `revert`) are in `tests/scenarios/`.

After changing what the backend is meant to produce, look at the difference, then record it:

```bash
tests/golden/run.sh --update
```
