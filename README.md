# git-account

English | [Tiếng Việt](README.vi.md)

Pins Git, GitHub and GitLab accounts to folders, one profile per company, so you never commit, push or open a PR with the wrong account. Works on macOS and Linux, with zsh and bash.

## Install

```bash
git clone https://github.com/TOMOSIA-VIETNAM/git-account.git
bash git-account/git-account.sh
```

Give it the folder that holds the company's repositories. It works out the rest from them, and asks only for what it cannot tell:

```
Folder with this company's repositories (e.g. ~/Projects/acme): ~/Projects/acme
Looking at the repositories in ~/Projects/acme...
Repositories found: 12

Which GitHub account do you use for this company?
  1) minh-acme
  2) minh-personal
  3) Another account (log in)
Choose: 1

  Folder : ~/Projects/acme
  GitHub : minh-acme   (org: Acme-Inc)
  Commit : Minh Tang <minh@example.com>
  Profile: acme

Save? (y = yes, n = cancel, e = edit) [y]:
```

Then open a new terminal. The script installs itself as the `gac` command, so you can delete the cloned folder. For another company, run `gac add`.

You need `git` (2.36 or later to recognise repositories by remote), `gh` 2.40 or later for GitHub, and `glab` for GitLab.

## What happens automatically

| When you run | `gac` makes sure that |
|---|---|
| `git clone` | The profile's name and email are written to the repository's local config |
| `git commit` | The profile's name and email are used |
| `git push` | The right token (HTTPS) or the SSH key you entered is used |
| `gh`, `glab` | The right account is used; if it is not logged in, the command stops instead of using another account |

The identity is chosen in this order: the repository's local config, the org/group in the remote URL, the deepest matching folder, the global config.

## Commands

| Command | What it does |
|---|---|
| `gac add [folder]` | Set up a company folder |
| `gac check [profile]` | Check that the right accounts are used, and how to fix them |
| `gac login <profile>` | Log in again, or fix the SSH key |
| `gac edit <profile>` | Change a profile |
| `gac list` | List the profiles |
| `gac remove <profile>` | Remove a profile (`--all` removes everything) |
| `gac update` | Get the latest version |
| `gac repair` | Reinstall with the saved settings |

## Data on your machine

Everything is in `~/.git-work-account/`, one line in your shell startup file and a few entries in `~/.gitconfig` (the original is saved as `~/.gitconfig.before-work-account`). GitHub tokens stay in `gh`. GitLab tokens are stored by `glab` as files in `~/.git-work-account/glab/`, readable only by your user. The script sends your data nowhere else; `gac add`, `check` and `login` only ask GitHub/GitLab which account is in use. If you choose an existing `glab` login, its token is copied into the profile.

## Limits

- A commit has one identity. A repository with both a GitHub and a GitLab remote cannot commit as two accounts; clone it twice instead.
- The account selection for `gh` and `glab` is a shell function, so it only applies to commands typed in zsh or bash. Scripts, Makefiles and tools that call `gh` or `glab` directly still use the default account. `git commit` and `git push` do not have this limit.
- A profile with an SSH key ignores `~/.ssh/config` for the company's own servers, because keys named there may belong to another account. `Host` aliases and other servers still use that file. If a company server needs `ProxyJump`, leave the SSH key empty.
- Repositories created with `git init` keep the `post-checkout` hook of `gac`. If `git lfs install` reports a conflicting hook, delete `.git/hooks/post-checkout` and run it again.

## Development

Run `tests/run.sh /bin/zsh` and `tests/run.sh /bin/bash`; the tests use a temporary HOME and fake commands, and never touch real accounts. Raise `VERSION` at the top of `git-account.sh` for every release.
