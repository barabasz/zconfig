# zconfig: Directory Structure

Part of [zconfig](../README.md) documentation.

The code directory, `$ZDOTDIR`, is the git repository. The installer puts it in `~/.local/share/zconfig`, but any clone works (see [Installation Layout](#installation-layout)).

```
$ZDOTDIR/
├── .zshenv              # Entry point (always sourced first)
├── .zprofile            # Login shell initialization
├── .zshrc               # Interactive shell setup
├── .zlogin              # Post-login actions
├── .zlogout             # Logout cleanup
├── install.sh           # Installer (bash, the only non-zsh code)
├── README.md            # Project overview
├── CLAUDE.md            # Project context for Claude Code
│
├── docs/                # All other documentation
│
├── inc/                 # Core configuration modules
│   ├── zfiles.zsh          # File tracking infrastructure
│   ├── xdg.zsh             # XDG Base Directories
│   ├── dirs.zsh            # zconfig directories (code, user, data, state, cache)
│   ├── zconfig.zsh         # Defaults of the configuration variables
│   ├── env.zsh             # Core environment variables
│   ├── path.zsh            # PATH and fpath configuration
│   ├── editor.zsh          # Default editors (EDITOR, VISUAL)
│   ├── locales.zsh         # Locale settings
│   ├── modules.zsh         # Zsh module loading (zmodload)
│   ├── history.zsh         # Command history configuration
│   ├── options.zsh         # Shell options (setopt/unsetopt)
│   ├── colors.zsh          # ANSI color codes
│   ├── completion.zsh      # Completion configuration
│   ├── icons.zsh           # Icon/glyph exports
│   ├── prompt.zsh          # Fallback prompt
│   ├── aliases.zsh         # Aliases (listed by zalias)
│   ├── keys.zsh            # Key bindings
│   ├── zle.zsh             # Line editor widgets (quoting of pasted URLs)
│   ├── hashdirs.zsh        # Named directory hashes
│   └── plugins.zsh         # Plugin loading
│
├── lib/                 # Helper function library (interactive shells only)
│   ├── aliases.zsh         # Functions behind the aliases, alias_if
│   ├── apps.zsh            # Package-manager helpers for zapp, Python environment
│   ├── archive.zsh         # Archive extraction/compression
│   ├── arrays.zsh          # Array utilities
│   ├── autocheck.zsh       # The automatic check for updates, before the first prompt
│   ├── clipboard.zsh       # Clipboard operations
│   ├── cmdinfo.zsh         # Command information (zwhat, zwhere, zver)
│   ├── compile.zsh         # Bytecode compilation
│   ├── cwg.zsh             # Random number generator
│   ├── date.zsh            # Date/time functions
│   ├── files.zsh           # File/path tests
│   ├── fn.zsh              # Option/argument parsing for functions/
│   ├── fncomplete.zsh      # Tab completion for functions/
│   ├── git.zsh             # Git repository helpers (zgit)
│   ├── hardware.zsh        # Hardware info
│   ├── math.zsh            # Math utilities
│   ├── network.zsh         # Network utilities
│   ├── path.zsh            # PATH manipulation
│   ├── plugins.zsh         # Plugin management
│   ├── print.zsh           # Formatted output
│   ├── recipes.zsh         # Finding, reading and validating recipes, for zapp
│   ├── shell.zsh           # Shell info functions
│   ├── strings.zsh         # String manipulation
│   ├── settings.zsh        # The timezone and locale of the settings, put in place in the system
│   ├── system.zsh          # OS detection & info
│   ├── update.zsh          # The dotfiles repository and the changes of an update, for zupdate and zsync
│   ├── user.zsh            # The user's configuration ($ZCONFDIR), for zconfig, zinfo and zcheck
│   └── varia.zsh           # Miscellaneous helpers
│
├── apps/                # Application integrations, one file per tool
│
├── functions/           # Autoloaded user commands (listed by zman)
│
├── recipes/             # Application recipes for zapp (see docs/ZAPP.md)
│
├── templates/user/      # Templates of the user's files, which zconfig (the command) copies
│                        # to $ZCONFDIR; nothing loads, lints or compiles them
│
├── plugins/             # Plugin wrappers and standalone plugins (<name>.zsh)
│
├── tests/               # Unit tests (zsh tests/run.zsh)
│   ├── run.zsh             # Test runner and assertions
│   └── *.test.zsh          # Test files
│
└── .github/workflows/   # CI: syntax, tests
```

## Installation Layout

Code, user configuration, data, state and cache are kept apart, following the [XDG Base Directory Specification](https://specifications.freedesktop.org/basedir/latest/). Each location has a variable, set in `inc/dirs.zsh`:

| Location | Variable | Contents | Written by |
|----------|----------|----------|------------|
| `~/.local/share/zconfig` | `ZDOTDIR` | The repository: code only | git; zconfig adds only `.zwc` files |
| `~/.config/zconfig` | `ZCONFDIR` | Settings and extensions of the user ([USER.md](USER.md)) | The user, also with the `zconfig` and `zdotfiles` commands; the installer only moves or removes it at the user's wish |
| `~/.dotfiles` | `DOTSDIR` | Optional: the [dotfiles repository](INSTALL.md#dotfiles-repository), or a link to it; `~dots` for short | `zdotfiles`, `zsync`, `zupdate -a` |
| `~/.local/share/zsh/plugins` | `ZSH_PLUGINS_DATA_DIR` | Plugin clones (`<name>/`) | Plugin functions |
| `~/.local/state/zsh` | `ZSH_STATE_DIR` | Command history (`history`); the state of the [automatic check](INSTALL.md#automatic-check) (`updates/`) | zsh, zconfig |
| `~/.cache/zsh` | `ZSH_CACHE_DIR` | Completion dump and cache, cached init scripts | zconfig, completion |

Temporary files go to `~/.local/tmp`: `inc/env.zsh` sets `TMPDIR`, `TMP` and `TEMP` to it when it exists and can be written to. Otherwise they keep the inherited `TMPDIR`, or get `/tmp`.

The paths follow the `XDG_*` variables, whose defaults are set in `inc/xdg.zsh`. Interactive shells create the last three directories, and `~/.local/tmp`, when they are missing, and the named directories `~zsh` and `~zconf` point to the first two.

The only zconfig file in the home directory is the symlink `~/.zshenv` → `$ZDOTDIR/.zshenv`. Zsh always reads `~/.zshenv` first, and `.zshenv` sets `ZDOTDIR` to its own resolved location (`${${(%):-%x}:A:h}`), so zsh reads the other startup files from there. No path to the code directory is fixed in the code, so a working clone such as `~/GitHub/zconfig` runs when `~/.zshenv` links to it.

On macOS, `SHELL_SESSIONS_DISABLE=1` (in `inc/env.zsh`) stops Terminal from keeping sessions in `$ZDOTDIR/.zsh_sessions` and from giving each window its own history.

## Startup Order

| Step | File | Loaded for | What it does |
|------|------|------------|--------------|
| 1 | `.zshenv` | Every shell | Sets `ZDOTDIR`; sources `inc/`: `zfiles`, `xdg`, `dirs`, then the user's `zconfig.zsh`, then `inc/`: `zconfig`, `env`, `path`, `editor`, `locales`, then the user's `zshenv.zsh` |
| 2 | `.zprofile` | Login shells | On macOS, re-applies `PATH` priority after `/etc/zprofile` (`path_helper`) |
| 3 | `.zshrc` | Interactive shells | See below |
| 4 | `.zlogin` | Login shells | Cleanup, optional system and login info, the user's `zlogin.zsh` |
| 5 | `.zlogout` | Login shells, on exit | The user's `zlogout.zsh` |

`.zshrc` runs these steps in order:

1. `inc/`: `modules`, `history`, `options`, `colors`, `completion`, `icons`, `prompt`
2. Zsh shell functions (`zargs`, `zmv`)
3. `lib/`, then the user's `lib/`
4. `functions/`, then the user's `functions/`
5. `inc/`: `aliases`, `keys`, `zle`
6. `apps/`, then the user's `apps/`
7. `inc/`: `hashdirs`, `plugins`
8. Auto-compilation of changed files
9. Registration of the [automatic check](INSTALL.md#automatic-check), which runs before the first prompt
10. The user's `zshrc.zsh`

The files and directories of the user are in `$ZCONFDIR`, and all of them are optional ([USER.md](USER.md)). Most steps can be turned off with `ZSH_LOAD_*` variables (see [USER.md](USER.md#configuration-variables)); they turn off the matching directories of the user too.

## Loading Mechanisms

| Location | Mechanism | A new file is |
|----------|-----------|---------------|
| `inc/` | Explicit `source` in `.zshenv` or `.zshrc` | Loaded after adding it there |
| `lib/` | `source_zsh_dir`: every `*.zsh`, in alphabetical order | Loaded automatically |
| `apps/` | `source_zsh_dir`: every `*.zsh`, in alphabetical order | Loaded automatically |
| `functions/` | `autoload_dir`: every file not starting with `_` or `.` | Loaded automatically, on first use |
| `plugins/` | Explicit loader call in `inc/plugins.zsh` | Loaded after adding it there |
| `$ZCONFDIR` | Explicit `source` in the startup files; `lib/`, `apps/` with `source_zsh_dir -t`, `functions/` with `autoload_dir -a` | Loaded automatically |

`apps/` files are per-application configuration, and each one exits at once if its application is not installed. An app must not depend on another app: `PATH`, including Homebrew, is already set by `inc/path.zsh`.

`source_zsh_dir` is first defined in `inc/zfiles.zsh`, because it is needed before `lib/` exists in the shell; `lib/varia.zsh` then replaces it with the full version.
