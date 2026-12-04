#!/usr/bin/env bash
# Scenario tests for the backend: long sequences of settings commands where each one builds on
# the last, run in a throwaway $HOME whose PATH holds only stand-in programs. What every
# command printed, how the stand-ins were called and the files left behind are compared with
# tests/scenarios/snapshots/. (tests/golden/ covers single commands; this covers the parts
# that start other programs.)
#
#   tests/scenarios/run.sh             compare with the snapshots
#   tests/scenarios/run.sh --update    rewrite the snapshots from the current backend
#   tests/scenarios/run.sh pages       only that scenario (settings, pages)
set -euo pipefail

HERE=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
CORE=${HYPRAZUR_CORE:-$HERE/../../core/target/release/hyprazur-core}
[[ -x $CORE ]] || { echo "scenarios: $CORE not built (cargo build --release in core/)" >&2; exit 2; }

update=0 only=""
for arg in "$@"; do
  case $arg in
    --update) update=1 ;;
    -h|--help) sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) only=$arg ;;
  esac
done

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
failed=0
for name in settings pages; do
  [[ -z $only || $only == "$name" ]] || continue
  mkdir "$WORK/$name"
  bash "$HERE/$name.sh" "$CORE" "$WORK/$name" "$WORK/$name/out"
  if ((update)); then
    rm -rf "$HERE/snapshots/$name"; mkdir -p "$HERE/snapshots"; cp -r "$WORK/$name/out" "$HERE/snapshots/$name"
    echo "recorded  $name"
  elif diff -r "$HERE/snapshots/$name" "$WORK/$name/out" >"$WORK/$name.diff" 2>&1; then
    echo "ok        $name"
  else
    echo "FAILED    $name"; head -n 40 "$WORK/$name.diff" | sed 's/^/    /'; failed=1
  fi
done
exit "$failed"
