#!/usr/bin/env bash
# Detection, login and SSH keys while setting up a folder.
. "$(dirname "$0")/lib.sh"
OUT="$(printf '1\n1\nN\nn@x.test\ny\n' | bash dl/git-account.sh add "$HOME/first" 2>&1)"; t "first run" 'has "Done."'
# detection from existing repositories
new(){ git init -q "$HOME/$1"; git -C "$HOME/$1" remote add origin "$2"; }
name(){ git -C "$HOME/$1" config user.name "$2"; git -C "$HOME/$1" config user.email "$3"; }
new corp/a git@github.com:Corp-Inc/a.git; new corp/b https://github.com/Corp-Inc/b.git; new corp/c github-corp:Corp-Inc/c.git; new corp/oss https://github.com/someone/oss.git
git -C "$HOME/corp/c" remote set-url origin git@github-corp:Corp-Inc/c.git; new corp/d corp@corp.backlog.com:/P/d.git; new corp/file "$R/src"
name corp/a "Minh Tang" minh@corp.test; name corp/b "Minh Tang" minh@corp.test; name corp/oss Other other@corp.test
OUT="$(printf '1\ny\n' | acc add "$HOME/corp" 2>&1)"; RC=$?; C="$HOME/.git-work-account/profiles/corp"
t "detected, two answers" '[ $RC = 0 ] && has "Done." && [ "$(git config --file "$C" user.email)" = minh@corp.test ] && [ "$(git config --file "$C" workaccount.githublogin)" = work-user ]'
t "main org only" '[ "$(git config --file "$C" workaccount.githuborgs)" = Corp-Inc ] && [ "$(git config --file "$C" workaccount.otherremotes)" = corp@corp.backlog.com ]'
[ -n "$SHOW" ] && echo "$OUT"
OUT="$(acc add "$HOME/corp" 2>&1)"; t "existing folder" 'has "Fix: gac edit corp"'
OUT="$(printf '\n' | acc add "$HOME" 2>&1; acc add / 2>&1 </dev/null)"; t "HOME refused" 'has "inside your home folder"'
OUT="$(printf '1\n1\nN\nn@x.test\nn\n' | acc add "$HOME/corp/new" 2>&1)"; t "cancel" 'has "Nothing was saved" && [ ! -e "$HOME/corp/new" ] && [ ! -e "$HOME/.git-work-account/profiles/new" ]'
# an unrelated profile's repositories inside the folder are left out
new outer/in/x git@github.com:Inner/x.git; new outer/y git@github.com:Outer/y.git; name outer/in/x I i@x.test; name outer/y O o@x.test
printf '1\ny\n' | acc add "$HOME/outer/in" >/dev/null 2>&1; OUT="$(printf '1\ny\n' | acc add "$HOME/outer" 2>&1)"; t "inner profile left out" 'has "Repositories found: 1" && has "O <o@x.test>"'
# logging in during setup: the default account and Git settings stay
git config --global --unset-all credential.https://github.com.helper
OUT="$(printf '1\n3\nN\nn@x.test\ny\n' | STUB_LOGIN=newbie acc add "$HOME/n1" 2>&1)"; t "GitHub login" 'has "GitHub: newbie" && [ "$(cat "$HOME/gh-active")" = personal ] && { ! git_at_least 32 || ! git config --global credential.https://github.com.helper; }'
OUT="$(printf '2\ngit.new.test\nN\nn@x.test\ny\n' | STUB_GLAB_LOGIN=gluser acc add "$HOME/n2" 2>&1)"; t "GitLab login" 'has "GitLab: gluser" && [ "$(cat "$HOME/.git-work-account/glab/n2/u")" = gluser ] && [ ! -e "$HOME/glab-default" ]'
t "GitLab login is private" '[ "$(ls -ld "$HOME/.git-work-account/glab/n2" | cut -c1-10)" = drwx------ ]'
mkdir -p "$HOME/glab-default"; echo shared > "$HOME/glab-default/u"; echo secret-token > "$HOME/glab-default/token"
new n3/r git@git.reuse.test:grp/r.git; name n3/r N n@x.test
OUT="$(printf '1\ny\n' | acc add "$HOME/n3" 2>&1)"; t "GitLab login reused" 'has "GitLab: shared" && [ "$(cat "$HOME/.git-work-account/glab/n3/token")" = secret-token ] && ! has secret-token'
echo true > "$HOME/glab-default/oauth"; new n4/r git@gitlab.o.test:grp/r.git; name n4/r N n@x.test
OUT="$(printf 'y\n' | STUB_GLAB_LOGIN=fresh acc add "$HOME/n4" 2>&1)"; t "browser login not copied" 'has "GitLab: fresh" && [ "$(cat "$HOME/.git-work-account/glab/n4/token")" = new ]'; rm -r "$HOME/glab-default"
rm "$HOME/.git-work-account/glab/n4/u"; OUT="$(STUB_GLAB_LOGIN=wrong acc login n4 2>&1)"; t "wrong login refused" 'has "logged in as wrong, but this profile uses fresh" && [ ! -e "$HOME/.git-work-account/glab/n4/u" ]'
OUT="$(STUB_GLAB_LOGIN=fresh acc login n4 2>&1)"; t "gac login" 'has "[OK]    GitLab: fresh"'
# the SSH key is asked for only when SSH uses another account
K='-----BEGIN OPENSSH PRIVATE KEY-----'; echo "$K" > "$HOME/.ssh/new-key"; echo "$K" > "$HOME/.ssh/personal-key"; echo "$K" > "$HOME/.ssh/zz.pub"
new n5/r git@github.com:Five/r.git; name n5/r N n@x.test
OUT="$(printf '1\n2\n1\ny\n' | STUB_SSH=other acc add "$HOME/n5" 2>&1)"; t "SSH key" 'has "currently uses someone, not work-user" && has "That key belongs to personal" && has "GitHub push over SSH: work-user" && [ "$(git config --file "$HOME/.git-work-account/profiles/n5" workaccount.sshkey)" = "$HOME/.ssh/new-key" ]'
[ -n "$SHOW" ] && echo "$OUT"
OUT="$(acc login nope 2>&1; acc edit 2>&1)"; t "login, edit without profile" 'has "no profile" && has "which profile?"'
finish
