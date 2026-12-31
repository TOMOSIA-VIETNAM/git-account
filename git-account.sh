#!/usr/bin/env bash
#
# Pin Git, GitHub and GitLab accounts to folders, one profile per company, so
# a repository never uses the wrong account by accident.
# Supports macOS and Linux (zsh or bash).
#
#   bash git-account.sh    first run: add a profile, install `gac`
#   gac help                       every command available afterwards
#
set -euo pipefail

# Raise this number with every release; `gac update` refuses to go back.
VERSION=1
# Where `gac update` gets new versions: a Git URL, optionally followed by
# #path/in/repository, or a file path. Users can override it once with
# `gac update <source>`.
UPDATE_SOURCE='https://github.com/TOMOSIA-VIETNAM/git-account.git'
SCRIPT_NAME='git-account.sh'

DIR="$HOME/.git-work-account"
SELF="$DIR/bin/gac"
SETTINGS="$DIR/settings"
PROFILES="$DIR/profiles"
PROFILES_REF='~/.git-work-account/profiles'
TEMPLATE_REF='~/.git-work-account/template'
MARK='# git-work-account'

say()  { printf '%s\n' "$*"; }
ok()   { printf '  [OK]    %s\n' "$*"; }
warn() { printf '  [WARN]  %s\n' "$*"; }
bad()  { printf '  [ERROR] %s\n' "$*"; }
fix()  { printf '          Fix: %s\n' "$*"; }
die()  { # die <message> [how to fix]
  printf 'Error: %s\n' "$1" >&2
  if [ -n "${2:-}" ]; then printf 'Fix: %s\n' "$2" >&2; fi
  exit 1
}
quote() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; } # for commands shown to the user
install_hint() { # install_hint <tool> <web page>
  if [ "$(uname)" = Darwin ]; then printf 'brew install %s' "$1"; else printf 'install %s from %s' "$1" "$2"; fi
}

# Never "| grep -q" in this script: it exits on the first match, which can break
# the pipe for the writer, and pipefail then reports a match as a failure.

lower() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }
same_login() { [ "$(lower "$1")" = "$(lower "$2")" ]; }
get() { git config --file "$1" "$2" 2>/dev/null || true; } # get <file> <key>

profile_files() {
  local file
  for file in "$PROFILES"/*; do
    if [ -f "$file" ]; then printf '%s\n' "$file"; fi
  done
}

# Parent folders before the folders inside them.
profile_files_by_depth() {
  local file folder
  while IFS= read -r file; do
    folder="$(get "$file" workaccount.folder)"
    printf '%s\t%s\n' "${#folder}" "$file"
  done < <(profile_files) | sort -n | cut -f2-
}

ask() { # ask <variable> <prompt> <default>; "-" clears the default
  local ask_input
  if [ -n "$3" ]; then printf '%s [%s]: ' "$2" "$3"; else printf '%s: ' "$2"; fi
  IFS= read -r ask_input || die "could not read the input."
  ask_input="${ask_input:-$3}"
  if [ "$ask_input" = - ]; then ask_input=''; fi
  printf -v "$1" '%s' "$ask_input"
}

expand_home() {
  case "$1" in '~') printf '%s' "$HOME" ;; '~/'*) printf '%s' "$HOME/${1#'~/'}" ;; *) printf '%s' "$1" ;; esac
}

title() { printf '\n-- %s --\n' "$*"; }
is_yes() { case "$1" in y|Y|yes) return 0 ;; esac; return 1; }

# Asks again until the answer is valid; the check prints what is wrong.
ask_valid() { # ask_valid <check> <variable> <prompt> <default>
  local ask_error
  while :; do
    ask "$2" "$3" "$4"
    ask_error="$("$1" "${!2}")"
    if [ -z "$ask_error" ]; then return; fi
    say "  Invalid: $ask_error"
  done
}

clean_host() {
  local host="${1#https://}"
  lower "${host%/}"
}

valid_yes_no()  { case "$1" in y|Y|yes|n|N|no) ;; *) say "please enter y or n." ;; esac; }
valid_profile() { [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9_-]*$ ]] || say "use only letters a-z, digits, - and _."; }
valid_login() {
  case "$1" in
    '')    say "this cannot be empty." ;;
    *@*)   say "this is an email; please enter the username." ;;
    */*)   say "this is a path; please enter the username." ;;
    *)     [[ "$1" =~ ^[A-Za-z0-9_][A-Za-z0-9._-]*$ ]] || say "this is not a valid username." ;;
  esac
}
valid_words() { local re='^[A-Za-z0-9._/ -]*$'; [[ "$1" =~ $re ]] || say "enter only the org/group name, not the whole URL."; }
valid_host()  { [[ "$(clean_host "$1")" =~ ^[a-z0-9][a-z0-9.-]*(:[0-9]+)?$ ]] || say "enter only the domain, e.g. gitlab.com."; }
valid_remotes() {
  local remote re='^(https://|[A-Za-z0-9._-]+@)[A-Za-z0-9][A-Za-z0-9.-]*(:[0-9]+)?$'
  # Checked before the unquoted expansion below, which would expand * and ?.
  case "$1" in *[\*\?\[\]]*) say "the characters * ? [ ] are not allowed."; return ;; esac
  for remote in $(clean_remotes "$1"); do
    if ! [[ "$remote" =~ $re ]]; then say "paste a repository URL that starts with https:// or user@host:"; return; fi
    case "$(lower "$remote")" in
      *@github.com|*//github.com|*@gitlab.com|*//gitlab.com) say "GitHub and GitLab were asked above; enter other servers only."; return ;;
    esac
  done
}
valid_name()  { [ -n "$1" ] || say "this cannot be empty."; }
valid_email() { [[ "$1" =~ ^[^[:space:]@\<\>]+@[^[:space:]@\<\>]+\.[^[:space:]@\<\>]+$ ]] || say "this is not a valid email."; }
valid_folder() {
  local path
  path="$(expand_home "$1")"
  case "$path" in
    *[\*\?\[\]\\]*) say "the path cannot contain * ? [ ] \\" ;;
    /*) ;;
    *)  say "enter a full path that starts with / or ~/" ;;
  esac
}
valid_key() {
  local path
  path="$(expand_home "$1")"
  case "$path" in
    '')         ;;
    *.pub)      say "choose the private key, not the .pub file." ;;
    *[\'\"%]*) say "the path cannot contain ' \" %" ;;
    /*)         [ -f "$path" ] && [ -r "$path" ] || say "file $path not found. To create a key, press Ctrl+C and run: ssh-keygen -t ed25519 -f $(quote "$path")" ;;
    *)          say "enter a full path that starts with / or ~/" ;;
  esac
}

git_at_least() { # git_at_least <major> <minor>
  local v major minor
  v="$(git version | sed -E 's/^git version ([0-9]+)\.([0-9]+).*/\1 \2/')"
  major="${v% *}"; minor="${v#* }"
  [ "$major" -gt "$1" ] || { [ "$major" -eq "$1" ] && [ "$minor" -ge "$2" ]; }
}

# Startup files that must load shell.sh, one per line; none for other shells.
shell_rcs() {
  local file
  case "${SHELL:-}" in
    */zsh)
      # A new shell may start with or without ZDOTDIR, depending on where it is
      # set, so both files get the line. Loading shell.sh twice is harmless.
      printf '%s\n' "$HOME/.zshenv"
      if [ "${ZDOTDIR:-$HOME}" != "$HOME" ]; then printf '%s\n' "$ZDOTDIR/.zshenv"; fi ;;
    */bash)
      if [ "$(uname)" != Darwin ]; then printf '%s\n' "$HOME/.bashrc"; return; fi
      # Login shells read only the first of these that exists.
      for file in "$HOME/.bash_profile" "$HOME/.bash_login" "$HOME/.profile"; do
        if [ -f "$file" ]; then printf '%s\n' "$file"; return; fi
      done
      printf '%s\n' "$HOME/.bash_profile" ;;
  esac
}

# How the user runs this tool; the short command needs zsh or bash.
gac_command() {
  if [ -n "$(shell_rcs)" ]; then printf gac; else printf 'bash ~/.git-work-account/bin/gac'; fi
}

# Cleans every file an earlier run may have chosen.
remove_shell_line() {
  local rc tmp="$WORK/startup-file"
  for rc in "$HOME/.zshenv" "${ZDOTDIR:-$HOME}/.zshenv" "$HOME/.bash_profile" \
    "$HOME/.bash_login" "$HOME/.profile" "$HOME/.bashrc"; do
    if [ -f "$rc" ] && LC_ALL=C grep -aqF "$MARK" "$rc"; then
      # As bytes, or grep drops lines it takes for binary; status 1 means that
      # no other line is left.
      LC_ALL=C grep -avF "$MARK" "$rc" > "$tmp" || [ $? -eq 1 ] || die "could not read $rc."
      cat "$tmp" > "$rc"   # keeps permissions and symlinks
    fi
  done
}

add_shell_line() {
  local rc
  remove_shell_line
  if [ -z "$(shell_rcs)" ]; then
    warn "The gac command and per-profile gh/glab need zsh or bash; your shell is ${SHELL:-unknown}."
    fix "call it directly: $CMD help"
    return
  fi
  while IFS= read -r rc; do
    # Start on a new line even when the file has no trailing newline.
    if [ -s "$rc" ] && [ -n "$(tail -c 1 "$rc")" ]; then printf '\n' >> "$rc"; fi
    printf '%s\n' "if [ -f \"\$HOME/.git-work-account/shell.sh\" ]; then . \"\$HOME/.git-work-account/shell.sh\"; fi $MARK" >> "$rc"
  done < <(shell_rcs)
}

remove_includes() {
  local entry key
  while IFS= read -r -d '' entry; do
    key="${entry%%$'\n'*}"
    case "${entry#*$'\n'}" in
      "$PROFILES_REF"/*) git config --global --unset-all "$key" '^~/\.git-work-account/profiles/' ;;
    esac
  done < <(git config --global -z --get-regexp '^includeif\..*\.path$' || true)
}

# Always rewrites every include: they must come after [user] and [credential]
# in the file to win, and a folder inside another profile's folder must come
# after it. Remote rules come last, so a repository that belongs to
# one company keeps that account even inside another company's folder.
rebuild_includes() {
  local file pattern
  remove_includes
  while IFS= read -r file; do
    git config --global "includeIf.gitdir:$(get "$file" workaccount.folder)/.path" "$PROFILES_REF/${file##*/}"
  done < <(profile_files_by_depth)
  if git_at_least 2 36; then
    while IFS= read -r file; do
      while IFS= read -r pattern; do
        git config --global "includeIf.hasconfig:remote.*.url:$pattern.path" "$PROFILES_REF/${file##*/}"
      done < <(git config --file "$file" --get-all workaccount.remote || true)
    done < <(profile_files)
  else
    warn "Git is older than 2.36: profiles apply by folder only, not by remote."
    fix "$(if [ "$(uname)" = Darwin ]; then printf 'brew install git'; else printf 'upgrade git to 2.36 or later'; fi), then run: $CMD repair"
  fi
}

write_files() {
  mkdir -p "$PROFILES" "$DIR/bin" "$DIR/glab" "$DIR/template/hooks"
  chmod 700 "$DIR" "$DIR/glab"

  cat > "$DIR/bin/current-profile" <<'EOF'
#!/bin/sh
# Prints the settings file of the profile in effect in the current directory,
# or nothing. Git decides inside a repository; elsewhere the deepest matching
# folder does.
base="$HOME/.git-work-account/profiles"
name="$(git config workaccount.profile 2>/dev/null)"
if [ -z "$name" ]; then
  # Unlike the builtin, this prints the name as stored on a disk that ignores case.
  here="$(/bin/pwd -P)/"
  best=0
  for file in "$base"/*; do
    [ -f "$file" ] || continue
    folder="$(git config --file "$file" workaccount.folder)"
    [ -n "$folder" ] || continue
    case "$here" in
      "$folder/"*) if [ "${#folder}" -gt "$best" ]; then best="${#folder}"; name="${file##*/}"; fi ;;
    esac
  done
fi
if [ -n "$name" ] && [ -f "$base/$name" ]; then printf '%s\n' "$base/$name"; fi
EOF

  # gh and glab run with the account of the profile, and stop instead of
  # falling back to another account when that account is not available.
  cat > "$DIR/shell.sh" <<'EOF'
gac() { bash "$HOME/.git-work-account/bin/gac" "$@"; }

gh() {
  if [ "${1:-}" = auth ]; then
    command gh "$@" || return
    # These add credential settings after the profile rules, which must be last.
    case "${2:-}" in login|setup-git) gac repair >/dev/null ;; esac
    return
  fi
  local profile login token
  profile="$("$HOME/.git-work-account/bin/current-profile")"
  if [ -z "$profile" ]; then command gh "$@"; return; fi
  login="$(git config --file "$profile" workaccount.githublogin)"
  if [ -z "$login" ]; then
    echo "gh: profile ${profile##*/} has no GitHub account. Add one with: gac add" >&2
    return 1
  fi
  token="$(command gh auth token -h github.com -u "$login")" || {
    echo "gh: account $login is not logged in, run: gh auth login" >&2
    return 1
  }
  GH_TOKEN="$token" command gh "$@"
}

glab() {
  local profile
  profile="$("$HOME/.git-work-account/bin/current-profile")"
  if [ -z "$profile" ]; then
    command glab "$@" || return
    _gac_after_glab "$@"
    return
  fi
  if [ -z "$(git config --file "$profile" workaccount.gitlablogin)" ]; then
    echo "glab: profile ${profile##*/} has no GitLab account. Add one with: gac add" >&2
    return 1
  fi
  # The system keyring holds one token per host for all profiles, so newer
  # versions must be told to keep the token in the profile's own directory.
  if [ "${1:-} ${2:-}" = "auth login" ] &&
     command glab auth login --help 2>/dev/null | grep -- --insecure-storage >/dev/null; then
    set -- "$@" --insecure-storage
  fi
  env -u GITLAB_TOKEN -u GITLAB_ACCESS_TOKEN -u OAUTH_TOKEN \
    GLAB_CONFIG_DIR="$HOME/.git-work-account/glab/${profile##*/}" glab "$@" || return
  _gac_after_glab "$@"
}

# Like gh, a login may add credential settings after the profile rules.
_gac_after_glab() {
  if [ "${1:-} ${2:-}" = "auth login" ]; then gac repair >/dev/null; fi
}
EOF

  cat > "$DIR/bin/credential-helper" <<'EOF'
#!/bin/sh
# Git credential helper: credential-helper <github|gitlab|none> <profile> <operation>
# "none" is for a host on which the profile has no account.
conf="$HOME/.git-work-account/profiles/$2"
if [ "$3" != get ]; then cat >/dev/null; exit 0; fi

# Without quit, Git would go on to ask GIT_ASKPASS or the user, and could get
# another account.
refuse() { echo "git: $1" >&2; echo quit=1; exit 0; }

case "$1" in
  github)
    gh="$(git config --file "$conf" workaccount.gh)"
    token="$("$gh" auth token -h github.com -u "$(git config --file "$conf" workaccount.githublogin)")" &&
      answer="$(GH_TOKEN="$token" "$gh" auth git-credential get)" ;;
  gitlab)
    answer="$(env -u GITLAB_TOKEN -u GITLAB_ACCESS_TOKEN -u OAUTH_TOKEN \
      GLAB_CONFIG_DIR="$HOME/.git-work-account/glab/$2" \
      "$(git config --file "$conf" workaccount.glab)" auth git-credential get)" ;;
  *) refuse "profile $2 has no account for this server. Add one with: gac add" ;;
esac
case "$answer" in
  *password=?*) printf '%s\n' "$answer" ;;
  *) refuse "could not get the token of profile $2, run: gac check $2" ;;
esac
EOF

  # Runs after a clone (previous HEAD is all zeros) and writes the identity to
  # the repository itself, so it survives a move to another folder. Then it
  # deletes itself, to leave the place to hooks of other tools.
  cat > "$DIR/template/hooks/post-checkout" <<'EOF'
#!/bin/sh
# git-work-account
case "$1" in *[!0]*) exit 0 ;; esac
hook="$(git rev-parse --git-path hooks/post-checkout)"
if grep -qx '# git-work-account' "$hook" 2>/dev/null; then rm -f "$hook"; fi
profile="$(git config workaccount.profile)"
conf="$HOME/.git-work-account/profiles/$profile"
[ -n "$profile" ] && [ -f "$conf" ] || exit 0
git config --local user.email >/dev/null && exit 0
name="$(git config --file "$conf" user.name)"
email="$(git config --file "$conf" user.email)"
git config --local user.name "$name"
git config --local user.email "$email"
echo "git identity ($profile): $name <$email>"
EOF
  chmod +x "$DIR/bin/current-profile" "$DIR/bin/credential-helper" "$DIR/template/hooks/post-checkout"
}

# --- Verification -----------------------------------------------------------

github_login_of() { # github_login_of <gh> <token>
  GH_TOKEN="$2" "$1" api user --jq .login 2>/dev/null </dev/null || true
}

gitlab_login_of() { # gitlab_login_of <glab> <profile> <host>
  env -u GITLAB_TOKEN -u GITLAB_ACCESS_TOKEN -u OAUTH_TOKEN GLAB_CONFIG_DIR="$DIR/glab/$2" \
    "$1" api user --hostname "$3" 2>/dev/null </dev/null |
    grep -oE '"username": ?"[^"]*"' | head -1 | sed -E 's/.*"([^"]*)"$/\1/' || true
}

# The password Git itself would use for a host in the given repository.
git_password() { # git_password <repo> <host>
  printf 'protocol=https\nhost=%s\n\n' "$2" |
    GIT_TERMINAL_PROMPT=0 GIT_ASKPASS=false git -C "$1" credential fill 2>/dev/null |
    sed -n 's/^password=//p' || true
}

helper_password() { # helper_password <provider> <profile> <host>
  printf 'protocol=https\nhost=%s\n\n' "$3" |
    "$DIR/bin/credential-helper" "$1" "$2" get 2>/dev/null | sed -n 's/^password=//p' || true
}

check_https() { # check_https <label> <repo> <provider> <profile> <host> <login>
  local expected actual
  expected="$(helper_password "$3" "$4" "$5")"
  actual="$(git_password "$2" "$5")"
  if [ -n "$expected" ] && [ "$expected" = "$actual" ]; then ok "$1 push HTTPS: $6"
  else bad "$1 push HTTPS does not use account $6."; fix "$CMD repair"; return 1; fi
}

check_ssh() { # check_ssh <label> <repo> <host> <login> <key> <page to add a key>
  local command output got last
  command="${GIT_SSH_COMMAND:-$(git -C "$2" config core.sshCommand || echo ssh)}"
  output="$(sh -c "$command -o BatchMode=yes -o ConnectTimeout=10 -T git@${3%%:*}" 2>&1 </dev/null)" || true
  got="$(printf '%s\n' "$output" | sed -nE 's/^Hi ([^!]*)!.*/\1/p; s/^Welcome to GitLab, @([^!]*)!.*/\1/p')"
  if [ -z "$got" ]; then
    last="$(printf '%s\n' "$output" | tail -1)"
    warn "$1 push SSH: could not tell which account is used ($last)"
    case "$output" in
      *'Host key verification failed'*)
        fix "run: ssh -T git@${3%%:*} and type yes, then: $CMD check" ;;
      *'Permission denied'*)
        if [ -n "$5" ]; then
          fix "if the key has a passphrase, run: ssh-add $(quote "$5")"
          fix "if the key is not registered yet, run: ssh-keygen -y -f $(quote "$5") and paste the output into $6"
        else
          fix "if you need git@ URLs, run: $CMD add, enter this profile name again and fill in the SSH key"
        fi ;;
      *) fix "check your network/VPN, then run: $CMD check" ;;
    esac
  elif same_login "$got" "$4"; then ok "$1 push SSH: $got"
  else
    bad "$1 push SSH uses account $got, expected $4."
    fix "run: $CMD add, enter this profile name again and choose the SSH key of $4"
    return 1
  fi
}

check_profile() { # check_profile <file>
  local file="$1" profile folder email want got tmp repo login host cli token key glab_login failed=0
  profile="${file##*/}"
  folder="$(get "$file" workaccount.folder)"; email="$(get "$file" user.email)"
  key="$(get "$file" workaccount.sshkey)"
  # Formatted by Git, which trims characters such as a final dot from names.
  want="$(env -u GIT_AUTHOR_NAME -u GIT_AUTHOR_EMAIL git -c user.name="$(get "$file" user.name)" \
    -c user.email="$email" var GIT_AUTHOR_IDENT | sed 's/>.*/>/')"
  say "[$profile] $folder"
  if [ ! -d "$folder" ]; then
    bad "The folder no longer exists."
    fix "create it again: mkdir -p $(quote "$folder"), or change the folder: $CMD add, or remove the profile: $CMD remove $profile"
    return 1
  fi

  tmp="$(mktemp -d "$folder/.git-work-account-check.XXXXXX")" || return 1
  git init -q "$tmp" 2>/dev/null
  got="$(git -C "$tmp" var GIT_AUTHOR_IDENT 2>/dev/null | sed 's/>.*/>/')" || true
  if [ "$got" = "$want" ]; then ok "Commit: $got"
  else
    bad "Commits are made as '$got', expected '$want'."
    if [ -n "${GIT_AUTHOR_NAME:-}${GIT_AUTHOR_EMAIL:-}" ]; then fix "unset GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL"
    else fix "$CMD repair"; fi
    failed=1
  fi

  login="$(get "$file" workaccount.githublogin)"
  if [ -n "$login" ]; then
    cli="$(get "$file" workaccount.gh)"
    if [ -z "$cli" ]; then
      warn "GitHub: gh is not installed, so the account for PRs is not pinned."
      fix "$(install_hint gh https://cli.github.com), then: gh auth login, then: $CMD repair"
    elif ! token="$("$cli" auth token -h github.com -u "$login" 2>/dev/null)"; then
      if "$cli" auth token --help 2>/dev/null | grep -- --user >/dev/null; then
        bad "GitHub: gh is not logged in as $login."
        got="$("$cli" config get -h github.com user 2>/dev/null || true)"
        fix "gh auth login --hostname github.com (choose account $login in the browser)"
        if [ -n "$got" ]; then fix "then restore your default account: gh auth switch -u $got"; fi
        fix "finally: $CMD repair && $CMD check $profile"
      else
        bad "GitHub: gh is older than 2.40 and cannot select an account."
        fix "$(if [ "$(uname)" = Darwin ]; then printf 'brew upgrade gh'; else printf 'upgrade gh from https://cli.github.com'; fi), then: $CMD check $profile"
      fi
      failed=1
    else
      got="$(github_login_of "$cli" "$token")"
      if same_login "$got" "$login"; then ok "GitHub gh: $got"
      else
        bad "GitHub: could not verify account $login (expired token or no network)."
        fix "if the network is fine: gh auth login --hostname github.com (choose $login), then: $CMD repair && $CMD check $profile"
        failed=1
      fi
      check_https GitHub "$tmp" github "$profile" github.com "$login" || failed=1
    fi
    check_ssh GitHub "$tmp" github.com "$login" "$key" https://github.com/settings/ssh/new || failed=1
  fi

  login="$(get "$file" workaccount.gitlablogin)"
  if [ -n "$login" ]; then
    host="$(get "$file" workaccount.gitlabhost)"
    cli="$(get "$file" workaccount.glab)"
    if [ -z "$cli" ]; then
      warn "GitLab: glab is not installed, so the account for MRs is not pinned."
      fix "$(install_hint glab https://gitlab.com/gitlab-org/cli), then: $CMD repair, then: $CMD check $profile"
    else
      got="$(gitlab_login_of "$cli" "$profile" "$host")"
      # Only a terminal that has loaded shell.sh stores the login per profile.
      glab_login="open a new terminal and run: cd $(quote "$folder") && glab auth login --hostname $host && $CMD repair && $CMD check $profile"
      if [ -z "$got" ]; then
        bad "GitLab: could not verify $login (not logged in, expired token or no network)."
        fix "$glab_login"
        failed=1
      elif ! same_login "$got" "$login"; then
        bad "GitLab: glab is logged in as $got, expected $login."
        fix "$glab_login"
        failed=1
      else
        ok "GitLab glab: $got"
        check_https GitLab "$tmp" gitlab "$profile" "$host" "$login" || failed=1
      fi
    fi
    check_ssh GitLab "$tmp" "$host" "$login" "$key" "https://$host/-/user_settings/ssh_keys" || failed=1
  fi
  rm -rf "${tmp:?}"

  while IFS= read -r repo; do
    repo="${repo%/.git}"
    # Repositories of another profile are checked with that profile.
    [ "$(git -C "$repo" config workaccount.profile 2>/dev/null || true)" = "$profile" ] || continue
    got="$(git -C "$repo" config user.email || true)"
    if [ "$got" != "$email" ]; then
      warn "Repository uses another email: $repo ($got)"
      fix "ignore if intended; otherwise: git -C $(quote "$repo") config --local user.name $(quote "$(get "$file" user.name)") && git -C $(quote "$repo") config --local user.email $(quote "$email")"
    fi
  done < <(find "$folder" -maxdepth 4 -name node_modules -prune -o -name .git -prune -print 2>/dev/null)
  return "$failed"
}

check() { # check [profile]
  local file failed=0
  [ -n "$(profile_files)" ] || die "there are no profiles yet." "$CMD add"
  if [ -n "${1:-}" ]; then
    [ -f "$PROFILES/$1" ] || die "there is no profile '$1'." "list the profiles with: $CMD list"
    check_profile "$PROFILES/$1" || failed=1
    return "$failed"
  fi
  while IFS= read -r file; do
    check_profile "$file" || failed=1
  done < <(profile_files)
  return "$failed"
}

# --- Installation -----------------------------------------------------------

# Prints the remote patterns of organisations or groups, one per line.
remote_patterns() { # remote_patterns <host> <org...>
  local host="$1" org
  shift
  for org in "$@"; do
    printf '%s\n' "git@${host%%:*}:$org/**" "ssh://git@${host%%:*}/$org/**" \
      "ssh://git@${host%%:*}:*/$org/**" \
      "https://$host/$org/**" "https://*@$host/$org/**"
  done
}

check_conflicts() { # check_conflicts <profile> <folder> <patterns>
  local file other mine theirs pattern
  mine="$(lower "$2")"
  while IFS= read -r file; do
    if [ "${file##*/}" = "$1" ]; then continue; fi
    other="$(get "$file" workaccount.folder)"; theirs="$(lower "$other")"
    if [ "$mine" = "$theirs" ]; then die "the folder already belongs to profile ${file##*/}: $other" "edit that profile: $CMD add and enter ${file##*/}; or remove it: $CMD remove ${file##*/}"; fi
    while IFS= read -r pattern; do
      if [ -n "$pattern" ] && printf '%s\n' "$3" | grep -ixF -- "$pattern" >/dev/null; then
        die "remote $pattern already belongs to profile ${file##*/}." "remove that org/group from one of the two profiles with: $CMD add"
      fi
    done < <(git config --file "$file" --get-all workaccount.remote || true)
  done < <(profile_files)
}

# Points Git at the account's token, or at least at its username when the
# command line tool is missing.
write_credentials() { # write_credentials <file> <url> <provider> <profile> <cli> <login>
  # The empty value drops helpers configured earlier (keychain, other accounts).
  if [ -n "$5" ]; then
    git config --file "$1" "credential.$2.helper" ""
    git config --file "$1" --add "credential.$2.helper" "!\"\$HOME/.git-work-account/bin/credential-helper\" $3 $4"
  else
    git config --file "$1" "credential.$2.username" "$6"
  fi
}

# Patterns for whole hosts that are neither GitHub nor GitLab.
other_patterns() { # other_patterns <user@host or https://host...>
  local remote
  for remote in "$@"; do
    case "$remote" in
      https://*) printf '%s\n' "$remote/**" "https://*@${remote#https://}/**" ;;
      # A path may start with a slash or not: user@host:/A/b.git, user@host:A/b.git.
      *) printf '%s\n' "$remote:/**" "$remote:*/**" "ssh://$remote/**" "ssh://$remote:*/**" ;;
    esac
  done
}

# Reduces repository URLs to user@host or https://host, separated by spaces.
clean_remotes() {
  local remote rest list=''
  # shellcheck disable=SC2086
  for remote in $1; do
    case "$remote" in
      https://*) rest="${remote#https://}"; rest="${rest%%/*}"; remote="https://${rest##*@}" ;;
      *) remote="${remote#ssh://}"; remote="${remote%%/*}"; remote="${remote%%:*}" ;;
    esac
    list="$list${list:+ }$remote"
  done
  printf '%s' "$list"
}

# Remote patterns of a profile, from the answers stored in a settings file.
profile_patterns() { # profile_patterns <file>
  # The lists are validated when entered, so splitting on spaces is safe.
  # shellcheck disable=SC2046
  if [ -n "$(get "$1" workaccount.githublogin)" ]; then
    remote_patterns github.com $(get "$1" workaccount.githuborgs)
  fi
  # shellcheck disable=SC2046
  if [ -n "$(get "$1" workaccount.gitlablogin)" ]; then
    remote_patterns "$(get "$1" workaccount.gitlabhost)" $(get "$1" workaccount.gitlabgroups)
  fi
  # shellcheck disable=SC2046
  other_patterns $(get "$1" workaccount.otherremotes)
}

find_tool() { # find_tool <name> <path used so far>
  local path
  path="$(type -P "$1" || true)"
  if [ -z "$path" ] && [ -x "$2" ]; then path="$2"; fi
  printf '%s' "$path"
}

# Prints the credential URL of each account of a profile, one per line.
credential_urls() { # credential_urls <file>
  if [ -n "$(get "$1" workaccount.githublogin)" ]; then say https://github.com; fi
  if [ -n "$(get "$1" workaccount.gitlablogin)" ]; then say "https://$(get "$1" workaccount.gitlabhost)"; fi
}

# Writes a profile from the answers in <file>, which may be the installed
# profile itself: everything else in it is derived again.
write_profile() { # write_profile <file>
  local answers="$1" tmp key value profile login host cli ssh_command pattern file url
  profile="$(get "$answers" workaccount.profile)"
  tmp="$(mktemp "$DIR/new-profile.XXXXXX")"
  for key in user.name user.email workaccount.profile workaccount.folder workaccount.sshkey workaccount.otherremotes \
    workaccount.githublogin workaccount.githuborgs \
    workaccount.gitlablogin workaccount.gitlabhost workaccount.gitlabgroups; do
    value="$(get "$answers" "$key")"
    if [ -n "$value" ]; then git config --file "$tmp" "$key" "$value"; fi
  done
  login="$(get "$answers" workaccount.githublogin)"
  if [ -n "$login" ]; then
    cli="$(find_tool gh "$(get "$answers" workaccount.gh)")"
    if [ -n "$cli" ]; then git config --file "$tmp" workaccount.gh "$cli"; fi
    write_credentials "$tmp" https://github.com github "$profile" "$cli" "$login"
  fi
  login="$(get "$answers" workaccount.gitlablogin)"
  if [ -n "$login" ]; then
    host="$(get "$answers" workaccount.gitlabhost)"
    cli="$(find_tool glab "$(get "$answers" workaccount.glab)")"
    if [ -n "$cli" ]; then git config --file "$tmp" workaccount.glab "$cli"; fi
    write_credentials "$tmp" "https://$host" gitlab "$profile" "$cli" "$login"
    mkdir -p "$DIR/glab/$profile"
  fi
  # Git merges the settings of a surrounding folder's profile, so its accounts
  # must be refused where this profile has none.
  while IFS= read -r file; do
    while IFS= read -r url; do
      if credential_urls "$answers" | grep -xF -- "$url" >/dev/null ||
         git config --file "$tmp" "credential.$url.helper" >/dev/null; then continue; fi
      git config --file "$tmp" "credential.$url.helper" ""
      git config --file "$tmp" --add "credential.$url.helper" "!\"\$HOME/.git-work-account/bin/credential-helper\" none $profile"
    done < <(credential_urls "$file")
  done < <(profile_files)
  while IFS= read -r pattern; do
    if [ -n "$pattern" ]; then git config --file "$tmp" --add workaccount.remote "$pattern"; fi
  done < <(profile_patterns "$answers")
  # Always set, so that the key of another profile can never apply here. A
  # shared connection could belong to another account, hence no multiplexing.
  # ~/.ssh/config is not read, since the keys it names would be tried as well.
  # Unlike -i, IdentityFile does not fall back to the default keys when the file
  # is missing. UseKeychain exists on macOS only.
  key="$(get "$answers" workaccount.sshkey)"
  if [ -n "$key" ]; then
    ssh_command="ssh -F /dev/null -o 'IdentityFile=\"$key\"' -o IdentitiesOnly=yes -o ControlMaster=no -o ControlPath=none -o IgnoreUnknown=UseKeychain -o UseKeychain=yes"
  else
    ssh_command="$(git config --global core.sshCommand || echo ssh)"
  fi
  git config --file "$tmp" core.sshCommand "$ssh_command"
  mv "$tmp" "$PROFILES/$profile"
  if [ -z "$login" ]; then rm -rf "${DIR:?}/glab/${profile:?}"; fi # drops its token
}

# Each profile refuses the hosts of the others, so all are written together.
write_all_profiles() {
  local file
  while IFS= read -r file; do write_profile "$file"; done < <(profile_files)
}

version_of() { sed -nE 's/^VERSION=([0-9]+)$/\1/p' "$1" | head -1; }

# Keeps a copy of this script as the gac command.
store_self() {
  local tmp
  if [ "$0" -ef "$SELF" ]; then return; fi
  tmp="$(mktemp "$DIR/bin/new-gac.XXXXXX")"
  cat "$0" > "$tmp"
  chmod 755 "$tmp"
  mv "$tmp" "$SELF"
}

# Stops before anything changes when this file cannot replace the stored copy.
require_installable() {
  local installed
  [ -f "$0" ] && [ -n "$(version_of "$0")" ] ||
    die "the script must be run from a file." "download the file, then run: bash $SCRIPT_NAME"
  if [ -f "$SELF" ]; then
    installed="$(version_of "$SELF")"
    [ "${installed:-0}" -le "$VERSION" ] ||
      die "version $installed is installed, newer than this file (version $VERSION)." "use the installed version: $CMD add"
  fi
}

# Everything outside the profiles; safe to run again at any time.
install_system() {
  local template
  store_self
  rebuild_includes
  template="$(git config --global init.templateDir || true)"
  if [ -z "$template" ] || [ "$template" = "$TEMPLATE_REF" ]; then
    git config --global init.templateDir "$TEMPLATE_REF"
  else
    warn "init.templateDir is already set ($template), so clones will not get a local identity. The folder rules still apply."
    fix "optional; if you do not need the old template: git config --global --unset init.templateDir && $CMD repair"
  fi
  add_shell_line
}

# Applies this version to every profile without asking anything.
repair() {
  [ -n "$(profile_files)" ] || die "there are no profiles yet." "$CMD add"
  require_installable
  write_files
  write_all_profiles
  install_system
  say "Reinstalled gac version $VERSION and $(profile_files | wc -l | tr -d ' ') profile(s)."
}

fetch_source() { # fetch_source <source> <output file>
  local url="${1%%#*}" path="$SCRIPT_NAME"
  if [ -f "$1" ]; then cat "$1" > "$2"; return; fi
  case "$1" in *'#'*) path="${1#*#}" ;; esac
  # A named remote, so that the rules by remote choose the account.
  git init -q "$WORK/source" 2>/dev/null
  git -C "$WORK/source" remote add origin "$url"
  git -C "$WORK/source" fetch -q --depth 1 origin HEAD ||
    die "could not download from $url." "check the network and your read access with: git ls-remote $(quote "$url")"
  git -C "$WORK/source" show "FETCH_HEAD:$path" > "$2" 2>/dev/null ||
    die "repository $url has no file $path." "give the path: $CMD update $(quote "$url#path/to/$SCRIPT_NAME")"
}

update() { # update [source]
  local source="${1:-}" new="$WORK/$SCRIPT_NAME" version
  [ -f "$SELF" ] || die "gac is not installed yet." "bash $(quote "$0")"
  source="$(expand_home "$source")"
  if [ -f "$source" ]; then source="$(cd "$(dirname "$source")" && pwd -P)/${source##*/}"; fi
  if [ -z "$source" ]; then source="$(get "$SETTINGS" update.source)"; fi
  if [ -z "$source" ]; then source="$UPDATE_SOURCE"; fi
  [ -n "$source" ] || die "no update source is set." "$CMD update <Git URL or file path> (needed only once)"
  say "Update source: $source"
  fetch_source "$source" "$new"
  version="$(version_of "$new")"
  [ -n "$version" ] && bash -n "$new" 2>/dev/null ||
    die "the downloaded file is not a valid gac script; the installed version was kept." "tell the maintainer of the script, or use another source: $CMD update <other source>"
  [ "$version" -ge "$VERSION" ] ||
    die "the update source has version $version, older than the installed one ($VERSION); nothing was changed."
  if cmp -s "$new" "$SELF"; then
    say "Already up to date (version $VERSION)."
  else
    # The new version installs itself, so it can also change what it installs.
    bash "$new" repair || die "the update did not finish." "$CMD repair"
    say "Updated: version $VERSION -> $version. Open a new terminal to use it."
  fi
  if [ -n "${1:-}" ]; then git config --file "$SETTINGS" update.source "$source"; fi
}

install() {
  local profile file folder gh_login gh_orgs='' gl_login gl_host='' gl_groups='' others name email key answer
  local patterns value answers="$WORK/answers"
  require_installable
  say "Each company is one profile. Press Enter to accept the value in [ ], or enter - to clear it."
  if [ -n "$(profile_files)" ]; then say "Existing profiles: $(profile_files | sed 's#.*/##' | tr '\n' ' ')"; fi

  title "Project"
  ask_valid valid_profile profile "Profile name, your choice, no spaces (e.g. acme)" ""
  profile="$(lower "$profile")"
  file="$PROFILES/$profile"
  ask_valid valid_folder folder "Folder that holds this company's projects (e.g. ~/Projects/acme)" "$(get "$file" workaccount.folder)"
  folder="$(expand_home "$folder")"

  while :; do
    title "GitHub"
    gh_login="$(get "$file" workaccount.githublogin)"
    value=n; if [ -n "$gh_login" ] || [ ! -f "$file" ]; then value=y; fi
    ask_valid valid_yes_no answer "Does this company have repositories on github.com? (y/n)" "$value"
    if is_yes "$answer"; then
      say "  The username is the name in github.com/<username>, not an email."
      ask_valid valid_login gh_login "GitHub username (e.g. lan-acme)" "$gh_login"
      value="$(get "$file" workaccount.githuborgs)"
      say "  The org comes right after github.com/ in a repository URL: for github.com/Acme-Inc/web it is Acme-Inc."
      ask_valid valid_words gh_orgs "GitHub org, case-sensitive, separate several with spaces (Enter if none)" "$value"
    else
      gh_login=''
    fi

    title "GitLab"
    gl_login="$(get "$file" workaccount.gitlablogin)"
    value=n; if [ -n "$gl_login" ]; then value=y; fi
    ask_valid valid_yes_no answer "Does this company have repositories on GitLab, including a self-hosted one? (y/n)" "$value"
    if is_yes "$answer"; then
      value="$(get "$file" workaccount.gitlabhost)"
      say "  The address is the domain in a repository URL: for git@gitlab.example.com:team/web.git it is gitlab.example.com."
      ask_valid valid_host gl_host "GitLab address" "${value:-gitlab.com}"
      gl_host="$(clean_host "$gl_host")"
      say "  The username comes after the @ on your GitLab profile page; it is not an email."
      ask_valid valid_login gl_login "GitLab username (e.g. lan.nguyen)" "$gl_login"
      say "  The group comes right after the address in a repository URL: in the example above it is team."
      ask_valid valid_words gl_groups "GitLab group, case-sensitive, separate several with spaces (Enter if none)" "$(get "$file" workaccount.gitlabgroups)"
    else
      gl_login=''
    fi
    if [ -n "$gh_login$gl_login" ]; then break; fi
    say "  At least one GitHub or GitLab account is needed, please try again."
  done

  title "Other Git servers"
  say "  Only needed if the company has repositories elsewhere, such as Backlog or Bitbucket. Paste the URL of any repository there."
  ask_valid valid_remotes others "Repository URL, separate several servers with spaces (Enter if none)" "$(get "$file" workaccount.otherremotes)"
  others="$(clean_remotes "$others")"

  title "Commit"
  value="$(get "$file" user.name)"
  ask_valid valid_name name "Name shown in commits" "${value:-${gh_login:-$gl_login}}"
  ask_valid valid_email email "Email shown in commits (e.g. name@example.com)" "$(get "$file" user.email)"

  title "SSH key"
  say "  The path to a private key file (no .pub), used when a repository URL starts with git@."
  say "  With a key, Git ignores ~/.ssh/config in this profile. Press Enter instead if you need that file (ProxyJump, Host alias)."
  ask_valid valid_key key "SSH key path (e.g. ~/.ssh/id_acme, Enter if unused)" "$(get "$file" workaccount.sshkey)"
  key="$(expand_home "$key")"

  say ""
  say "  Profile : $profile"
  say "  Folder  : $folder"
  if [ -n "$gh_login" ]; then say "  GitHub  : $gh_login (org: ${gh_orgs:-none})"; fi
  if [ -n "$gl_login" ]; then say "  GitLab  : $gl_login @ $gl_host (group: ${gl_groups:-none})"; fi
  if [ -n "$others" ]; then say "  Others  : $others"; fi
  say "  Commit  : $name <$email>"
  say "  SSH key : ${key:-the default key of this machine}"
  ask answer "Is this correct? (y/n)" ""
  case "$answer" in y|Y|yes) ;; *) die "cancelled, nothing was changed." "run it again and answer y at the last step" ;; esac

  set_answer() { if [ -n "$2" ]; then git config --file "$answers" "$1" "$2"; fi; }
  set_answer user.name "$name"
  set_answer user.email "$email"
  set_answer workaccount.profile "$profile"
  set_answer workaccount.sshkey "$key"
  set_answer workaccount.otherremotes "$others"
  if [ -n "$gh_login" ]; then
    set_answer workaccount.githublogin "$gh_login"
    set_answer workaccount.githuborgs "$gh_orgs"
  fi
  if [ -n "$gl_login" ]; then
    set_answer workaccount.gitlablogin "$gl_login"
    set_answer workaccount.gitlabhost "$gl_host"
    set_answer workaccount.gitlabgroups "$gl_groups"
  fi
  patterns="$(profile_patterns "$answers")"
  if [ -d "$folder" ]; then folder="$(cd "$folder" && /bin/pwd -P)"; fi
  case "$folder" in /|"$HOME"|"$HOME/"|"$(cd "$HOME" && /bin/pwd -P)") die "the whole HOME folder or / cannot be used, choose a separate folder." ;; esac
  # Checked before creating the folder, and again on its resolved path.
  check_conflicts "$profile" "$folder" "$patterns"
  mkdir -p "$folder"
  folder="$(cd "$folder" && /bin/pwd -P)"
  check_conflicts "$profile" "$folder" "$patterns"
  set_answer workaccount.folder "$folder"

  if [ -f "$HOME/.gitconfig" ] && [ ! -f "$HOME/.gitconfig.before-work-account" ]; then
    cp "$HOME/.gitconfig" "$HOME/.gitconfig.before-work-account"
  fi
  write_files
  write_profile "$answers"
  write_all_profiles
  install_system

  say ""
  say "Installed. Open a new terminal to use $CMD, gh and glab."
  say ""
  check "$profile"
}

list() {
  local file
  [ -n "$(profile_files)" ] || { say "There are no profiles yet."; return; }
  while IFS= read -r file; do
    say "[${file##*/}] $(get "$file" workaccount.folder)"
    say "  Commit: $(get "$file" user.name) <$(get "$file" user.email)>"
    if [ -n "$(get "$file" workaccount.githublogin)" ]; then say "  GitHub: $(get "$file" workaccount.githublogin)"; fi
    if [ -n "$(get "$file" workaccount.gitlablogin)" ]; then say "  GitLab: $(get "$file" workaccount.gitlablogin) @ $(get "$file" workaccount.gitlabhost)"; fi
  done < <(profile_files)
}

remove() { # remove <profile>|--all
  local target="${1:-}"
  case "$target" in
    '')    die "the profile name is missing." "$CMD remove <profile>, or remove everything: $CMD remove --all" ;;
    --all) ;;
    *)     [[ "$target" =~ ^[A-Za-z0-9][A-Za-z0-9_-]*$ ]] && [ -f "$PROFILES/$target" ] || die "there is no profile '$target'." "list the profiles with: $CMD list"
           rm -f "${PROFILES:?}/${target:?}"
           rm -rf "${DIR:?}/glab/${target:?}" ;;
  esac
  if [ "$target" != --all ] && [ -n "$(profile_files)" ]; then
    write_all_profiles
    rebuild_includes
    say "Removed profile $target."
  else
    remove_includes
    if [ "$(git config --global init.templateDir || true)" = "$TEMPLATE_REF" ]; then
      git config --global --unset init.templateDir
    fi
    remove_shell_line
    rm -rf "${HOME:?}/.git-work-account"
    say "Removed everything."
  fi
  say "Cloned repositories keep user.name/user.email in their local config."
}

usage() {
  cat <<EOF
gac version $VERSION - pins Git, GitHub and GitLab accounts to folders.

  $CMD add                Add a profile, or edit one by entering its name again
  $CMD list               List the profiles
  $CMD check [profile]    Check that the right accounts are used, and how to fix them
  $CMD repair             Reinstall from the saved answers, without asking again
  $CMD update [source]    Update to the latest version, keeping the profiles
  $CMD remove <profile>   Remove a profile (--all removes everything)
  $CMD help               Show this help
EOF
}

main() {
  local command="${1:-}"
  CMD="$(gac_command)"
  command -v git >/dev/null ||
    die "git is not installed." "$(if [ "$(uname)" = Darwin ]; then printf 'xcode-select --install'; else printf 'install git with your package manager'; fi)"
  WORK="$(mktemp -d)"
  trap 'rm -rf "${WORK:?}"' EXIT
  if [ -z "$command" ]; then
    # The downloaded file starts the setup; the installed command explains itself.
    if [ "$0" -ef "$SELF" ]; then command=help; else command=add; fi
  fi
  case "${command#--}" in
    add)              install ;;
    list)             list ;;
    check)            check "${2:-}" ;;
    repair)           repair ;;
    update)           update "${2:-}" ;;
    remove|uninstall) remove "${2:-}" ;;
    help)             usage ;;
    *)                die "unknown command: $command" "see the commands with: $CMD help" ;;
  esac
}

# On one line and last, so Bash has read the whole file before it runs: the file
# may be replaced or deleted meanwhile.
main "$@"; exit
