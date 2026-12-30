#!/usr/bin/env bash
# Tests in a throwaway HOME, with fake gh, glab and ssh; nothing leaves the machine.
#   tests/run.sh <login shell>        e.g. tests/run.sh /bin/zsh
# SHOW=1 prints sample output.
HERE="$(cd "$(dirname "$0")" && pwd)"; S="$HERE/../git-account.sh"; export SHELL="${1:-$SHELL}"
R="$(mktemp -d /tmp/gac-t.XXXXXX)"; R="$(cd $R && pwd -P)"; export HOME="$R/home"; mkdir -p "$HOME/.ssh" "$R/dl"
unset GH_TOKEN GITHUB_TOKEN ZDOTDIR GIT_SSH_COMMAND; export PATH="$HERE/stub:$PATH"
cd "$R"; P=0; F=0
t(){ if eval "$2"; then P=$((P+1)); else F=$((F+1)); echo "FAIL: $1"; echo "$OUT" | tail -15; fi; }
has(){ printf '%s' "$OUT" | grep -qF -- "$1"; }
git config --global user.name Me; git config --global user.email me@home.test
touch "$HOME/.ssh/k"; cp "$S" dl/git-account.sh
acc(){ bash "$HOME/.git-work-account/bin/gac" "$@"; }
OUT="$(acc 2>&1; bash dl/git-account.sh list 2>&1)"; t "list before" 'has "There are no profiles"'
OUT="$(bash dl/git-account.sh repair 2>&1)"; t "repair none" 'has "Fix: gac add"'
OUT="$(bash < dl/git-account.sh 2>&1)"; t "stdin refused" 'has "must be run from a file"'
OUT="$(printf 'acme\n%s\ny\nwork-user\nAcme-Inc\nn\ngit@acme.backlog.test:/PRJ/web.git https://git.other.test/a/b\nWork U\nw@corp.test\n~/.ssh/k\ny\n' "$HOME/work" | bash dl/git-account.sh 2>&1)"; RC=$?
t "install rc" '[ $RC = 0 ]'; t "install ok" 'has "GitHub push HTTPS: work-user" && has "GitHub push SSH: work-user" && ! has "[ERROR]"'
t "stored" 'cmp -s dl/git-account.sh "$HOME/.git-work-account/bin/gac"'
L=-lic; [ "$(uname)/$SHELL" = Linux//bin/bash ] && L=-ic
OUT="$(STUBS="$PATH" $SHELL $L 'PATH="$STUBS"; gac list; gac; cd ~/work && gh pr list; cd ~ && gh pr list' 2>&1)"
t "command in new shell" 'has "[acme]" && has "gac update" && has "gh-as:tok-work-user" && has "gh-as:default"'
# the account follows the remote outside the folder, on any host
if v="$(git version | sed -E 's/[^0-9]*([0-9]+)\.([0-9]+).*/\1 \2/')"; [ "${v% *}" -gt 2 ] || [ "${v#* }" -ge 36 ]; then
  for u in git@github.com:Acme-Inc/x.git https://github.com/Acme-Inc/x.git git@acme.backlog.test:/PRJ/x.git git@acme.backlog.test:PRJ/x.git https://me@git.other.test/a/x.git ssh://git@github.com:2222/Acme-Inc/x.git ssh://git@acme.backlog.test:2222/PRJ/x.git; do
    rm -rf "$R/out"; git init -q "$R/out"; git -C "$R/out" remote add origin "$u"; OUT="$(git -C "$R/out" config user.email)"; t "remote $u" '[ "$OUT" = w@corp.test ]'
  done
  git -C "$R/out" remote set-url origin git@github.com:Else/x.git; OUT="$(git -C "$R/out" config user.email)"; t "other org untouched" '[ "$OUT" = me@home.test ]'
fi
# errors carry fixes
OUT="$(STUB_NOLOGIN=1 STUB_SSH=denied acc check 2>&1)"; t "nologin+denied" 'has "gh auth login --hostname" && has "gh auth switch -u personal" && has "ssh-add" && has "settings/ssh/new"'
[ -n "$SHOW" ] && echo "$OUT"
for m in other:"choose the SSH key of" host:"type yes" net:"check your network"; do OUT="$(STUB_SSH=${m%%:*} acc check 2>&1)"; t "ssh $m" 'has "${m#*:}"'; done
git config --global user.email late@x; git config --global --unset-all user.email; printf '[user]\n\tname=Me\n\temail=late@x\n[credential "https://github.com"]\n\thelper=\n\thelper=!echo password=bad\n' >> "$HOME/.gitconfig"
OUT="$(acc check 2>&1)"; t "late change found" 'has "[ERROR]" && has "Fix: gac repair"'
OUT="$(acc repair 2>&1; acc check 2>&1)"; t "repair fixes" '! has "[ERROR]" && has "Commit: Work U"'
[ "$(git config --global --get-regexp '^includeif' | wc -l)" -gt 0 ]; N1=$(git config --global --get-regexp '^includeif' | wc -l); acc repair >/dev/null 2>&1; N2=$(git config --global --get-regexp '^includeif' | wc -l); OUT="$N1 $N2"; t "no dup includes" '[ $N1 = $N2 ]'
# gh appends its own helper after the rules; the wrapper puts the rules last again
printf '#!/bin/sh\n[ "$1 $2" = "auth setup-git" ] && { git config --global --add credential.https://github.com.helper ""; git config --global --add credential.https://github.com.helper "!echo password=personal"; exit; }\nexec "%s/stub/gh" "$@"\n' "$HERE" > "$R/gh"; chmod +x "$R/gh"
git config --global --remove-section credential.https://github.com 2>/dev/null
OUT="$(PATH="$R:$PATH" bash -c '. ~/.git-work-account/shell.sh; gh auth setup-git'; acc check 2>&1)"; t "gh auth setup-git" 'has "GitHub push HTTPS: work-user"'
acc repair >/dev/null 2>&1
# startup files keep every byte, and are the ones a new shell reads
case "$SHELL" in
  */zsh)
    printf 'export ZDOTDIR="$HOME/z"\n# caf\351 \000\nexport KEEP=1\n' >> "$HOME/.zshenv"; mkdir -p "$HOME/z"; LC_ALL=C grep -avF '# git-work-account' "$HOME/.zshenv" > "$R/rc"
    acc repair >/dev/null 2>&1; acc repair >/dev/null 2>&1
    LC_ALL=C grep -avF '# git-work-account' "$HOME/.zshenv" > "$R/rc2"; t "startup file bytes" 'cmp -s "$R/rc" "$R/rc2"'
    cat "$R/rc" > "$HOME/.zshenv"; ZDOTDIR="$HOME/z" acc repair >/dev/null 2>&1
    OUT="$(zsh -c 'type gac; echo keep=$KEEP' 2>&1; ZDOTDIR="$HOME/z" zsh -c 'type gac')"; t "ZDOTDIR" 'has "keep=1" && [ "$(echo "$OUT" | grep -c "gac is a shell function")" = 2 ]'
    ZDOTDIR="$HOME/z" acc repair >/dev/null 2>&1; rm "$HOME/z/.zshenv" ;;
  */bash)
    if [ "$(uname)" = Darwin ]; then
      rm "$HOME/.bash_profile"; echo 'export KEEP=1' > "$HOME/.profile"; acc repair >/dev/null 2>&1
      OUT="$(bash -lc 'type gac; echo keep=$KEEP' 2>&1)"; t "existing .profile still read" 'has "keep=1" && has "gac is a function" && [ ! -e "$HOME/.bash_profile" ]'
    fi ;;
esac
t "one shell line" '[ $(cat ~/.zshenv ~/.bash_profile ~/.bashrc ~/.profile 2>/dev/null | grep -ac git-work-account/shell.sh) = 1 ]'
# update

sed 's/^VERSION=1$/VERSION=2/; s/Work never//; s/^gac() {.*/gac() { MARKER=1 bash "$HOME\/.git-work-account\/bin\/gac" "$@"; }/' "$S" > dl/v2.sh
git init -q src; mkdir src/tools; cp "$S" src/git-account.sh; cp dl/v2.sh src/tools/s.sh; (cd src; git add .; git -c user.name=a -c user.email=a@a.a commit -qm x)
cp "$HOME/.git-work-account/profiles/acme" before
OUT="$(acc update "$R/src" 2>&1)"; t "same version" 'has "up to date (version 1)"'
OUT="$(acc update "file://$R/none" 2>&1)"; t "bad url" 'has "git ls-remote"'
OUT="$(acc update "$R/src#nope" 2>&1)"; t "bad path" 'has "has no file nope"'
(cd src; cp ../dl/v2.sh git-account.sh; echo 'if then' >> git-account.sh; git -c user.name=a -c user.email=a@a.a commit -qam bad)
OUT="$(acc update 2>&1)"; t "broken refused, old kept" 'has "not a valid gac script" && cmp -s "$S" "$HOME/.git-work-account/bin/gac"'
(cd src; cp ../dl/v2.sh git-account.sh; git -c user.name=a -c user.email=a@a.a commit -qam v2)
sed -i.bak '/sshcommand/Id' "$HOME/.git-work-account/profiles/acme"; rm "$HOME/.git-work-account/profiles/"*.bak; echo old > "$HOME/.git-work-account/shell.sh"
OUT="$(acc update 2>&1)"; t "update from saved source" 'has "version 1 -> 2" && grep -q MARKER "$HOME/.git-work-account/shell.sh" && cmp -s before "$HOME/.git-work-account/profiles/acme"'
[ -n "$SHOW" ] && echo "$OUT"
OUT="$(acc check 2>&1)"; t "ok after update" '! has "[ERROR]"'
OUT="$(acc update "$S" 2>&1)"; t "downgrade refused" 'has "older than the installed"'
OUT="$(bash "$S" 2>&1 </dev/null)"; t "old file refused" 'has "newer than this file"'
OUT="$(acc update "$R/src#tools/s.sh" 2>&1)"; t "path form" 'has "up to date (version 2)"'
# nested gitlab profile via installed command
OUT="$(printf 'lp\n%s\nn\ny\ngit.corp.test\nlpu\nlp\n\nタン\nlp@corp.test\n\ny\n' "$HOME/work/a/b" | acc add 2>&1)"; t "nested add, glab hint" 'has "glab auth login --hostname git.corp.test"'
fill(){ printf 'protocol=https\nhost=%s\n\n' "$1" | GIT_TERMINAL_PROMPT=0 GIT_ASKPASS="$R/askpass" git credential fill 2>&1; }
printf '#!/bin/sh\necho leaked\n' > "$R/askpass"; chmod +x "$R/askpass"
git init -q "$HOME/work/a/b/in"; OUT="$(cd "$HOME/work/a/b/in" && fill github.com)"; t "inner profile refuses outer GitHub" '! has "password=" && has "has no account"'
git init -q "$HOME/work/plain"; OUT="$(cd "$HOME/work/plain" && fill github.com)"; t "outer profile keeps GitHub" 'has "password=tok-work-user"'
OUT="$(cd "$HOME/work/plain" && STUB_NOLOGIN=1 fill github.com)"; t "no askpass without token" '! has "password="'
OUT="$(cd "$HOME/work/a/b/in" && fill git.corp.test)"; t "no askpass, GitLab" 'has "password=gl"'
echo lpu > "$HOME/.git-work-account/glab/lp/u"; OUT="$(STUB_SSH=net acc check lp 2>&1)"; t "glab ok" 'has "GitLab push HTTPS: lpu" && has "Commit: タン <lp@"'
git init -q "$HOME/work/r"; git -C "$HOME/work/r" config user.email other@x; OUT="$(acc check acme 2>&1)"; t "repo email hint" 'has "ignore if intended"'
git clone -q src "$HOME/work/cl" 2>/dev/null; OUT="$(git -C "$HOME/work/cl" config --local user.email)"; t "clone hook" '[ "$OUT" = w@corp.test ]'
t "hook removes itself" '[ ! -e "$HOME/work/cl/.git/hooks/post-checkout" ]'
if [ -d "$HOME/WORK" ]; then OUT="$(cd "$HOME/WORK" && sh "$HOME/.git-work-account/bin/current-profile")"; t "folder typed in another case" 'has profiles/acme'; fi
# The real ssh lists the keys it would try, without connecting. It finds its
# config by account rather than by HOME, so the fake one is passed in its place
# unless the command names a file itself.
printf 'Host github.com\n  IdentityFile ~/.ssh/personal\n' > "$R/ssh-config"; REAL="$(PATH="${PATH#*:}" type -P ssh || true)"
if [ -n "$REAL" ]; then
  C="$(git -C "$HOME/work/plain" config core.sshCommand | sed 's/^ssh//')"; case "$C" in *' -F '*) ;; *) C="-F $R/ssh-config $C" ;; esac
  OUT="$(sh -c "$REAL $C -G git@github.com" 2>&1)"; t "only the profile key" 'has "/.ssh/k" && ! has personal && ! has "Bad configuration"'
fi
OUT="$(printf 'lp\n\n\nn\ny\n\n\n\n\n\n\n\ny\n' | acc add 2>&1)"; t "GitLab kept on edit" '[ -f "$HOME/.git-work-account/glab/lp/u" ]'
OUT="$(printf 'lp\n\ny\nlpgh\n\nn\n\n\n\n\ny\n' | acc add 2>&1)"; t "dropped GitLab token removed" '[ -f "$HOME/.git-work-account/profiles/lp" ] && [ ! -e "$HOME/.git-work-account/glab/lp" ]'
OUT="$(printf 'x\n%s\ny\nu\n\nn\ngit@github.com:a/b\nnonsense\n' "$HOME/x" | acc add 2>&1)"; t "bad other remotes" 'has "GitHub and GitLab were asked" && has "paste a repository URL"'
# glab login adds its own helper after the rules, inside or outside the folder
mkdir -p "$R/g"; printf '#!/bin/sh\ncase "$*" in "auth login --help") ;; "auth login"*) git config --global --add credential.https://git.corp.test.helper ""; git config --global --add credential.https://git.corp.test.helper "!echo password=personal";; *) exec "%s/stub/glab" "$@";; esac\n' "$HERE" > "$R/g/glab"; chmod +x "$R/g/glab"
OUT="$(printf 'lp\n\nn\ny\ngit.corp.test\nlpu\nlp\n\n\n\n\ny\n' | acc add 2>&1)"
for d in work/a/b/in elsewhere; do
  mkdir -p "$HOME/$d"; git config --global --remove-section credential.https://git.corp.test 2>/dev/null
  OUT="$(cd "$HOME/$d" && PATH="$R/g:$PATH" bash -c '. ~/.git-work-account/shell.sh; glab auth login --hostname git.corp.test' 2>&1; cd "$HOME/work/a/b/in" && fill git.corp.test)"; t "glab auth login in $d" 'has "password=gl"'
done
# a new profile with both providers while gh is not installed
mkdir "$R/nogh"; ln -s "$HERE/stub/glab" "$HERE/stub/ssh" "$R/nogh/"
OUT="$(printf 'two\n%s\ny\ntwo-gh\nTwo-Org\ny\ngit.two.test\ntwo-gl\n\n\nT\nt@two.test\n\ny\n' "$HOME/two" | PATH="$R/nogh:/usr/bin:/bin" acc add 2>&1)"
t "both providers without gh" 'has "gh is not installed" && ! has "Broken pipe" && [ "$(git config --file "$HOME/.git-work-account/profiles/two" credential.https://github.com.username)" = two-gh ] && ! git config --file "$HOME/.git-work-account/profiles/two" credential.https://github.com.helper'
OUT="$(printf 'three\n%s\ny\nx\nTwo-Org\nn\n\nT\nt@two.test\n\ny\n' "$HOME/three" | acc add 2>&1)"; t "org of another profile refused" 'has "already belongs to profile two"'
OUT="$(acc bogus 2>&1)"; t "bogus" 'has "gac help"'
OUT="$(acc --list 2>&1)"; t "old flags" 'has "[lp]"'
OUT="$(acc remove lp 2>&1; acc list)"; t "remove one" '! has "[lp]" && has "[acme]"'
OUT="$(acc remove --all 2>&1)"; t "remove all" 'has "Removed everything" && [ ! -e "$HOME/.git-work-account" ] && ! git config --global --get-regexp "^includeif"'
t "rc clean" '! cat ~/.zshenv ~/.bash_profile ~/.bashrc ~/.profile 2>/dev/null | grep -aq git-work-account'
echo "$SHELL $(uname) bash=${BASH_VERSION}: pass=$P fail=$F"; case "$R" in /tmp/gac-t.*|/private/tmp/gac-t.*) rm -rf "${R:?}";; esac
[ "$F" = 0 ]
