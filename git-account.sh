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
VERSION=3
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

# Colours only for a terminal; https://no-color.org turns them off.
BOLD='' DIM='' RED='' GREEN='' YELLOW='' CYAN='' RESET=''
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-dumb}" != dumb ]; then
  BOLD=$'\033[1m' DIM=$'\033[2m' RED=$'\033[31m' GREEN=$'\033[32m' YELLOW=$'\033[33m' CYAN=$'\033[36m' RESET=$'\033[0m'
fi

say()  { printf '%s\n' "$*"; }
ok()   { printf '  %s✓%s %s\n' "$GREEN" "$RESET" "$*"; }
warn() { printf '  %s!%s %s\n' "$YELLOW" "$RESET" "$*"; }
bad()  { printf '  %s✗ %s%s\n' "$RED" "$*" "$RESET"; }
fix()  { printf '    Fix: %s%s%s\n' "$CYAN" "$*" "$RESET"; }
title() { printf '%s%s%s  %s%s%s\n' "$BOLD" "$1" "$RESET" "$DIM" "$2" "$RESET"; } # title <profile> <folder>
die()  { # die <message> [how to fix]
  printf '%sError: %s%s\n' "$RED" "$1" "$RESET" >&2
  if [ -n "${2:-}" ]; then printf 'Fix: %s%s%s\n' "$CYAN" "$2" "$RESET" >&2; fi
  exit 1
}
quote() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; } # for commands shown to the user
install_hint() { # install_hint <tool> <web page>
  if [ "$(uname)" = Darwin ]; then printf 'brew install %s' "$1"; else printf 'install %s from %s' "$1" "$2"; fi
}

# Never "| grep -q" in this script: it exits on the first match, which can break
# the pipe for the writer, and pipefail then reports a match as a failure.

# Text is handled as bytes: names in old encodings would stop these tools.
sed()  { LC_ALL=C command sed "$@"; }
sort() { LC_ALL=C command sort "$@"; }
uniq() { LC_ALL=C command uniq "$@"; }
awk()  { LC_ALL=C command awk "$@"; }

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

# Shows a path the way people type it.
tilde() { case "$1" in "$HOME"/*) printf '~/%s' "${1#"$HOME"/}" ;; *) printf '%s' "$1" ;; esac; }

choose() { # choose <variable> <title> <default number or ''> <option...>; sets the number
  local choose_name="$1" choose_title="$2" choose_default="$3" choose_input choose_i=0 choose_option
  shift 3
  say ""
  say "$BOLD$choose_title$RESET"
  for choose_option in "$@"; do choose_i=$((choose_i + 1)); say "  $choose_i) $choose_option"; done
  while :; do
    ask choose_input "Choose" "$choose_default"
    if [[ "$choose_input" =~ ^[0-9]{1,3}$ ]] && [ "$choose_input" -ge 1 ] && [ "$choose_input" -le "$#" ]; then break; fi
    say "  Enter a number from 1 to $#."
  done
  printf -v "$choose_name" '%s' "$choose_input"
}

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

valid_confirm() { case "$1" in y|Y|yes|n|N|no|e|E|edit) ;; *) say "enter y, n or e." ;; esac; }
valid_profile() { [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9_-]*$ ]] || say "use only letters a-z, digits, - and _."; }
valid_login() {
  case "$1" in
    '')    say "this cannot be empty." ;;
    *@*)   say "this is an email; please enter the username." ;;
    */*)   say "this is a path; please enter the username." ;;
    *)     [[ "$1" =~ ^[A-Za-z0-9_][A-Za-z0-9._-]*$ ]] || say "this is not a valid username." ;;
  esac
}
valid_optional_login() { if [ -n "$1" ]; then valid_login "$1"; fi; }
valid_words() { local re='^[A-Za-z0-9._/ -]*$'; [[ "$1" =~ $re ]] || say "enter only the org/group name, not the whole URL."; }
valid_host()  { [[ "$(clean_host "$1")" =~ ^[a-z0-9][a-z0-9.-]*(:[0-9]+)?$ ]] || say "enter only the domain, e.g. gitlab.com."; }
valid_remotes() {
  local remote re='^(https://|[A-Za-z0-9._-]+@)[A-Za-z0-9][A-Za-z0-9.-]*(:[0-9]+)?$'
  # Checked before the unquoted expansion below, which would expand * and ?.
  case "$1" in *[\*\?\[\]]*) say "the characters * ? [ ] are not allowed."; return ;; esac
  for remote in $(clean_remotes "$1"); do
    if ! [[ "$remote" =~ $re ]]; then say "paste a repository URL that starts with https:// or user@host:"; return; fi
    case "$(lower "$remote")" in
      *@github.com|*//github.com|*@gitlab.com|*//gitlab.com) say "enter other servers only, not GitHub or GitLab."; return ;;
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
    /*) if [ -d "$path" ]; then path="$(cd "$path" && /bin/pwd -P)"; fi
        # HOME itself, or a folder that contains it, would cover every repository.
        case "$(cd "$HOME" && /bin/pwd -P)/" in "${path%/}"/*) say "choose a folder inside your home folder." ;; esac ;;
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

valid_gitlab_key() { if [ "$1" != default ]; then valid_key "$1"; fi; }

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
  mkdir -p "$PROFILES" "$DIR/bin" "$DIR/glab" "$DIR/ssh" "$DIR/template/hooks"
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
    echo "gh: profile ${profile##*/} has no GitHub account. Add one with: gac edit ${profile##*/}" >&2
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
    echo "glab: profile ${profile##*/} has no GitLab account. Add one with: gac edit ${profile##*/}" >&2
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
  *) refuse "profile $2 has no account for this server. Add one with: gac edit $2" ;;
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

glab_in() { # glab_in <config directory or '' for the default> <glab> <argument...>
  local dir="$1"
  shift
  if [ -n "$dir" ]; then
    env -u GITLAB_TOKEN -u GITLAB_ACCESS_TOKEN -u OAUTH_TOKEN GLAB_CONFIG_DIR="$dir" "$@"
  else
    env -u GITLAB_TOKEN -u GITLAB_ACCESS_TOKEN -u OAUTH_TOKEN "$@"
  fi
}

gitlab_login_of() { # gitlab_login_of <glab> <config directory> <host>
  glab_in "$2" "$1" api user --hostname "$3" 2>/dev/null </dev/null |
    grep -oE '"username": ?"[^"]*"' | sed -nE '1s/.*"([^"]*)"$/\1/p' || true
}

ssh_with_key() { # ssh_with_key <key>; for trying a key without any configuration
  # Unlike -i, IdentityFile does not fall back to the default keys when the file
  # is missing. A shared connection could belong to another account, hence no
  # multiplexing. UseKeychain exists on macOS only.
  printf '%s' "ssh -F /dev/null -o 'IdentityFile=\"$1\"' -o IdentitiesOnly=yes -o ControlMaster=no -o ControlPath=none -o IgnoreUnknown=UseKeychain -o UseKeychain=yes"
}
default_ssh() { git config --global core.sshCommand || echo ssh; }

ssh_greeting() { # ssh_greeting <ssh command> <host>
  sh -c "$1 -o BatchMode=yes -o ConnectTimeout=10 -T git@${2%%:*}" 2>&1 </dev/null || true
}
ssh_account() { sed -nE 's/^Hi ([^!]*)!.*/\1/p; s/^Welcome to GitLab, @([^!]*)!.*/\1/p'; }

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
  if [ -n "$expected" ] && [ "$expected" = "$actual" ]; then ok "$1 push over HTTPS: $6"
  else bad "$1 push over HTTPS does not use $6."; fix "$CMD repair"; return 1; fi
}

check_ssh() { # check_ssh <label> <repo> <host> <login> <key> <page to add a key> <profile>
  local command output got
  command="${GIT_SSH_COMMAND:-$(git -C "$2" config core.sshCommand || echo ssh)}"
  output="$(ssh_greeting "$command" "$3")"
  got="$(printf '%s\n' "$output" | ssh_account)"
  if [ -n "$got" ] && same_login "$got" "$4"; then ok "$1 push over SSH: $got"; return; fi
  if [ -n "$got" ]; then
    bad "$1 push over SSH uses $got, not $4."
    fix "$CMD login $7"
    return 1
  fi
  case "$output" in
    *'Host key verification failed'*)
      warn "$1 SSH: this machine has not connected to ${3%%:*} yet."
      fix "ssh -T git@${3%%:*}   (type yes), then: $CMD login $7" ;;
    *'Permission denied'*)
      if [ -n "$5" ]; then
        warn "$1 SSH: the server did not accept the key."
        fix "if the key has a passphrase: ssh-add $(quote "$5")"
        fix "if the key is new: ssh-keygen -y -f $(quote "$5"), then paste the output into $6"
      else
        warn "$1 SSH is not set up. Ignore this if you only use https:// URLs."
        fix "$CMD login $7"
      fi ;;
    *)
      warn "$1 SSH: no answer from ${3%%:*}."
      fix "check your network or VPN, then: $CMD check $7" ;;
  esac
}

# The parts of a check. Each one runs in the background and returns 1 on errors.
check_commit() { # check_commit <file> <repo>
  local want got
  # Formatted by Git, which trims characters such as a final dot from names.
  want="$(env -u GIT_AUTHOR_NAME -u GIT_AUTHOR_EMAIL git -c user.name="$(get "$1" user.name)" \
    -c user.email="$(get "$1" user.email)" var GIT_AUTHOR_IDENT | sed 's/>.*/>/')"
  got="$(git -C "$2" var GIT_AUTHOR_IDENT 2>/dev/null | sed 's/>.*/>/')" || true
  if [ "$got" = "$want" ]; then ok "Commit: $got"; return; fi
  bad "Commits are made as '$got', expected '$want'."
  if [ -n "${GIT_AUTHOR_NAME:-}${GIT_AUTHOR_EMAIL:-}" ]; then fix "unset GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL"
  else fix "$CMD repair"; fi
  return 1
}

check_github() { # check_github <file> <repo>
  local file="$1" tmp="$2" profile="${1##*/}" login cli token got failed=0
  login="$(get "$file" workaccount.githublogin)"
  if [ -n "$login" ]; then
    cli="$(get "$file" workaccount.gh)"
    if [ -z "$cli" ]; then
      warn "GitHub: gh is not installed, so PRs could use another account."
      fix "$(install_hint gh https://cli.github.com), then: $CMD login $profile"
    elif ! token="$("$cli" auth token -h github.com -u "$login" 2>/dev/null)"; then
      if "$cli" auth token --help 2>/dev/null | grep -- --user >/dev/null; then
        bad "GitHub: not logged in as $login."
        fix "$CMD login $profile"
      else
        bad "GitHub: gh is too old (2.40 or later is needed)."
        fix "$(if [ "$(uname)" = Darwin ]; then printf 'brew upgrade gh'; else printf 'upgrade gh from https://cli.github.com'; fi)"
      fi
      failed=1
    else
      got="$(github_login_of "$cli" "$token")"
      if same_login "$got" "$login"; then ok "GitHub: $got"
      else
        bad "GitHub: could not confirm $login. The login expired, or there is no network."
        fix "$CMD login $profile"
        failed=1
      fi
      check_https GitHub "$tmp" github "$profile" github.com "$login" || failed=1
    fi
  fi

  return "$failed"
}

check_github_ssh() { # check_github_ssh <file> <repo>
  local login
  login="$(get "$1" workaccount.githublogin)"
  if [ -z "$login" ]; then return; fi
  check_ssh GitHub "$2" github.com "$login" "$(get "$1" workaccount.sshkey)" https://github.com/settings/ssh/new "${1##*/}"
}

check_gitlab() { # check_gitlab <file> <repo>
  local file="$1" tmp="$2" profile="${1##*/}" login host cli got failed=0
  login="$(get "$file" workaccount.gitlablogin)"
  if [ -n "$login" ]; then
    host="$(get "$file" workaccount.gitlabhost)"
    cli="$(get "$file" workaccount.glab)"
    if [ -z "$cli" ]; then
      warn "GitLab: glab is not installed, so MRs could use another account."
      fix "$(install_hint glab https://gitlab.com/gitlab-org/cli), then: $CMD login $profile"
    else
      got="$(gitlab_login_of "$cli" "$DIR/glab/$profile" "$host")"
      if [ -n "$got" ] && same_login "$got" "$login"; then
        ok "GitLab: $got"
        check_https GitLab "$tmp" gitlab "$profile" "$host" "$login" || failed=1
      else
        if [ -n "$got" ]; then bad "GitLab: logged in as $got, not $login."
        else bad "GitLab: could not confirm $login. Not logged in, or no network."; fi
        fix "$CMD login $profile"
        failed=1
      fi
    fi
  fi
  return "$failed"
}

check_gitlab_ssh() { # check_gitlab_ssh <file> <repo>
  local login host
  login="$(get "$1" workaccount.gitlablogin)"; host="$(get "$1" workaccount.gitlabhost)"
  if [ -z "$login" ]; then return; fi
  check_ssh GitLab "$2" "$host" "$login" "$(gitlab_key "$(get "$1" workaccount.sshkey)" "$(get "$1" workaccount.gitlabsshkey)")" \
    "https://$host/-/user_settings/ssh_keys" "${1##*/}"
}

# Lists the repositories that set an email of their own.
check_repositories() { # check_repositories <file>
  local profile="${1##*/}" folder email repo got path width=0 i count paths=() emails=()
  folder="$(get "$1" workaccount.folder)"; email="$(get "$1" user.email)"
  while IFS= read -r repo; do
    repo="${repo%/.git}"
    # Repositories of another profile are checked with that profile.
    [ "$(git -C "$repo" config workaccount.profile 2>/dev/null || true)" = "$profile" ] || continue
    got="$(git -C "$repo" config user.email || true)"
    if [ "$got" = "$email" ]; then continue; fi
    path="${repo#"$folder"/}"; if [ "$repo" = "$folder" ]; then path="$(tilde "$repo")"; fi
    path="$(printf '%s' "$path" | LC_ALL=C tr -d '[:cntrl:]')"
    paths+=("$path"); emails+=("$(printf '%s' "$got" | LC_ALL=C tr -d '[:cntrl:]')")
    if [ "${#path}" -gt "$width" ]; then width="${#path}"; fi
  done < <(find "$folder" -maxdepth 4 \( -name node_modules -o -name '.git-work-account-check.*' \) -prune -o -name .git -prune -print 2>/dev/null | sort)
  count="${#paths[@]}"
  if [ "$count" = 0 ]; then return; fi
  if [ "$count" = 1 ]; then warn "1 repository uses its own email. Fine if intended:"
  else warn "$count repositories use their own email. Fine if intended:"; fi
  for ((i = 0; i < count; i++)); do printf '      %-*s  %s\n' "$width" "${paths[i]}" "${emails[i]}"; done
  say "    To use the profile's email instead, run this inside the repository:"
  say "      ${CYAN}git config --unset user.name; git config --unset user.email$RESET"
}

# Servers take most of the time, so everything runs at once and is printed in order.
check_files() { # check_files <file...>
  local file folder out part tmp failed=0 first=1
  if [ -t 1 ]; then printf '%sChecking...%s' "$DIM" "$RESET"; fi
  for file in "$@"; do
    out="$WORK/check/${file##*/}"; folder="$(get "$file" workaccount.folder)"
    rm -rf "${out:?}"; mkdir -p "$out"
    [ -d "$folder" ] || continue
    # The rules depend on the folder, so they are tried in a repository inside it.
    tmp="$(mktemp -d "$folder/.git-work-account-check.XXXXXX")" || die "cannot write to $(tilde "$folder")."
    CHECK_REPOS+=("$tmp")
    git init -q "$tmp" 2>/dev/null
    for part in commit github github_ssh gitlab gitlab_ssh; do
      { "check_$part" "$file" "$tmp" > "$out/$part" 2>&1 || : > "$out/failed"; } &
    done
    { check_repositories "$file" > "$out/repositories" 2>&1 || : > "$out/failed"; } &
  done
  wait
  remove_check_repos
  if [ -t 1 ]; then printf '\r\033[K'; fi
  for file in "$@"; do
    out="$WORK/check/${file##*/}"; folder="$(get "$file" workaccount.folder)"
    if [ -n "$first" ]; then first=''; else say ""; fi
    title "${file##*/}" "$(tilde "$folder")"
    if [ ! -f "$out/commit" ]; then
      bad "The folder no longer exists."
      fix "$CMD edit ${file##*/}   (or: $CMD remove ${file##*/})"
      failed=1; continue
    fi
    for part in commit github github_ssh gitlab gitlab_ssh repositories; do cat "$out/$part"; done
    if [ -f "$out/failed" ]; then failed=1; fi
  done
  return "$failed"
}
CHECK_REPOS=()
remove_check_repos() {
  local repo
  for repo in ${CHECK_REPOS[@]+"${CHECK_REPOS[@]}"}; do rm -rf "${repo:?}"; done
  CHECK_REPOS=()
}

check() { # check [profile]
  local file files=()
  [ -n "$(profile_files)" ] || die "there are no profiles yet." "$CMD add"
  if [ -n "${1:-}" ]; then
    [ -f "$PROFILES/$1" ] || die "there is no profile '$1'." "list the profiles with: $CMD list"
    files=("$PROFILES/$1")
  else
    while IFS= read -r file; do files+=("$file"); done < <(profile_files)
  fi
  check_files "${files[@]}"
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
    if [ "$mine" = "$theirs" ]; then die "the folder already belongs to profile ${file##*/}: $other" "$CMD edit ${file##*/}"; fi
    while IFS= read -r pattern; do
      if [ -n "$pattern" ] && printf '%s\n' "$3" | grep -ixF -- "$pattern" >/dev/null; then
        die "remote $pattern already belongs to profile ${file##*/}." "remove that org/group from one of them: $CMD edit ${file##*/}"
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

# Prints the key for GitLab: its own, or the one of the profile. "default" means
# that GitLab works without a key of its own.
gitlab_key() { # gitlab_key <key> <GitLab key>
  case "$2" in default) ;; '') printf '%s' "$1" ;; *) printf '%s' "$2" ;; esac
}

# Writes the SSH settings of a profile that has keys. ~/.ssh/config is not read
# for the profile's own servers, since the keys it names would be tried as well;
# it still applies to every other server and to Host aliases.
write_ssh_config() { # write_ssh_config <profile file>
  local key gl_key gl_host='' hosts='' own server
  key="$(get "$1" workaccount.sshkey)"
  if [ -n "$(get "$1" workaccount.gitlablogin)" ]; then
    gl_host="$(get "$1" workaccount.gitlabhost)"; gl_host="${gl_host%%:*}"
    gl_key="$(gitlab_key "$key" "$(get "$1" workaccount.gitlabsshkey)")"
    # The server to use where port 22 is blocked.
    if [ "$gl_host" = gitlab.com ]; then gl_host='gitlab.com,altssh.gitlab.com'; fi
    if [ -z "$gl_key" ]; then gl_host=''; fi
  fi
  if [ -n "$key" ]; then
    if [ -n "$(get "$1" workaccount.githublogin)" ]; then hosts='github.com,*.github.com'; fi
    for server in $(get "$1" workaccount.otherremotes); do
      case "$server" in https://*) ;; *) server="${server##*@}"; hosts="$hosts${hosts:+,}${server%%:*}" ;; esac
    done
  fi
  own="$hosts${hosts:+${gl_host:+,}}$gl_host"
  # "Match host" ignores case, unlike "Host".
  if [ -n "$hosts" ]; then say "Match host \"$hosts\""; say "  IdentityFile \"$key\""; fi
  if [ -n "$gl_host" ]; then say "Match host \"$gl_host\""; say "  IdentityFile \"$gl_key\""; fi
  if [ -n "$own" ]; then
    say "Match host \"$own\""
    say "  IdentitiesOnly yes"
    # A shared connection could belong to another account.
    say "  ControlMaster no"
    say "  ControlPath none"
    # Only the ssh of macOS knows this, and others stop at an unknown option, even
    # for servers that the block does not apply to.
    if ssh -o UseKeychain=yes -G localhost >/dev/null 2>&1 </dev/null; then say "  UseKeychain yes"; fi
  fi
  say "Match host \"*${own:+,!${own//,/,!}}\""
  say "  Include ~/.ssh/config"
  say "  Include /etc/ssh/ssh_config"
}

# Writes a profile from the answers in <file>, which may be the installed
# profile itself: everything else in it is derived again.
write_profile() { # write_profile <file> <credential URLs of all profiles>
  local answers="$1" tmp key value profile login host cli ssh_command pattern own url
  profile="$(get "$answers" workaccount.profile)"
  tmp="$(mktemp "$DIR/new-profile.XXXXXX")"
  for key in user.name user.email workaccount.profile workaccount.folder workaccount.sshkey workaccount.gitlabsshkey workaccount.otherremotes \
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
  own="$(credential_urls "$answers")"
  while IFS= read -r url; do
    if [ -z "$url" ] || printf '%s\n' "$own" | grep -xF -- "$url" >/dev/null; then continue; fi
    git config --file "$tmp" "credential.$url.helper" ""
    git config --file "$tmp" --add "credential.$url.helper" "!\"\$HOME/.git-work-account/bin/credential-helper\" none $profile"
  done <<< "$2"
  while IFS= read -r pattern; do
    if [ -n "$pattern" ]; then git config --file "$tmp" --add workaccount.remote "$pattern"; fi
  done < <(profile_patterns "$answers")
  # Always set, so that the key of another profile can never apply here.
  if [ -n "$(get "$answers" workaccount.sshkey)" ] ||
     [ -n "$(gitlab_key '' "$(get "$answers" workaccount.gitlabsshkey)")" ]; then
    write_ssh_config "$answers" > "$DIR/ssh/$profile"
    ssh_command="ssh -F \"\$HOME/.git-work-account/ssh/$profile\""
  else
    rm -f "${DIR:?}/ssh/${profile:?}"
    ssh_command="$(default_ssh)"
  fi
  git config --file "$tmp" core.sshCommand "$ssh_command"
  mv "$tmp" "$PROFILES/$profile"
  if [ -z "$login" ]; then rm -rf "${DIR:?}/glab/${profile:?}"; fi # drops its token
}

# Each profile refuses the hosts of the others, so all are written together.
all_credential_urls() {
  local file
  while IFS= read -r file; do credential_urls "$file"; done < <(profile_files) | sort -u
}
write_all_profiles() {
  local file urls
  urls="$(all_credential_urls)"
  while IFS= read -r file; do write_profile "$file" "$urls"; done < <(profile_files)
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
      die "version $installed is installed, newer than this file (version $VERSION)." "$CMD add"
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

# --- Detection ---------------------------------------------------------------

# Splits a remote URL into "<ssh|https> <user@host> <host> <org> <alias>"; prints
# nothing for local paths and for anything unusual.
parse_url() { # parse_url <url>
  local kind=ssh rest server host path alias=- re='^[A-Za-z0-9][A-Za-z0-9.-]*(:[0-9]+)?$'
  case "$1" in
    https://*) kind=https; rest="${1#https://}"; server="${rest%%/*}"; path="${rest#*/}" ;;
    ssh://*)   rest="${1#ssh://}"; server="${rest%%/*}"; server="${server%:*}"; path="${rest#*/}" ;;
    *://*|/*|.*) return ;;
    *@*:*)     server="${1%%:*}"; path="${1#*:}" ;;
    *) return ;;
  esac
  host="$(lower "${server##*@}")"
  path="${path#/}"
  [[ "$host" =~ $re ]] || return 0
  # A name without a dot is an alias from ~/.ssh/config.
  if [ "$kind" = ssh ]; then
    case "$host" in *.*) ;; *) alias="$host"; host="$(ssh -G "$host" 2>/dev/null </dev/null | sed -n 's/^hostname //p' | sed -n 1p || true)" ;; esac
  fi
  # The servers to use where port 22 is blocked.
  case "$host" in ssh.github.com) host=github.com ;; altssh.gitlab.com) host=gitlab.com ;; esac
  [[ "$host" =~ $re && "${path%%/*}" =~ ^[A-Za-z0-9._-]+$ && "${server%%@*}" =~ ^[A-Za-z0-9._:-]+$ ]] || return 0
  printf '%s\t%s\t%s\t%s\t%s' "$kind" "${server%%@*}@$host" "$host" "${path%%/*}" "$alias"
}

# Reads the repositories of a folder into $WORK/remotes (as parse_url, plus the
# number of the repository) and $WORK/identities, leaving out those that belong to a profile further down.
scan_folder() { # scan_folder <folder>
  local folder="$1" repo file inner skip url name email parsed kind number=0
  : > "$WORK/remotes"; : > "$WORK/identities"; : > "$WORK/repositories"
  while IFS= read -r repo; do
    repo="${repo%/.git}"
    skip=''
    while IFS= read -r file; do
      inner="$(get "$file" workaccount.folder)"
      case "$inner/" in "$folder/"?*) case "$repo/" in "$inner/"*) skip=1 ;; esac ;; esac
    done < <(profile_files)
    if [ -n "$skip" ]; then continue; fi
    number=$((number + 1))
    say "$repo" >> "$WORK/repositories"
    while IFS= read -r url; do
      parsed="$(parse_url "${url#* }")"
      if [ -n "$parsed" ]; then printf '%s\t%s\n' "$parsed" "$number" >> "$WORK/remotes"; fi
    done < <(git -C "$repo" config --local --get-regexp '^remote\..*\.url$' 2>/dev/null || true)
    kind=local
    email="$(git -C "$repo" config --local user.email 2>/dev/null | LC_ALL=C tr -d '[:cntrl:]' || true)"
    if [ -z "$email" ]; then kind=inherited; email="$(git -C "$repo" config user.email 2>/dev/null | LC_ALL=C tr -d '[:cntrl:]' || true)"; fi
    name="$(git -C "$repo" config user.name 2>/dev/null | LC_ALL=C tr -d '[:cntrl:]' || true)"
    if [ -n "$name" ] && [ -z "$(valid_email "$email")" ]; then
      printf '%s\t%s\t%s\t%s\n' "$number" "$kind" "$email" "$name" >> "$WORK/identities"
    fi
  done < <(find "$folder" -maxdepth 5 -name node_modules -prune -o -name .git -prune -print 2>/dev/null)
}

most_common() { sort | uniq -c | sort -rn | sed -nE '1s/^ *[0-9]+ //p'; }

is_gitlab() { # is_gitlab <host>; asks when it cannot tell
  local answer glab
  case "$1" in
    gitlab.*|*.gitlab.*|*gitlab*) return 0 ;;
    github.com|bitbucket.org|*.backlog.com|*.backlog.jp|*.backlogtool.com|ssh.dev.azure.com|dev.azure.com|codeberg.org) return 1 ;;
  esac
  glab="$(type -P glab || true)"
  if [ -n "$glab" ] && [ -n "$(global_glab "$glab" user "$1")" ]; then return 0; fi
  choose answer "Is $1 a GitLab server?" '' Yes No
  [ "$answer" = 1 ]
}

# The org that most repositories on a host share, unless another profile has it.
# An org applies to its repositories everywhere, so a few unrelated clones in
# the folder must not bring theirs in.
main_org() { # main_org <host> <profile>
  local org total count file
  org="$(awk -F '\t' -v h="$1" '$3 == h { print $4 }' "$WORK/remotes" | most_common)"
  total="$(awk -F '\t' -v h="$1" '$3 == h' "$WORK/remotes" | wc -l)"
  count="$(awk -F '\t' -v h="$1" -v o="$org" '$3 == h && $4 == o' "$WORK/remotes" | wc -l)"
  if [ -z "$org" ] || [ $((count * 2)) -le "$total" ]; then return; fi
  if [ "$count" -eq 1 ] && [ "$(wc -l < "$WORK/repositories")" -gt 1 ]; then return; fi
  if [ -z "$(remote_owner "git@${1%%:*}:$org/**" "$2")" ]; then printf '%s' "$org"; fi
}

remote_owner() { # remote_owner <pattern> <profile to leave out>; prints the profile that has it
  local file
  while IFS= read -r file; do
    if [ "${file##*/}" != "$2" ] &&
       git config --file "$file" --get-all workaccount.remote | grep -ixF -- "$1" >/dev/null; then say "${file##*/}"; return; fi
  done < <(profile_files)
}

# A free profile name made from the folder's name.
profile_name() { # profile_name <folder>
  local base name n=2
  base="$(lower "${1##*/}" | LC_ALL=C tr -c 'a-z0-9_\n' '-' | sed -E 's/^[-_]+//; s/-+$//')"
  name="${base:=company}"
  while [ -f "$PROFILES/$name" ]; do name="$base-$n"; n=$((n + 1)); done
  printf '%s' "$name"
}

used_by() { # used_by <settings key> <login>; prints a note for the menu
  local file
  while IFS= read -r file; do
    if same_login "$(get "$file" "$1")" "$2"; then printf ' (used by profile %s)' "${file##*/}"; return; fi
  done < <(profile_files)
}

# --- Login -------------------------------------------------------------------

gh_plain() { env -u GH_TOKEN -u GITHUB_TOKEN "$@"; }

github_accounts() { # github_accounts <gh>
  { gh_plain "$1" auth status --hostname github.com 2>&1 </dev/null || true; } |
    sed -nE 's/.*github\.com (account|as) ([A-Za-z0-9_-]+).*/\2/p' | awk '!seen[$0]++'
}

# Logs in and leaves the account the user had active as it was. The Git settings
# that gh and glab offer to write go to a scratch file: profiles have their own.
login_github() { # login_github <gh>; sets login_result
  local before protocol
  login_result=''
  before="$(gh_plain "$1" config get -h github.com user 2>/dev/null || true)"
  protocol="$(gh_plain "$1" config get -h github.com git_protocol 2>/dev/null || true)"
  say ""
  say "Logging in to GitHub. Sign in to the company account in your browser first."
  GIT_CONFIG_GLOBAL="$WORK/gitconfig" gh_plain "$1" auth login --hostname github.com --git-protocol "${protocol:-https}" --web || return 1
  login_result="$(gh_plain "$1" config get -h github.com user 2>/dev/null || true)"
  if [ -n "$before" ] && [ "$before" != "$login_result" ]; then
    gh_plain "$1" auth switch --hostname github.com --user "$before" >/dev/null 2>&1 || warn "gh now uses $login_result by default. To go back: gh auth switch -u $before"
  fi
  [ -n "$login_result" ]
}

global_glab() { glab_in '' "$1" config get "$2" --host "$3" 2>/dev/null </dev/null || true; } # global_glab <glab> <key> <host>

# The account of the user's own glab login on a host, when it can be shared. A
# browser login cannot: its token is renewed, which invalidates every copy.
reusable_gitlab() { # reusable_gitlab <glab> <host>
  if [ "$(global_glab "$1" is_oauth2 "$2")" != true ] && [ -n "$(global_glab "$1" token "$2")" ]; then
    global_glab "$1" user "$2"
  fi
}

glab_storage() { # prints the option that keeps the token in the config directory
  if "$1" auth login --help 2>/dev/null </dev/null | grep -- --insecure-storage >/dev/null; then printf '%s' --insecure-storage; fi
}

# Both put the login into $WORK/glab; save_gitlab_login installs it.
new_glab_dir() { rm -rf "${WORK:?}/glab"; mkdir -m 700 "$WORK/glab"; }

copy_gitlab_login() { # copy_gitlab_login <glab> <host>
  local key value
  new_glab_dir
  # shellcheck disable=SC2046
  global_glab "$1" token "$2" |
    GIT_CONFIG_GLOBAL="$WORK/gitconfig" glab_in "$WORK/glab" "$1" auth login --hostname "$2" --stdin $(glab_storage "$1") >/dev/null 2>&1 || return 1
  for key in user api_host api_protocol ca_cert skip_tls_verify; do
    value="$(global_glab "$1" "$key" "$2")"
    if [ -n "$value" ]; then glab_in "$WORK/glab" "$1" config set "$key" "$value" --host "$2" >/dev/null 2>&1 || return 1; fi
  done
}

login_gitlab() { # login_gitlab <glab> <host>; sets login_result
  login_result=''
  new_glab_dir
  say ""
  say "Logging in to $2. If asked for a token, create one with the scopes api and write_repository at:"
  say "  https://$2/-/user_settings/personal_access_tokens"
  # shellcheck disable=SC2046
  GIT_CONFIG_GLOBAL="$WORK/gitconfig" glab_in "$WORK/glab" "$1" auth login --hostname "$2" $(glab_storage "$1") || { new_glab_dir; return 1; }
  login_result="$(gitlab_login_of "$1" "$WORK/glab" "$2")"
  if [ -z "$login_result" ]; then new_glab_dir; return 1; fi
}

save_gitlab_login() { # save_gitlab_login <profile>
  if [ -d "$WORK/glab" ] && [ -n "$(ls -A "$WORK/glab")" ]; then
    rm -rf "${DIR:?}/glab/${1:?}"
    cp -Rp "$WORK/glab" "$DIR/glab/$1"
  fi
}

# Both leave the login empty when the company does not use the server, which is
# offered when the server comes from a repository that may be unrelated.
pick_github() { # pick_github <found or empty>; sets gh_login
  local gh account answer count accounts=() labels=()
  gh_login=''
  gh="$(type -P gh || true)"
  if [ -z "$gh" ]; then ask_login gh_login "GitHub username" "$1"; return; fi
  while IFS= read -r account; do
    accounts+=("$account"); labels+=("$account$(used_by workaccount.githublogin "$account")")
  done < <(github_accounts "$gh")
  count="${#accounts[@]}"
  if [ "$count" -gt 0 ] || [ -n "$1" ]; then
    labels+=("$(if [ "$count" -gt 0 ]; then printf 'Another account (log in)'; else printf 'Log in'; fi)")
    if [ -n "$1" ]; then labels+=("None, this company does not use GitHub"); fi
    choose answer "Which GitHub account do you use for this company?" '' "${labels[@]}"
    if [ "$answer" -le "$count" ]; then gh_login="${accounts[$((answer - 1))]}"; return; fi
    if [ "$answer" -eq $((count + 2)) ]; then return; fi
  fi
  if login_github "$gh"; then gh_login="$login_result"; return; fi
  say "Not logged in. You can do it later."
  ask_login gh_login "GitHub username" "$1"
}

pick_gitlab() { # pick_gitlab <found or empty>; sets gl_login for gl_host
  local glab account='' answer count=0 labels=()
  gl_login=''
  glab="$(type -P glab || true)"
  if [ -z "$glab" ]; then ask_login gl_login "Username on $gl_host" "$1"; return; fi
  account="$(reusable_gitlab "$glab" "$gl_host")"
  if [ -n "$account" ] && [ -z "$(valid_login "$account")" ]; then
    count=1; labels+=("$account$(used_by workaccount.gitlablogin "$account")")
  fi
  if [ "$count" -gt 0 ] || [ -n "$1" ]; then
    labels+=("$(if [ "$count" -gt 0 ]; then printf 'Another account (log in)'; else printf 'Log in'; fi)")
    if [ -n "$1" ]; then labels+=("None, this company does not use it"); fi
    choose answer "Which account do you use on $gl_host?" '' "${labels[@]}"
    if [ "$answer" -le "$count" ]; then
      gl_login="$account"
      copy_gitlab_login "$glab" "$gl_host" || new_glab_dir
      return
    fi
    if [ "$answer" -eq $((count + 2)) ]; then return; fi
  fi
  if login_gitlab "$glab" "$gl_host"; then gl_login="$login_result"; return; fi
  say "Not logged in. You can do it later."
  ask_login gl_login "Username on $gl_host" "$1"
}

ask_login() { # ask_login <variable> <prompt> <optional when not empty>
  if [ -n "$3" ]; then ask_valid valid_optional_login "$1" "$2 (Enter if not used)" ""
  else ask_valid valid_login "$1" "$2" ""; fi
}

# Finds the SSH key for an account. Asks only when SSH would use another account,
# or does not work although it is needed.
pick_key() { # pick_key <host> <login> <current key> <page to add a key> <always ask when SSH does not work>
  local output got alias file answer keys=() labels=()
  picked_key="$3"
  if [ -n "$3" ]; then
    if same_login "$(ssh_greeting "$(ssh_with_key "$3")" "$1" | ssh_account)" "$2"; then return; fi
  fi
  output="$(ssh_greeting "$(default_ssh)" "$1")"
  got="$(printf '%s\n' "$output" | ssh_account)"
  if [ -n "$got" ] && same_login "$got" "$2"; then picked_key=''; return; fi
  if [ -z "$got" ]; then
    # Another key does not help when the server cannot be reached.
    case "$output" in *'Permission denied'*) ;; *) return ;; esac
    if [ -z "$5" ] && ! awk -F '\t' -v h="$1" '$1 == "ssh" && $3 == h { found = 1 } END { exit !found }' "$WORK/remotes"; then return; fi
  fi
  # A Host alias in ~/.ssh/config may already name the right key.
  while IFS= read -r alias; do
    if same_login "$(ssh_greeting ssh "$alias" | ssh_account)" "$2"; then
      while IFS= read -r file; do
        file="$(expand_home "$file")"
        if [ -n "$file" ] && [ -z "$(valid_key "$file")" ] &&
           same_login "$(ssh_greeting "$(ssh_with_key "$file")" "$1" | ssh_account)" "$2"; then picked_key="$file"; return; fi
      done < <(ssh -G "$alias" 2>/dev/null </dev/null | sed -n 's/^identityfile //p' || true)
    fi
  done < <(awk -F '\t' -v h="$1" '$3 == h && $5 != "-" { print $5 }' "$WORK/remotes" | sort -u)

  say ""
  if [ -n "$got" ]; then say "SSH to $1 currently uses $got, not $2."
  else say "SSH to $1 does not work yet."; fi
  while IFS= read -r file; do
    if [ -z "$(valid_key "$file")" ]; then keys+=("$file"); labels+=("$(tilde "$file")"); fi
  done < <(find "$HOME/.ssh" -maxdepth 3 -type f -exec grep -lE -m 1 -e '^-----BEGIN .*PRIVATE KEY-----' {} + 2>/dev/null | sort)
  while [ "${#keys[@]}" -gt 0 ]; do
    choose answer "Which SSH key belongs to $2?" '' "${labels[@]}" "None of these"
    if [ "$answer" -gt "${#keys[@]}" ]; then break; fi
    got="$(ssh_greeting "$(ssh_with_key "${keys[$((answer - 1))]}")" "$1" | ssh_account)"
    if [ -z "$got" ] || same_login "$got" "$2"; then picked_key="${keys[$((answer - 1))]}"; return; fi
    say "  That key belongs to $got."
  done
  file="$HOME/.ssh/$profile"
  if [ -e "$file" ]; then file="$file-$2"; fi
  say ""
  say "To create a key for $2:"
  say "  1. ssh-keygen -t ed25519 -f $(tilde "$file")"
  say "  2. Paste the content of $(tilde "$file").pub into $4"
  say "  3. $CMD login $profile"
}

# --- Setup -------------------------------------------------------------------

# The functions below share the variables declared in configure.

detect() {
  local answer server hosts host left='' owner
  profile="$(profile_name "$folder")"
  : > "$WORK/remotes"; : > "$WORK/identities"; : > "$WORK/repositories"
  if [ -d "$folder" ]; then
    say "Looking at the repositories in $(tilde "$folder")..."
    scan_folder "$folder"
    say "Repositories found: $(wc -l < "$WORK/repositories" | tr -d ' ')"
  else
    say "$(tilde "$folder") does not exist yet. It will be created when you save."
  fi

  hosts="$(cut -f3 "$WORK/remotes" | sort | uniq -c | sort -rn | awk '{ print $2 }')"
  case " $(printf '%s' "$hosts" | tr '\n' ' ') " in *' github.com '*) pick_github found ;; esac
  for host in $hosts; do
    case "$host" in github.com|*.backlog.com|*.backlog.jp|*.backlogtool.com) continue ;; esac
    if [ -z "$gl_login" ] && is_gitlab "$host"; then gl_host="$host"; pick_gitlab found
    else left="$left${left:+, }$host"; fi
  done
  if [ -n "$left" ]; then say ""; say "Not set up: $left. Repositories there only get the name and email."; fi
  if [ -z "$gh_login$gl_login" ]; then
    choose answer "Where does this company keep its code?" '' GitHub GitLab "Both"
    if [ "$answer" != 2 ]; then pick_github ''; fi
    if [ "$answer" != 1 ]; then
      ask_valid valid_host gl_host "GitLab address" "${gl_host:-gitlab.com}"
      gl_host="$(clean_host "$gl_host")"
      pick_gitlab ''
    fi
  fi
  if [ -n "$gh_login" ]; then gh_orgs="$(main_org github.com "$profile")"; fi
  if [ -n "$gl_login" ]; then gl_groups="$(main_org "$gl_host" "$profile")"; else gl_host=''; fi
  # On Backlog each customer has a server of its own, so all of it is theirs.
  while IFS= read -r server; do
    owner="$(remote_owner "$server:/**" "$profile")"
    if [ -n "$owner" ]; then say "${server##*@} belongs to profile $owner, so it is left out here."
    else others="$others${others:+ }$server"; fi
  done < <(awk -F '\t' '$1 == "ssh" && $3 ~ /\.(backlog\.com|backlog\.jp|backlogtool\.com)$/ { print $2 }' "$WORK/remotes" | sort -u)
  pick_identity
  pick_keys
}

# Takes the name and email that most of the company's repositories set. When
# they do not agree, shows what was found.
pick_identity() { # sets name and email
  local total top count line answer emails=() names=() labels=()
  awk -F '\t' -v org="$gh_orgs" -v gh="$gh_login" -v gl="$gl_host" -v others=" $others " '
    ($3 == "github.com" && gh != "" && (org == "" || $4 == org)) || (gl != "" && $3 == gl) || index(others, " " $2 " ") { print $6 }
  ' "$WORK/remotes" | sort -u > "$WORK/company"
  total="$(wc -l < "$WORK/company")"
  awk -F '\t' 'NR == FNR { company[$1] = 1; next } $1 in company' "$WORK/company" "$WORK/identities" > "$WORK/used"
  awk -F '\t' '$2 == "local" { print $3 "\t" $4 }' "$WORK/used" | sort | uniq -c | sort -rn > "$WORK/set"
  top="$(sed -n 1p "$WORK/set")"
  count="$(printf '%s' "$top" | awk '{ print $1 }')"
  if [ -n "$top" ] && [ $((count * 2)) -gt "$total" ]; then
    line="$(printf '%s' "$top" | sed -E 's/^ *[0-9]+ //')"
    email="${line%%$'\t'*}"; name="${line#*$'\t'}"
    return
  fi
  while IFS= read -r line; do
    count="$(printf '%s' "$line" | awk '{ print $1 }')"
    line="$(printf '%s' "$line" | sed -E 's/^ *[0-9]+ //')"
    emails+=("${line%%$'\t'*}"); names+=("${line#*$'\t'}")
    labels+=("${line#*$'\t'} <${line%%$'\t'*}>   (set in $count of $((total)) repositories)")
  done < <(sed -n 1,5p "$WORK/set")
  # Last, because it is often the personal one.
  while IFS= read -r line; do
    emails+=("${line%%$'\t'*}"); names+=("${line#*$'\t'}")
    labels+=("${line#*$'\t'} <${line%%$'\t'*}>   (the default on this machine)")
  done < <(awk -F '\t' '$2 != "local" { print $3 "\t" $4 }' "$WORK/used" | sort | uniq | sed -n 1,2p)
  if [ "${#emails[@]}" -gt 0 ]; then
    choose answer "Which name and email should this company's commits use?" '' "${labels[@]}" "Another one"
    if [ "$answer" -le "${#emails[@]}" ]; then
      email="${emails[$((answer - 1))]}"; name="${names[$((answer - 1))]}"
      return
    fi
  fi
  say ""
  ask_valid valid_name name "Your name in commits" "$(git config --global user.name || true)"
  ask_valid valid_email email "Your work email (e.g. minh@example.com)" ""
}

pick_keys() { # pick_keys [always]; sets key and gl_key
  local picked_key
  if [ -n "$gh_login" ]; then
    pick_key github.com "$gh_login" "$key" https://github.com/settings/ssh/new "${1:-}"
    key="$picked_key"
  fi
  if [ -n "$gl_login" ]; then
    pick_key "$gl_host" "$gl_login" "$(gitlab_key "$key" "$gl_key")" "https://$gl_host/-/user_settings/ssh_keys" "${1:-}"
    if [ -z "$gh_login" ]; then key="$picked_key"; gl_key=''
    elif [ "$picked_key" = "$key" ]; then gl_key=''
    else gl_key="${picked_key:-default}"; fi
  fi
}

load_profile() { # load_profile <file>
  profile="${1##*/}"; folder="$(get "$1" workaccount.folder)"
  gh_login="$(get "$1" workaccount.githublogin)"; gh_orgs="$(get "$1" workaccount.githuborgs)"
  gl_login="$(get "$1" workaccount.gitlablogin)"; gl_host="$(get "$1" workaccount.gitlabhost)"
  gl_groups="$(get "$1" workaccount.gitlabgroups)"; others="$(get "$1" workaccount.otherremotes)"
  name="$(get "$1" user.name)"; email="$(get "$1" user.email)"; key="$(get "$1" workaccount.sshkey)"
  gl_key="$(get "$1" workaccount.gitlabsshkey)"
}

ask_everything() {
  local old_host="$gl_host" old_login="$gl_login"
  say ""
  say "Press Enter to keep the value in [ ], or type - to clear it."
  if [ ! -f "$PROFILES/$profile" ]; then
    ask_valid valid_profile profile "Profile name" "$profile"
    profile="$(lower "$profile")"
    if [ -f "$PROFILES/$profile" ]; then die "profile $profile already exists." "$CMD edit $profile"; fi
  fi
  ask_valid valid_folder folder "Folder" "$folder"
  folder="$(expand_home "$folder")"
  while :; do
    ask_valid valid_optional_login gh_login "GitHub username" "$gh_login"
    if [ -n "$gh_login" ]; then ask_valid valid_words gh_orgs "GitHub orgs, also recognised outside the folder (e.g. Acme-Inc)" "$gh_orgs"; fi
    ask_valid valid_optional_login gl_login "GitLab username" "$gl_login"
    if [ -n "$gl_login" ]; then
      ask_valid valid_host gl_host "GitLab address" "${gl_host:-gitlab.com}"
      gl_host="$(clean_host "$gl_host")"
      ask_valid valid_words gl_groups "GitLab groups, also recognised outside the folder (e.g. acme)" "$gl_groups"
    fi
    if [ -n "$gh_login$gl_login" ]; then break; fi
    say "  A GitHub or GitLab username is needed."
  done
  # A login that was just made is for the account that was replaced.
  if [ "$old_host" != "$gl_host" ] || [ "$old_login" != "$gl_login" ]; then rm -rf "${WORK:?}/glab"; fi
  ask_valid valid_remotes others "Other Git servers, such as Backlog (paste a repository URL)" "$others"
  others="$(clean_remotes "$others")"
  ask_valid valid_name name "Name in commits" "$name"
  ask_valid valid_email email "Email in commits" "$email"
  ask_valid valid_key key "SSH key file (empty: use ~/.ssh/config)" "$key"
  key="$(expand_home "$key")"
  if [ -n "$gh_login" ] && [ -n "$gl_login" ]; then
    ask_valid valid_gitlab_key gl_key "SSH key file for GitLab (empty: the same; default: use ~/.ssh/config)" "$gl_key"
    gl_key="$(expand_home "$gl_key")"
  else
    gl_key=''
  fi
}

summary() {
  say ""
  say "  Folder : $(tilde "$folder")"
  if [ -n "$gh_login" ]; then say "  GitHub : $gh_login${gh_orgs:+   (org: $gh_orgs)}"; fi
  if [ -n "$gl_login" ]; then say "  GitLab : $gl_login on $gl_host${gl_groups:+   (group: $gl_groups)}"; fi
  if [ -n "$others" ]; then say "  Others : $others"; fi
  say "  Commit : $name <$email>"
  if [ -n "$key" ]; then say "  SSH key: $(tilde "$key")"; fi
  if [ -n "$gl_key" ] && [ "$gl_key" != default ]; then say "  SSH key: $(tilde "$gl_key")   (GitLab)"; fi
  say "  Profile: $profile"
  say ""
}

configure() { # configure <add|edit> <folder or profile>
  local profile='' folder='' gh_login='' gh_orgs='' gl_login='' gl_host='' gl_groups='' others='' name='' email='' key='' gl_key=''
  local answer file login_result
  require_installable
  if [ "$1" = edit ]; then
    load_profile "$PROFILES/$2"
    ask_everything
  else
    folder="$2"
    while [ -z "$folder" ] || [ -n "$(valid_folder "$folder")" ]; do
      if [ -n "$folder" ]; then say "  Invalid: $(valid_folder "$folder")"; fi
      ask folder "Folder with this company's repositories (e.g. ~/Projects/acme)" ""
    done
    folder="$(expand_home "$folder")"; folder="${folder%/}"
    if [ -d "$folder" ]; then folder="$(cd "$folder" && /bin/pwd -P)"; fi
    while IFS= read -r file; do
      if [ "$(lower "$(get "$file" workaccount.folder)")" = "$(lower "$folder")" ]; then
        die "this folder already has profile ${file##*/}." "$CMD edit ${file##*/}"
      fi
    done < <(profile_files)
    detect
  fi
  while :; do
    summary
    ask_valid valid_confirm answer "Save? (y = yes, n = cancel, e = edit)" y
    case "$answer" in
      y|Y|yes) break ;;
      n|N|no)  say "Cancelled. Nothing was saved."; exit 1 ;;
      *)       ask_everything ;;
    esac
  done
  save
  say ""
  if ! check "$profile"; then
    say ""
    say "Saved, but not everything works yet. Follow the Fix lines above."
    return 1
  fi
  say ""
  say "${GREEN}Done.$RESET Open a new terminal to start using it."
}

save() {
  local answers="$WORK/answers" patterns before after
  set_answer() { if [ -n "$2" ]; then git config --file "$answers" "$1" "$2"; fi; }
  set_answer user.name "$name"
  set_answer user.email "$email"
  set_answer workaccount.profile "$profile"
  set_answer workaccount.sshkey "$key"
  set_answer workaccount.gitlabsshkey "$gl_key"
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
  # Checked before creating the folder, and again on its resolved path.
  check_conflicts "$profile" "$folder" "$patterns"
  mkdir -p "$folder"
  folder="$(cd "$folder" && /bin/pwd -P)"
  check_conflicts "$profile" "$folder" "$patterns"
  set_answer workaccount.folder "$folder"

  if [ -f "$HOME/.gitconfig" ] && [ ! -f "$HOME/.gitconfig.before-work-account" ]; then
    cp "$HOME/.gitconfig" "$HOME/.gitconfig.before-work-account"
  fi
  # Kept for when gh or glab is not on PATH this time.
  set_answer workaccount.gh "$(get "$PROFILES/$profile" workaccount.gh)"
  set_answer workaccount.glab "$(get "$PROFILES/$profile" workaccount.glab)"
  # The saved login belongs to the account that is being replaced.
  if [ "$gl_login@$gl_host" != "$(get "$PROFILES/$profile" workaccount.gitlablogin)@$(get "$PROFILES/$profile" workaccount.gitlabhost)" ]; then
    rm -rf "${DIR:?}/glab/${profile:?}"
  fi
  before="$(all_credential_urls)"
  write_files
  cp "$answers" "$PROFILES/$profile"
  after="$(all_credential_urls)"
  # The other profiles only change with the list of servers or with the version.
  if [ "$before" = "$after" ] && [ "$0" -ef "$SELF" ]; then write_profile "$PROFILES/$profile" "$after"
  else write_all_profiles; fi
  if [ -n "$gl_login" ]; then save_gitlab_login "$profile"; fi
  install_system
}

add() { configure add "$1"; } # add [folder]

need_profile() { # need_profile <command> <profile>
  [ -n "$2" ] || die "which profile?" "$CMD $1 <profile>   (see: $CMD list)"
  [[ "$2" =~ ^[A-Za-z0-9][A-Za-z0-9_-]*$ ]] && [ -f "$PROFILES/$2" ] || die "there is no profile '$2'." "$CMD list"
}

edit() { need_profile edit "$1"; configure edit "$1"; } # edit <profile>

login() { # login <profile>
  local profile folder gh_login gh_orgs gl_login gl_host gl_groups others name email key gl_key login_result=''
  local cli token
  need_profile login "$1"
  require_installable
  load_profile "$PROFILES/$1"
  if [ -n "$gh_login" ]; then
    cli="$(find_tool gh "$(get "$PROFILES/$profile" workaccount.gh)")"
    if [ -z "$cli" ]; then warn "gh is not installed."; fix "$(install_hint gh https://cli.github.com)"
    else
      token="$("$cli" auth token -h github.com -u "$gh_login" 2>/dev/null || true)"
      if [ -z "$token" ] || ! same_login "$(github_login_of "$cli" "$token")" "$gh_login"; then
        login_github "$cli" || die "the GitHub login did not finish." "$CMD login $profile"
        same_login "$login_result" "$gh_login" ||
          die "you logged in as $login_result, but this profile uses $gh_login." "sign in to $gh_login in your browser, then: $CMD login $profile"
      fi
    fi
  fi
  if [ -n "$gl_login" ]; then
    cli="$(find_tool glab "$(get "$PROFILES/$profile" workaccount.glab)")"
    if [ -z "$cli" ]; then warn "glab is not installed."; fix "$(install_hint glab https://gitlab.com/gitlab-org/cli)"
    elif ! same_login "$(gitlab_login_of "$cli" "$DIR/glab/$profile" "$gl_host")" "$gl_login"; then
      if ! { same_login "$(reusable_gitlab "$cli" "$gl_host")" "$gl_login" && copy_gitlab_login "$cli" "$gl_host" &&
             same_login "$(gitlab_login_of "$cli" "$WORK/glab" "$gl_host")" "$gl_login"; }; then
        login_gitlab "$cli" "$gl_host" || die "the GitLab login did not finish." "$CMD login $profile"
        same_login "$login_result" "$gl_login" ||
          die "you logged in as $login_result, but this profile uses $gl_login." "$CMD login $profile"
      fi
    fi
  fi
  : > "$WORK/remotes"
  if [ -d "$folder" ]; then scan_folder "$folder"; fi
  pick_keys always
  save
  say ""
  check "$profile"
}

list() {
  local file
  [ -n "$(profile_files)" ] || { say "There are no profiles yet."; return; }
  while IFS= read -r file; do
    title "${file##*/}" "$(tilde "$(get "$file" workaccount.folder)")"
    say "  Commit: $(get "$file" user.name) <$(get "$file" user.email)>"
    if [ -n "$(get "$file" workaccount.githublogin)" ]; then say "  GitHub: $(get "$file" workaccount.githublogin)"; fi
    if [ -n "$(get "$file" workaccount.gitlablogin)" ]; then say "  GitLab: $(get "$file" workaccount.gitlablogin) @ $(get "$file" workaccount.gitlabhost)"; fi
  done < <(profile_files)
}

remove() { # remove <profile>|--all
  local target="${1:-}"
  case "$target" in
    '')    die "the profile name is missing." "$CMD remove <profile>   (or: $CMD remove --all)" ;;
    --all) ;;
    *)     [[ "$target" =~ ^[A-Za-z0-9][A-Za-z0-9_-]*$ ]] && [ -f "$PROFILES/$target" ] || die "there is no profile '$target'." "list the profiles with: $CMD list"
           rm -f "${PROFILES:?}/${target:?}"
           rm -f "${DIR:?}/ssh/${target:?}"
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

  $CMD add [folder]       Set up a company folder
  $CMD check [profile]    Check that the right accounts are used
  $CMD login <profile>    Log in again, or fix the SSH key
  $CMD edit <profile>     Change a profile
  $CMD list               List the profiles
  $CMD remove <profile>   Remove a profile (--all: remove everything)
  $CMD update             Get the latest version
  $CMD repair             Reinstall with the saved settings
EOF
}

main() {
  local command="${1:-}"
  CMD="$(gac_command)"
  command -v git >/dev/null ||
    die "git is not installed." "$(if [ "$(uname)" = Darwin ]; then printf 'xcode-select --install'; else printf 'install git with your package manager'; fi)"
  # On macOS, git is a launcher that looks up the real one on every call.
  PATH="$(git --exec-path):$PATH"
  WORK="$(mktemp -d)"
  trap 'remove_check_repos; rm -rf "${WORK:?}"' EXIT
  if [ -z "$command" ]; then
    # The downloaded file starts the setup; the installed command explains itself.
    if [ "$0" -ef "$SELF" ]; then command=help; else command=add; fi
  fi
  case "${command#--}" in
    add)              add "${2:-}" ;;
    edit)             edit "${2:-}" ;;
    login)            login "${2:-}" ;;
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
