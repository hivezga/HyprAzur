#!/usr/bin/env bash
# Migration tests: each script in migrations/ runs twice in a throwaway $HOME, with no session
# bus and stand-ins for the programs that reach the running desktop. Both runs must succeed and
# the second must change nothing. The settings.json the jq migrations leave is compared with
# tests/migrations/snapshots/.
#
#   tests/migrations/run.sh            compare with the snapshots
#   tests/migrations/run.sh --update   rewrite the snapshots
set -euo pipefail

HERE=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
CORE=${HYPRAZUR_CORE:-$REPO/core/target/release/hyprazur-core}
[[ -x $CORE ]] || { echo "migrations: $CORE not built (cargo build --release in core/)" >&2; exit 2; }
update=0
[[ ${1:-} == --update ]] && update=1

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
# Stand-ins: whatever would touch the running session only writes down that it was asked.
stubs=$WORK/bin
mkdir -p "$stubs"
for program in systemctl hyprctl notify-send qs pkill pgrep app2unit uwsm; do
  printf '#!/bin/sh\necho "%s $*" >>"$HOME/calls.log"\n[ "%s" = pgrep ] && exit 1\nexit 0\n' "$program" "$program" >"$stubs/$program"
  chmod +x "$stubs/$program"
done
# The backend as installed (bin/hyprazur finds it under HYPRAZUR_PATH).
tree=$WORK/hyprazur
mkdir -p "$tree/core/target/release"
for dir in bin default config migrations themes shell packages system; do ln -s "$REPO/$dir" "$tree/$dir"; done
cp "$CORE" "$tree/core/target/release/hyprazur-core"

failed=0
run_case() {
  # run_case <name> <settings fixture or ""> <migration...>
  local name=$1 fixture=$2 home=$WORK/$1/home m
  shift 2
  mkdir -p "$home/.config/hyprazur" "$home/.local/share" "$home/.local/state/hyprazur"
  [[ -n $fixture ]] && cp "$HERE/fixtures/$fixture" "$home/.config/hyprazur/settings.json"
  ln -s "$tree" "$home/.local/share/hyprazur"
  for round in 1 2; do
    for m in "$@"; do
      if ! env -i HOME="$home" PATH="$stubs:/usr/bin:/bin" HYPRAZUR_PATH="$tree" LANG=C.UTF-8 TZ=UTC \
          bash "$REPO/migrations/$m" >"$WORK/$name/$m.$round.log" 2>&1; then
        echo "FAILED     $name: $m (run $round)"; sed 's/^/    /' "$WORK/$name/$m.$round.log" | head -20; failed=1; return
      fi
    done
    rm -f "$home/calls.log"
    if ((round == 1)); then
      cp -a "$home" "$WORK/$name/after-first"
    elif ! diff -r --no-dereference "$WORK/$name/after-first" "$home" >"$WORK/$name.diff" 2>&1; then
      echo "FAILED     $name: the second run changed things"; sed 's/^/    /' "$WORK/$name.diff" | head -20; failed=1; return
    fi
  done
  [[ -f $home/.config/hyprazur/settings.json ]] || { echo "ok         $name"; return; }
  local snap=$HERE/snapshots/$name.json
  if ((update)); then
    mkdir -p "$HERE/snapshots"; cp "$home/.config/hyprazur/settings.json" "$snap"; echo "recorded   $name"
  elif diff -u "$snap" "$home/.config/hyprazur/settings.json" >"$WORK/$name.diff" 2>&1; then
    echo "ok         $name"
  else
    echo "FAILED     $name"; sed 's/^/    /' "$WORK/$name.diff" | head -30; failed=1
  fi
}

all=()
for m in "$REPO"/migrations/*.sh; do all+=("$(basename "$m")"); done
run_case fresh-home "" "${all[@]}"
run_case old-settings settings-old.json "${all[@]}"
run_case bar-layout settings-layout.json 0005-bar-layout.sh 0007-control-center.sh
run_case bt-devices settings-no-control-center.json 0020-bar-bluetooth-devices.sh
exit "$failed"
