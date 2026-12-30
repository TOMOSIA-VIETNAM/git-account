#!/usr/bin/env bash
# Runs all tests at once; nothing leaves the machine.
#   tests/run.sh <login shell>        e.g. tests/run.sh /bin/zsh
# SHOW=1 prints sample output.
here="$(cd "$(dirname "$0")" && pwd)"; out="$(mktemp -d)"; failed=0
bash "$here/core.sh" "$@" > "$out/core" 2>&1 & core=$!
bash "$here/setup.sh" "$@" > "$out/setup" 2>&1 & setup=$!
wait "$core" || failed=1
wait "$setup" || failed=1
cat "$out/core" "$out/setup"; rm -rf "${out:?}"
exit "$failed"
