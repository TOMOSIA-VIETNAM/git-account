#!/usr/bin/env bash
# Runs all tests at once; nothing leaves the machine.
#   tests/run.sh <login shell>        e.g. tests/run.sh /bin/zsh
# SHOW=1 prints sample output.
here="$(cd "$(dirname "$0")" && pwd)"; out="$(mktemp -d)"; failed=0; jobs=''
for part in core setup detect; do
  bash "$here/$part.sh" "$@" > "$out/$part" 2>&1 & jobs="$jobs $!"
done
for job in $jobs; do wait "$job" || failed=1; done
cat "$out"/*; rm -rf "${out:?}"
exit "$failed"
