# zconfig

Project context for Claude Code and other AI assistants, readable for humans too. It summarizes what matters and links to the details. `docs/` is the single source of truth, so this file should not repeat it.

## What This Is

**zconfig** is a modular, fast Zsh framework by Andrzej Barabasz (public repo `barabasz/zconfig`). It has two goals:

1. **Instant setup:** a new machine gets a complete working Zsh environment in minutes.
2. **Consistency:** the same commands and the same way of working on every machine.

Targets: current macOS and Debian-based Linux (mainly Ubuntu Server).

**zconfig is self-contained.** Once installed, it needs no other repository.

**Dotfiles repository (optional):** configuration of other programs lives in a separate repo of the "dotfiles" kind, with one directory per program, as in `~/.config`. Any such repo works. `zdotfiles` clones it to `~/.dotfiles` (`$DOTSDIR`) after the installation and connects the user's `zconfig/` and the configuration of the installer's tools from it, `zsync` synchronizes it (`zupdate` never commits or pushes there), and `zapp` symlinks configuration of other programs. The author's own one is private, so never copy its content into this public repo.

## Working Agreement

- **When unsure, ask.** The user always prefers to talk it through over a blind decision.
- **Talk to the user in Polish.** Code, comments, docs and commit messages are in English.
- **Zsh only, using 100% of its features.** Compatibility with bash or other shells does not matter. The only exception is `install.sh` (bash, because it runs before zsh exists).
- **Reuse before writing.** Before building a helper, check whether `lib/` already has it (`zsh -ic zman`). If it doesn't, and other code could use it, consider adding it to `lib/`.
- **DRY and single source of truth,** in code and in docs. Never describe the same thing in two places, link instead. Contradictions in the docs are the worst outcome.
- **Update `docs/` with every change.** Only `README.md` and `CLAUDE.md` belong in the root; all other docs go to `docs/`.
- **Always consider tests** in `tests/` after a change or a new function.
- **`functions/` holds only native zsh commands, all built on `fn.zsh`,** so every command behaves the same way. No wrappers for scripts in other languages or repos.
- **All code comments are in English** and follow one style (see below).
- **Work directly on `main`.** One person works on zconfig, in one place, so branches and PRs are not needed. Commit or push only when asked.

## How It Loads

`~/.zshenv` is a symlink to `$ZDOTDIR/.zshenv`, and it is the only zconfig file in the home directory. `.zshenv` sets `ZDOTDIR` to its own resolved location, so any clone runs; the installer uses `~/.local/share/zconfig`. The code directory holds only the repository: the user's files are in `$ZCONFDIR` (`~/.config/zconfig`), and history, caches and plugin clones in the XDG state, cache and data directories ([docs/STRUCTURE.md](docs/STRUCTURE.md#installation-layout)).

1. **`.zshenv`** (every shell) sources `inc/`: `zfiles`, `xdg`, `dirs`, the user's `zconfig.zsh`, then `zconfig`, `env`, `path`, `editor`, `locales`, and the user's `zshenv.zsh`.
2. **`.zprofile`** (login shells) re-applies `PATH` priority on macOS after `/etc/zprofile` (`path_helper`).
3. **`.zshrc`** (interactive shells) loads, in order: `inc/` (`modules`, `history`, `options`, ...), `lib/`, `functions/`, aliases, keys, `apps/`, hashes, plugins, then compiles changed files, and loads the user's `zshrc.zsh`. Each of `lib/`, `functions/` and `apps/` is followed by the user's directory of the same name.
4. **`.zlogin`** and **`.zlogout`** (login shells) do cleanup, optional info, and load the user's `zlogin.zsh` or `zlogout.zsh`.

A new file in `lib/`, `apps/` or `functions/` loads automatically: `source_zsh_dir` sources every `*.zsh` in the first two, and `functions/` is autoloaded. Files in `inc/` and `plugins/` must be added by hand to a startup file or to `inc/plugins.zsh`. Details are in [docs/STRUCTURE.md](docs/STRUCTURE.md#startup-order), and the user's files in [docs/USER.md](docs/USER.md).

## Code at a Glance

| Location | What it holds | Key rules |
|----------|---------------|-----------|
| `inc/` | Core configuration, one concern per file | Sourced, tracked |
| `lib/` | Helper functions | Sourced, tracked; header with `Usage:`; getters set `REPLY` and print |
| `apps/` | Extra configuration per application, applied only if that application is installed | Sourced; guard first, then tracking |
| `functions/` | Commands | Autoloaded: no shebang, tracking or function declaration; `fn.zsh` |
| `plugins/` | Plugin wrappers and standalone plugins (clones are in `$ZSH_PLUGINS_DATA_DIR`) | Sourced; tracked by the loader |
| `recipes/` | `zapp` recipes: install an application and link its configuration | KDL, see [docs/ZAPP.md](docs/ZAPP.md) |
| `templates/user/` | Templates of the user's files, which the `zconfig` command copies to `$ZCONFDIR` | Never loaded; not linted as code; each links to `docs/USER.md` |
| `$ZCONFDIR` | The user's settings files and `lib/`, `functions/`, `apps/`, `recipes/` (not in the repository) | Optional; written only on request (`zconfig`, `zdotfiles`, the installer); tracked; not linted or compiled |

- **Style in one line:** `ARGC`, `status`, `(( ))` for numbers, `[[ ]]` for strings and files, `print` instead of `echo`, path modifiers and expansion flags instead of external tools, `REPLY`/`reply` instead of subshells. Text with colors only through `lib/print.zsh` ([docs/ZSH.md](docs/ZSH.md#colors)).
- **Comments:** `## Section name` for sections, `# Text` for comments, explaining why rather than what. No `# ---` or `# ===` banners. Details are in [docs/ZSH.md](docs/ZSH.md#comments).

## Where To Look

| Topic | Source |
|-------|--------|
| The user's settings and extensions (`$ZCONFDIR`) | [docs/USER.md](docs/USER.md) |
| Directory layout, startup, loading | [docs/STRUCTURE.md](docs/STRUCTURE.md) |
| Project rules, file templates, adding components | [docs/GUIDELINES.md](docs/GUIDELINES.md) |
| Zsh coding style, comments, exit codes | [docs/ZSH.md](docs/ZSH.md) |
| Naming | [docs/NAMING.md](docs/NAMING.md) |
| Writing commands with `fn.zsh` | [docs/FN.md](docs/FN.md) |
| `zapp` and recipes | [docs/ZAPP.md](docs/ZAPP.md) |
| All functions | `zsh -ic zman`, or `zsh -ic 'zman <keyword>'` |
| All aliases | `zsh -ic zalias` |
| File tracking | [docs/ZFILES.md](docs/ZFILES.md) |
| Examples | [docs/EXAMPLES.md](docs/EXAMPLES.md) |
| Installation, updating | [docs/INSTALL.md](docs/INSTALL.md) |
| Configuration variables | [docs/USER.md](docs/USER.md#configuration-variables) |

Read the relevant file before working in that area, especially `ZSH.md` and `GUIDELINES.md` before writing code.

## Commands

```zsh
zsh tests/run.zsh                    # All tests, including the style lint
zsh tests/run.zsh math               # Test files matching a pattern
zsh -n lib/files.zsh                 # Syntax check
```

CI (`.github/workflows/ci.yml`) runs the syntax check and tests on Ubuntu and macOS.

## Traps

- **Never `local path`** or other tied names (`fpath`, `cdpath`, `manpath`, `mailpath`). It silently empties `PATH`, so every external command in that function fails.
- **`lib/` is not available in `.zshenv`:** it loads only in interactive shells, from `.zshrc`. `inc/` files loaded by `.zshenv` run for every shell, so they must stay fast.
- **`$GHDIR` may be unset:** it exists only if `~/GitHub` does. **`$DOTSDIR` is always `~/.dotfiles`, but the path may not exist** or be a symlink, so check the directory; it is empty only in a shell started before an update that added it. Write links through it with `:a`, and use `:A` only to compare places.
- **zconfig exports single-letter color variables** (`r g y b p c w x`). Don't use these names for anything else, and remember they leak into child shells.
- **Global aliases** such as `G` can break code that is parsed at runtime; that is why `compile_file` and `reload_zconfig` set `noaliases`.
- **The running shell keeps old code.** After a change, test in a new `zsh`, or use `reload_zconfig` (`lib/`, `functions/`) or `reload` (everything).
- **`tests/structure.test.zsh` is the lint.** It enforces file templates, comments, forbidden constructs and the docs layout. Fix the code rather than weakening a check.
- **`zsh -n` really performs `$(<file)` reads,** so a test using them on files created at runtime fails the CI syntax check while passing locally. Use `$(cat file)` in tests, and run `zsh -n` on every new file.
- **`*.zwc` files are generated** and ignored by git. Never edit them.
- **Nothing but `.zwc` may appear in the code directory.** History, caches and plugin clones have their own directories, and `tests/startup.test.zsh` checks that a shell start adds no other file. Installers that edit `.zshrc` change a file of the repository: `zcheck` and `zupdate` report it.
- **The start of a shell never changes the system or runs `sudo`,** and it runs no `git` and waits for no network. The only exception is the [automatic check](docs/INSTALL.md#automatic-check) (`lib/autocheck.zsh`): from the first prompt it may start `git fetch` in the background, and never an update. `ZSH_LOCALE` and `ZSH_TIMEZONE` are put in place by `_apply_system_settings` (`lib/settings.zsh`), called once at the end of the commands that bring new settings ([docs/USER.md](docs/USER.md#locale-and-timezone)).
- **`$ZCONFDIR` belongs to the user.** zconfig never links or compiles there, and none of its files may be assumed to exist. Only the `zconfig` command writes there, when the user asks it to create a file or to link `$ZCONFDIR` to a folder (`zconfig link`, also called by `zdotfiles`), and it never overwrites or removes anything: a replaced folder is moved to a backup. The installer moves or deletes it only after the user's answer, at its very end, and never writes a file there. Logic about these files is in `lib/user.zsh`.

### Working on `install.sh`

- **Never run it for real on a working machine.** It replaces the code directory (`$ZCONFIG_DIR`, by default `~/.local/share/zconfig`) and `~/.zshenv`, which may point to the very clone you are working in. Run it with a throw-away home instead: `env -i HOME=<sandbox> USER=$USER SHELL=/bin/zsh TERM=$TERM PATH=<path> bash install.sh </dev/null`. First check what the change does outside `$HOME`.
- **Real from-scratch tests are done by the user,** on a clean Ubuntu VM. Ask for such a run when a change needs it, especially for `sudo`, `apt`, locales and `chsh`, which a sandbox on macOS doesn't exercise.
- **A push to `main` reaches users at once.** The install one-liner and `zupdate` both use `main`, not the tagged releases.
- **It must run on macOS `/bin/bash` 3.2,** which is old and differs from current bash.
- **All questions come first,** before any change in the system: about local work in the old code (only `yes` continues), about an existing `$ZCONFDIR`, and the `sudo` password. A clean machine sees only the password. `INTERACTIVE=1` adds questions at single steps. The list is in [docs/INSTALL.md](docs/INSTALL.md#questions).
- **A failure brings the old installation back** (`rollback_installation`, run by the EXIT trap), so the old code is removed only by `finish_installation`, after all required steps.
- **Customization goes through variables only.** The one-liner stays as simple as it is, every option has a default, and a variable (`ZCONFIG_*`) only overrides it.
- **Never remove anything before its replacement exists.** Update `TOTAL_STEPS` when adding or removing steps, and extend `tests/install.test.zsh`, which runs the real functions in bash.

## Definition of Done

1. Code follows `ZSH.md` and `GUIDELINES.md`.
2. Tests are added or consciously skipped, and `zsh tests/run.zsh` passes.
3. `docs/` is updated. Functions and aliases are not listed there: their comments are the descriptions that `zman` and `zalias` show.
4. Nothing is described twice, and nothing contradicts the docs.

## To Do

- **`zapp`:** see Known Gaps in [docs/ZAPP.md](docs/ZAPP.md#known-gaps).
