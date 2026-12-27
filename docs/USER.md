# zconfig: User Configuration

Part of [zconfig](../README.md) documentation.
Your own settings and extensions live in `$ZCONFDIR` (`~/.config/zconfig`), apart from the code of zconfig. zconfig only reads this directory: it never writes, links or compiles anything there, and every file in it is optional. The files can be symlinks, for example to your [dotfiles repository](INSTALL.md#dotfiles-repository). Where the directories are, and when each file loads, is in [STRUCTURE.md](STRUCTURE.md).

```
~/.config/zconfig/
├── zconfig.zsh     # Settings: ZSH_* flags, ZSH_LOCALE
├── zshenv.zsh      # Environment of every shell
├── zshrc.zsh       # Interactive shells
├── zlogin.zsh      # Login shells
├── zlogout.zsh     # Login shells, on exit
├── lib/            # Helper functions
├── functions/      # Commands
└── apps/           # Application configuration
```

## Settings Files

| File | Loaded | Use it for |
|------|--------|------------|
| `zconfig.zsh` | Every shell, in `.zshenv`, before the defaults of `inc/zconfig.zsh` | [Configuration variables](../README.md#configuration-variables): `ZSH_*` flags, `ZSH_LOCALE` |
| `zshenv.zsh` | Every shell, at the end of `.zshenv` | `export` and `path`, which scripts need too, e.g. `EDITOR` |
| `zshrc.zsh` | Interactive shells, at the end of `.zshrc` | Aliases, `setopt`, `bindkey`, `hash -d`; they take precedence over zconfig's |
| `zlogin.zsh` | Login shells, at the end of `.zlogin` | Actions after login |
| `zlogout.zsh` | Login shells, at the end of `.zlogout` | Actions on exit |

They need no header. zconfig sources them at the top level of its startup files, so `typeset`, `declare` and `integer` create global variables, as in any startup file. They are tracked like the files of zconfig, and `zfiles` shows them in the directory `user`.

**`zconfig.zsh`** runs when the directories are already set: `XDG_*`, `ZDOTDIR` and `ZCONFDIR` cannot be changed there. Write a value as `${NAME:-value}`, so that a variable given on the command line (`ZSH_DEBUG=1 zsh`) still wins:

```zsh
ZSH_DEBUG=${ZSH_DEBUG:-0}
ZSH_LOCALE=${ZSH_LOCALE:-de_DE.UTF-8}
```

The installer creates this file with `ZSH_LOCALE` when you choose a locale, and only if the file does not exist yet (see [INSTALL.md](INSTALL.md#locale)).

**`zshenv.zsh`** can change `path`. On macOS, login shells put the directories of zconfig first again after `path_helper`, so a directory added here stays in `PATH`, after them.

### Changes by Installers

Programs such as `conda init` or `rustup` add lines to `${ZDOTDIR:-$HOME}/.zshrc` or `.zshenv`, which are files of the zconfig repository. Such a change stops `zupdate`, and a reinstallation removes it. Other installers, such as Homebrew, write to `~/.zprofile` or `~/.zshrc`, which zsh never reads, because `ZDOTDIR` points to zconfig.

`zcheck` reports both cases and names the user file for each. Move the added lines there, then restore the files of zconfig with `git -C $ZDOTDIR checkout -- <file>`.

## Extensions

Each directory is loaded right after the matching directory of zconfig, and follows the same flags (see [README.md](../README.md#configuration-variables)):

| Directory | Loaded | Flags |
|-----------|--------|-------|
| `lib/` | Every `*.zsh` file is sourced after zconfig's `lib/`, before the user's commands and `apps/`, which can use it | `ZSH_LOAD_LIB` |
| `functions/` | Every file is autoloaded; the directory comes right after zconfig's `functions/` in `fpath` | `ZSH_LOAD_LIB`, `ZSH_LOAD_USER_FUNCS` |
| `apps/` | Every `*.zsh` file is sourced after zconfig's `apps/` | `ZSH_LOAD_LIB`, `ZSH_LOAD_APPS` |

- A missing directory is not an error. Files are loaded in alphabetical order, and symlinks are followed.
- **`lib/` and `apps/`** are sourced from inside a function (`source_zsh_dir`). Declare global variables with `typeset -g` or `export`, as in the files of zconfig: a plain `typeset` creates a local variable, which is gone once the directory is loaded.
- **`apps/`**: a file with the name of one in zconfig (e.g. `fzf.zsh`) adds to that configuration, or overrides part of it; both files are loaded.
- **`functions/`**: one command per file, written like the [commands of zconfig](GUIDELINES.md#commands-functions) (the body only, no function declaration). Files whose names start with `_` or `.` are not autoloaded, and completion functions are not supported. [`fn.zsh`](FN.md) is available but optional, and the lint in `tests/` does not check these files.
- **Names:** a zconfig command of the same name wins over yours, because it comes first in `fpath`; so does a function of zconfig's `lib/`. A function in your `lib/` replaces one of zconfig with the same name. `zcheck` reports the first two cases; avoid all three.
- `reload_zconfig` reloads your `lib/` and `functions/` too. Files in `$ZCONFDIR` are never compiled to `.zwc`.
- Recipes for `zapp` cannot be added here yet (see [ZAPP.md](ZAPP.md#known-gaps)).
