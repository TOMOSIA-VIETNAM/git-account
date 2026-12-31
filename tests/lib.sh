# Shared by the test files: a throwaway HOME with fake gh, glab and ssh on PATH.
HERE="$(cd "$(dirname "$0")" && pwd)"; S="$HERE/../git-account.sh"; export SHELL="${1:-$SHELL}"
R="$(mktemp -d /tmp/gac-t.XXXXXX)"; R="$(cd $R && pwd -P)"; export HOME="$R/home"; mkdir -p "$HOME/.ssh" "$R/dl"
unset GH_TOKEN GITHUB_TOKEN ZDOTDIR GIT_SSH_COMMAND; export PATH="$HERE/stub:$PATH"
cd "$R"; P=0; F=0
t(){ if eval "$2"; then P=$((P+1)); else F=$((F+1)); echo "FAIL: $1"; echo "$OUT" | tail -15; fi; }
has(){ printf '%s' "$OUT" | grep -qF -- "$1"; }
git config --global user.name Me; git config --global user.email me@home.test
touch "$HOME/.ssh/k"; cp "$S" dl/git-account.sh
new(){ git init -q "$HOME/$1"; git -C "$HOME/$1" remote add origin "$2"; }
name(){ git -C "$HOME/$1" config user.name "$2"; git -C "$HOME/$1" config user.email "$3"; }
K="-----BEGIN OPENSSH PRIVATE KEY-----"
git_at_least(){ local v; v="$(git version | sed -E 's/[^0-9]*([0-9]+)\.([0-9]+).*/\1 \2/')"; [ "${v% *}" -gt 2 ] || [ "${v#* }" -ge "$1" ]; } # minor version of Git 2
acc(){ bash "$HOME/.git-work-account/bin/gac" "$@"; }
finish(){ echo "$(basename "$0") $SHELL $(uname) bash=${BASH_VERSION}: pass=$P fail=$F"; case "$R" in /tmp/gac-t.*|/private/tmp/gac-t.*) rm -rf "${R:?}";; esac; [ "$F" = 0 ]; }
