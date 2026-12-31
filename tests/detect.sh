#!/usr/bin/env bash
# What setup makes of the repositories, identities and SSH keys it finds.
. "$(dirname "$0")/lib.sh"
new corp/a corp@corp.backlog.com:/P/a.git; new corp/b git@github.com:Corp-Inc/b.git; name corp/a C c@corp.test; name corp/b C c@corp.test
printf '1\ny\n' | bash dl/git-account.sh add "$HOME/corp" >/dev/null 2>&1
printf '2\ngit.new.test\nN\nn@x.test\ny\n' | STUB_GLAB_LOGIN=gluser acc add "$HOME/n2" >/dev/null 2>&1; OUT="$(ls "$HOME/.git-work-account/glab/n2")"; t "prepared" 'has u'
echo "$K" > "$HOME/.ssh/new-key"; echo "$K" > "$HOME/.ssh/personal-key"; echo work-user > "$HOME/.ssh/new-key.account"; echo personal > "$HOME/.ssh/personal-key.account"
# one unrelated repository must not decide for the company
for i in 1 2 3 4 5 6; do new six/$i git@github.com:Six/$i.git; done; new six/oss git@github.com:someone/oss.git; name six/oss P personal@home.test
OUT="$(printf '1\n1\ny\n' | acc add "$HOME/six" 2>&1)"; t "identity of an unrelated repository" 'has "Commit : Me <me@home.test>" && has "Me <me@home.test>   (the default on this machine)"'
name six/2 P personal@home.test; mkdir -p "$HOME/six/sub"; new six/sub/deep git@github.com:Six/deep.git; name six/sub/deep Q q@home.test
OUT="$(acc check six 2>&1)"; t "own emails in one table" 'has "! 3 repositories use their own email" && has "      oss       personal@home.test" && has "      sub/deep  q@home.test" && [ "$(echo "$OUT" | grep -c "git config --unset")" = 1 ]'
(cd "$HOME/six/sub/deep"; git config --unset user.name; git config --unset user.email); OUT="$(git -C "$HOME/six/sub/deep" var GIT_AUTHOR_IDENT; acc check six 2>&1)"; t "the suggested command works" 'has "Me <me@home.test>" && has "! 2 repositories" && ! has sub/deep'
rm -rf "$HOME/six/sub"; git -C "$HOME/six/2" config --remove-section user
OUT="$(ls -A "$HOME/six"; NO_COLOR='' acc check six)"; t "plain text when piped, nothing left behind" '! has "$(printf "\\033")" && ! has Checking && ! has .git-work-account-check'
in_terminal(){ if [ "$(uname)" = Darwin ]; then script -q /dev/null "$@" </dev/null; else script -qec "$*" /dev/null </dev/null; fi; }
OUT="$(TERM=xterm NO_COLOR='' in_terminal bash "$HOME/.git-work-account/bin/gac" check six)"; t "colours in a terminal" 'has "$(printf "\\033[32m✓")" && has Checking'
OUT="$(TERM=xterm NO_COLOR=1 in_terminal bash "$HOME/.git-work-account/bin/gac" check six)"; t "NO_COLOR" 'has "✓ Commit" && ! has "$(printf "\\033[32m")"'
name six/1 P personal@home.test; acc remove six >/dev/null
OUT="$(printf '1\n3\nS\ns@six.test\ny\n' | acc add "$HOME/six" 2>&1)"; t "mixed identities are shown" 'has "1) P <personal@home.test>   (set in 1 of 6 repositories)" && has "2) Me <me@home.test>   (the default on this machine)" && has "Commit : S <s@six.test>"'
# most repositories agree: nothing to ask
for i in 1 2 3; do new agree/$i git@github.com:Agree/$i.git; name agree/$i A a@agree.test; done; new agree/4 git@github.com:Agree/4.git
OUT="$(printf '1\ny\n' | acc add "$HOME/agree" 2>&1)"; t "existing setup recognised" 'has "Commit : A <a@agree.test>" && has "org: Agree" && ! has "Which name"'
# one of two is not enough
new half/a git@github.com:Half/a.git; new half/b git@github.com:Half/b.git; name half/a P personal@home.test
OUT="$(printf '1\n2\ny\n' | acc add "$HOME/half" 2>&1)"; t "half of the repositories" 'has "Commit : Me <me@home.test>" && has "Which name"'
# control characters could hide text in the summary
new esc/a git@github.com:Esc/a.git; name esc/a E "$(printf 'e\033[8m@esc.test')"
OUT="$(printf '1\ny\n' | acc add "$HOME/esc" 2>&1)"; t "control characters" '! has "$(printf "\033")"'
# the company's GitLab is not the one with the most repositories
for i in 1 2 3; do new two/$i git@github.com:Two/$i.git; name two/$i T t@two.test; done; new two/x https://gitlab.com/oss/x.git; new two/y https://gitlab.com/oss/y.git; new two/z git@gitlab.real.test:grp/z.git; new two/w git@bitbucket.org:w/w.git
OUT="$(printf '1\n2\n1\ny\n' | STUB_GLAB_LOGIN=work-user acc add "$HOME/two" 2>&1)"; t "second GitLab server" 'has "GitLab : work-user on gitlab.real.test" && has "Not set up: bitbucket.org."'
# a server that the company does not use
for i in 1 2 3; do new gl/$i git@gitlab.o.test:grp/$i.git; name gl/$i G g@gl.test; done; new gl/oss https://github.com/someone/oss.git
OUT="$(printf '4\n1\ny\n' | STUB_GLAB_LOGIN=work-user acc add "$HOME/gl" 2>&1; git config --file "$HOME/.git-work-account/profiles/gl" --list)"; t "GitHub not used" 'has "GitLab : work-user" && ! has githublogin && ! has someone && has "group: grp"'
# names in an old encoding
new old/a git@github.com:Old/a.git; name old/a "$(printf 'Jos\351')" jose@old.test
OUT="$(printf '1\ny\n' | LC_ALL="$(locale -a 2>/dev/null | grep -iE "^(en_US|C)\.utf-?8" | head -1)" acc add "$HOME/old" 2>&1)"; t "name in Latin-1" 'has "Done." && ! has "Illegal"'
# GitHub and GitLab with a key each
echo "$K" > "$HOME/.ssh/gl-key"; echo gl-user > "$HOME/.ssh/gl-key.account"; mkdir -p "$HOME/ssh-default"; echo someone > "$HOME/ssh-default/github.com"; echo someone > "$HOME/ssh-default/git.two.test"
both(){ new $1/a git@github.com:Both$1/a.git; new $1/b git@git.two.test:grp$1/b.git; name $1/a B b@both.test; name $1/b B b@both.test; }
both k2; OUT="$(printf '1\n1\n1\n2\n1\ny\n' | STUB_GLAB_LOGIN=gl-user acc add "$HOME/k2" 2>&1)"; C="$HOME/.git-work-account/profiles/k2"
t "two keys" 'has "GitHub push over SSH: work-user" && has "GitLab push over SSH: gl-user" && has "gl-key   (GitLab)"'
OUT="$(acc login k2 2>&1)"; t "login keeps both keys" '! has "Which SSH key" && has "GitHub push over SSH: work-user" && has "GitLab push over SSH: gl-user"'
echo gl-user > "$HOME/ssh-default/git.two.test"; both k3
OUT="$(printf '1\n1\n1\n2\ny\n' | STUB_GLAB_LOGIN=gl-user acc add "$HOME/k3" 2>&1)"; t "key for GitHub, default for GitLab" 'has "GitLab push over SSH: gl-user" && [ "$(git config --file "$HOME/.git-work-account/profiles/k3" workaccount.gitlabsshkey)" = default ]'
# the real ssh reads the generated file; no connection is made
REAL="$(PATH="${PATH#*:}" type -P ssh || true)"; G="$HOME/.git-work-account/ssh/k2"
if [ -n "$REAL" ]; then
  # The real ssh would read the ~/.ssh/config of whoever runs this, so the file
  # is changed to include a fake one, which names a personal key for all of them.
  printf 'Host github.com GitHub.com gist.github.com git.two.test github-corp\n  IdentityFile /tmp/personal-key-file\nHost github-corp\n  HostName github.com\n' > "$R/user-config"
  sed "s#~/.ssh/config#$R/user-config#" "$G" > "$R/generated"; chmod 600 "$R/generated" "$R/user-config"
  keys(){ "$REAL" -F "$R/generated" -G "git@$1" 2>&1 | grep -iE '^(hostname|identityfile|identitiesonly) |bad '; }
  for h in github.com GitHub.com gist.github.com ssh.github.com; do OUT="$(keys $h)"; t "SSH pinned: $h" 'has "/new-key" && has "identitiesonly yes" && ! has personal-key-file'; done
  OUT="$(keys git.two.test)"; t "SSH pinned: GitLab" 'has "/gl-key" && ! has /new-key && ! has personal-key-file'
  OUT="$(keys github-corp)"; t "Host alias still works" 'has "hostname github.com" && has personal-key-file && ! has /new-key'
fi
# an alias that already uses the right account brings its key
echo work-user > "$HOME/ssh-default/github-al"; printf '~/.ssh/personal-key\n~/.ssh/new-key\n' > "$HOME/ssh-default/github-al.key"; new al/a git@github-al:Al/a.git; name al/a L l@al.test
OUT="$(printf '1\ny\n' | acc add "$HOME/al" 2>&1)"; t "key from a Host alias" '! has "Which SSH key" && has "SSH key: ~/.ssh/new-key" && has "GitHub push over SSH: work-user"'
rm "$HOME/ssh-default/github.com"; new g443/a git@gh443:Port/a.git; name g443/a L l@p.test; OUT="$(printf '1\ny\n' | acc add "$HOME/g443" 2>&1)"; t "ssh.github.com" '! has "a GitLab server" && has "org: Port"'
# no key yet
echo someone > "$HOME/ssh-default/github.com"
mkdir "$HOME/keys"; mv "$HOME/.ssh/"*key* "$HOME/keys/"; new nk/a git@github.com:Nk/a.git; name nk/a L l@nk.test
OUT="$(printf '1\ny\n' | acc add "$HOME/nk" 2>&1; acc login nk 2>&1)"; t "how to create a key" '[ "$(echo "$OUT" | grep -c "ssh-keygen -t ed25519 -f ~/.ssh/nk")" = 2 ] && has "settings/ssh/new"'
mv "$HOME/keys/"* "$HOME/.ssh/"; rm -r "$HOME/ssh-default"
# changing the GitLab account drops the login of the previous one
OUT="$(printf '\n\nsomebody\n\n\n\n\n\n\ny\n' | acc edit n2 2>&1)"; t "old GitLab login dropped" 'has "not logged in" || has "Not logged in"; [ ! -e "$HOME/.git-work-account/glab/n2/u" ] && [ "$(git config --file "$HOME/.git-work-account/profiles/n2" workaccount.gitlablogin)" = somebody ]'
# a Backlog server of another profile
new bl/a corp@corp.backlog.com:/Q/a.git; new bl/b git@github.com:Bl/b.git; new bl/c git@github.com:Bl/c.git; name bl/b L l@bl.test; name bl/c L l@bl.test
OUT="$(printf '1\ny\n' | acc add "$HOME/bl" 2>&1)"; t "Backlog of another profile" 'has "belongs to profile corp" && has "Done."'
OUT="$(printf '1\n1\nN\nn@x.test\nn\n' | acc add "$HOME/typo" 2>&1)"; t "new folder announced" 'has "~/typo does not exist yet"'
# gh is not on PATH this time
mkdir "$R/nogh"; ln -s "$HERE/stub/glab" "$HERE/stub/ssh" "$R/nogh/"; OUT="$(PATH="$R/nogh:/usr/bin:/bin" acc login corp 2>&1)"; t "gh path kept" 'git config --file "$HOME/.git-work-account/profiles/corp" credential.https://github.com.helper >/dev/null'
OUT="$(STUB_SSH=host acc check corp 2>&1)"; t "check again after a new host key" 'has "(type yes), then: gac login corp"'
finish
