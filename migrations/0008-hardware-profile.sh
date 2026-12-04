#!/usr/bin/env bash
# Graphics settings now follow the hardware: the NVIDIA lines in default/uwsm/env
# became settings/hardware.env, generated from the GPU. Write it before the
# next login, or the session would start without them.
set -euo pipefail
export HYPRAZUR_PATH="${HYPRAZUR_PATH:-$HOME/.local/share/hyprazur}"
"$HYPRAZUR_PATH/bin/hyprazur" settings apply hardware >/dev/null
