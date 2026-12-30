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
OUT="$(acc 2>&1; bash dl/git-account.sh list 2>&1)"; t "list before" 'has "Chưa có profile"'
OUT="$(bash dl/git-account.sh repair 2>&1)"; t "repair none" 'has "Cách sửa: gac add"'
OUT="$(bash < dl/git-account.sh 2>&1)"; t "stdin refused" 'has "phải được chạy từ một file"'
OUT="$(printf 'acme\n%s\ny\nwork-user\nAcme-Inc\nn\ngit@acme.backlog.test:/PRJ/web.git https://git.other.test/a/b\nWork U\nw@corp.test\n~/.ssh/k\ny\n' "$HOME/work" | bash dl/git-account.sh 2>&1)"; RC=$?
t "install rc" '[ $RC = 0 ]'; t "install ok" 'has "GitHub push HTTPS: work-user" && has "GitHub push SSH: work-user" && ! has "[LỖI]"'
t "stored" 'cmp -s dl/git-account.sh "$HOME/.git-work-account/bin/gac"'
L=-lic; [ "$(uname)/$SHELL" = Linux//bin/bash ] && L=-ic
OUT="$(STUBS="$PATH" $SHELL $L 'PATH="$STUBS"; gac list; gac; cd ~/work && gh pr list; cd ~ && gh pr list' 2>&1)"
t "command in new shell" 'has "[acme]" && has "gac update" && has "gh-as:tok-work-user" && has "gh-as:default"'
# the account follows the remote outside the folder, on any host
if v="$(git version | sed -E 's/[^0-9]*([0-9]+)\.([0-9]+).*/\1 \2/')"; [ "${v% *}" -gt 2 ] || [ "${v#* }" -ge 36 ]; then
  for u in git@github.com:Acme-Inc/x.git https://github.com/Acme-Inc/x.git git@acme.backlog.test:/PRJ/x.git git@acme.backlog.test:PRJ/x.git https://me@git.other.test/a/x.git; do
    rm -rf "$R/out"; git init -q "$R/out"; git -C "$R/out" remote add origin "$u"; OUT="$(git -C "$R/out" config user.email)"; t "remote $u" '[ "$OUT" = w@corp.test ]'
  done
  git -C "$R/out" remote set-url origin git@github.com:Else/x.git; OUT="$(git -C "$R/out" config user.email)"; t "other org untouched" '[ "$OUT" = me@home.test ]'
fi
# errors carry fixes
OUT="$(STUB_NOLOGIN=1 STUB_SSH=denied acc check 2>&1)"; t "nologin+denied" 'has "gh auth login --hostname" && has "gh auth switch -u personal" && has "ssh-add" && has "settings/ssh/new"'
[ -n "$SHOW" ] && echo "$OUT"
for m in other:"chọn SSH key của" host:"gõ yes" net:"kiểm tra mạng"; do OUT="$(STUB_SSH=${m%%:*} acc check 2>&1)"; t "ssh $m" 'has "${m#*:}"'; done
git config --global user.email late@x; git config --global --unset-all user.email; printf '[user]\n\tname=Me\n\temail=late@x\n[credential "https://github.com"]\n\thelper=\n\thelper=!echo password=bad\n' >> "$HOME/.gitconfig"
OUT="$(acc check 2>&1)"; t "late change found" 'has "[LỖI]" && has "Cách sửa: gac repair"'
OUT="$(acc repair 2>&1; acc check 2>&1)"; t "repair fixes" '! has "[LỖI]" && has "Commit: Work U"'
[ "$(git config --global --get-regexp '^includeif' | wc -l)" -gt 0 ]; N1=$(git config --global --get-regexp '^includeif' | wc -l); acc repair >/dev/null 2>&1; N2=$(git config --global --get-regexp '^includeif' | wc -l); OUT="$N1 $N2"; t "no dup includes" '[ $N1 = $N2 ]'
t "one shell line" '[ $(cat ~/.zshenv ~/.bash_profile ~/.bashrc 2>/dev/null | grep -c git-work-account/shell.sh) = 1 ]'
# update

sed 's/^VERSION=1$/VERSION=2/; s/Work never//; s/^gac() {.*/gac() { MARKER=1 bash "$HOME\/.git-work-account\/bin\/gac" "$@"; }/' "$S" > dl/v2.sh
git init -q src; mkdir src/tools; cp "$S" src/git-account.sh; cp dl/v2.sh src/tools/s.sh; (cd src; git add .; git -c user.name=a -c user.email=a@a.a commit -qm x)
cp "$HOME/.git-work-account/profiles/acme" before
OUT="$(acc update "$R/src" 2>&1)"; t "same version" 'has "Đang là bản mới nhất (1)"'
OUT="$(acc update "file://$R/none" 2>&1)"; t "bad url" 'has "git ls-remote"'
OUT="$(acc update "$R/src#nope" 2>&1)"; t "bad path" 'has "không có file nope"'
(cd src; cp ../dl/v2.sh git-account.sh; echo 'if then' >> git-account.sh; git -c user.name=a -c user.email=a@a.a commit -qam bad)
OUT="$(acc update 2>&1)"; t "broken refused, old kept" 'has "không phải script gac" && cmp -s "$S" "$HOME/.git-work-account/bin/gac"'
(cd src; cp ../dl/v2.sh git-account.sh; git -c user.name=a -c user.email=a@a.a commit -qam v2)
sed -i.bak '/sshcommand/Id' "$HOME/.git-work-account/profiles/acme"; rm "$HOME/.git-work-account/profiles/"*.bak; echo old > "$HOME/.git-work-account/shell.sh"
OUT="$(acc update 2>&1)"; t "update from saved source" 'has "bản 1 -> 2" && grep -q MARKER "$HOME/.git-work-account/shell.sh" && cmp -s before "$HOME/.git-work-account/profiles/acme"'
[ -n "$SHOW" ] && echo "$OUT"
OUT="$(acc check 2>&1)"; t "ok after update" '! has "[LỖI]"'
OUT="$(acc update "$S" 2>&1)"; t "downgrade refused" 'has "cũ hơn bản đang cài"'
OUT="$(bash "$S" 2>&1 </dev/null)"; t "old file refused" 'has "mới hơn file này"'
OUT="$(acc update "$R/src#tools/s.sh" 2>&1)"; t "path form" 'has "mới nhất (2)"'
# nested gitlab profile via installed command
OUT="$(printf 'lp\n%s\nn\ny\ngit.corp.test\nlpu\nlp\n\nタン\nlp@corp.test\n\ny\n' "$HOME/work/a/b" | acc add 2>&1)"; t "nested add, glab hint" 'has "glab auth login --hostname git.corp.test"'
echo lpu > "$HOME/.git-work-account/glab/lp/u"; OUT="$(STUB_SSH=net acc check lp 2>&1)"; t "glab ok" 'has "GitLab push HTTPS: lpu" && has "Commit: タン <lp@"'
git init -q "$HOME/work/r"; git -C "$HOME/work/r" config user.email other@x; OUT="$(acc check acme 2>&1)"; t "repo email hint" 'has "bỏ qua nếu cố ý"'
git clone -q src "$HOME/work/cl" 2>/dev/null; OUT="$(git -C "$HOME/work/cl" config --local user.email)"; t "clone hook" '[ "$OUT" = w@corp.test ]'
OUT="$(printf 'x\n%s\ny\nu\n\nn\ngit@github.com:a/b\nnonsense\n' "$HOME/x" | acc add 2>&1)"; t "bad other remotes" 'has "GitHub và GitLab đã hỏi" && has "hãy dán URL repo"'
OUT="$(acc bogus 2>&1)"; t "bogus" 'has "gac help"'
OUT="$(acc --list 2>&1)"; t "old flags" 'has "[lp]"'
OUT="$(acc remove lp 2>&1; acc list)"; t "remove one" '! has "[lp]" && has "[acme]"'
OUT="$(acc remove --all 2>&1)"; t "remove all" 'has "Đã gỡ toàn bộ" && [ ! -e "$HOME/.git-work-account" ] && ! git config --global --get-regexp "^includeif"'
t "rc clean" '! cat ~/.zshenv ~/.bash_profile ~/.bashrc 2>/dev/null | grep -q git-work-account'
echo "$SHELL $(uname) bash=${BASH_VERSION}: pass=$P fail=$F"; case "$R" in /tmp/gac-t.*|/private/tmp/gac-t.*) rm -rf "${R:?}";; esac
[ "$F" = 0 ]
