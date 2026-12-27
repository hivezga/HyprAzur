#!/usr/bin/env bash
# Everything CI runs (.github/workflows/ci.yml), on this computer: run it before pushing.
# CI lints with Arch's current shellcheck, so keep this computer's up to date too.
#
#   tests/check.sh
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")/.."

step() { printf '\n== %s\n' "$1"; }

step "Shell syntax and shellcheck"
scripts=(bin/hyprazur install.sh system/apply.sh migrations/*.sh tests/*.sh tests/*/*.sh)
for script in "${scripts[@]}"; do bash -n "$script"; done
shellcheck --severity=warning "${scripts[@]}"

step "Lua and fish syntax"
git ls-files -z '*.lua' | xargs -0 -n1 luac -p
git ls-files -z '*.fish' | xargs -0 -n1 fish --no-execute

step "Backend: build, clippy, tests"
(cd core && cargo build --release --locked && cargo clippy --release --locked --all-targets -- -D warnings && cargo test --release --locked)

step "Island: build, clippy, tests"
(cd island && cargo build --release --locked --workspace && cargo clippy --locked --workspace --all-targets -- -D warnings \
  && cargo test --locked --workspace)

for suite in golden scenarios migrations cli; do
  step "tests/$suite"
  "tests/$suite/run.sh"
done

printf '\nAll checks passed.\n'
