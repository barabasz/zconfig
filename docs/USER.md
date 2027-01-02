# zconfig: User Configuration

Part of [zconfig](../README.md) documentation.
Your own settings and extensions live in `$ZCONFDIR` (`~/.config/zconfig`), apart from the code of zconfig. zconfig never links or compiles anything there, and writes there only on request: the `zconfig` command creates the files you ask for, or makes `$ZCONFDIR` a link to your folder, [`zdotfiles`](INSTALL.md#dotfiles-repository) does the latter for your repository, and the installer moves or deletes the directory when you [choose so](INSTALL.md#questions). Every file in it is optional. The files can be symlinks, for example to your [dotfiles repository](INSTALL.md#dotfiles-repository). Where the directories are, and when each file loads, is in [STRUCTURE.md](STRUCTURE.md).

```
~/.config/zconfig/
├── zconfig.zsh     # Settings: the ZSH_* variables
├── zshenv.zsh      # Environment of every shell
├── zshrc.zsh       # Interactive shells
├── zlogin.zsh      # Login shells
├── zlogout.zsh     # Login shells, on exit
├── lib/            # Helper functions
├── functions/      # Commands
├── apps/           # Application configuration
└── recipes/        # Recipes for zapp
```

## Managing with `zconfig`

The `zconfig` command shows the state of these files, and creates or edits them in `$EDITOR`; the state of the whole installation is shown by [`zinfo`](INSTALL.md#describing-the-installation). The files of zconfig itself are not edited with it: they belong to the repository, and a change there stops `zupdate` (see [Changes by Installers](#changes-by-installers)).

| Command | Does |
|---------|------|
| `zconfig`, `zconfig status` | Shows which files and directories exist, whether each was loaded in this shell, how long it took, and why a file was not loaded, when that is known |
| `zconfig config`, `env`, `rc`, `login`, `logout` | Edits `zconfig.zsh`, `zshenv.zsh`, `zshrc.zsh`, `zlogin.zsh` or `zlogout.zsh`; the file names without `.zsh` work too (`zconfig zshrc`) |
| `zconfig function <name>` | Edits `functions/<name>`, a [command](#extensions); with no extension: `foo.zsh` is refused |
| `zconfig app <name>`, `zconfig lib <name>` | Edits `apps/<name>.zsh` or `lib/<name>.zsh` |
| `zconfig recipe <name>` | Edits `recipes/<name>.kdl`, a [recipe](ZAPP.md#your-own-recipes) for `zapp` |
| `zconfig function`, `app`, `lib`, `recipe` | Lists the files of that kind |
| `zconfig init` | Creates the missing settings files and the empty `lib/`, `functions/`, `apps/` and `recipes/` |
| `zconfig link <folder>` | Makes `$ZCONFDIR` a link to a folder, see [Linking to Your Dotfiles](#linking-to-your-dotfiles) |

For example, `zconfig status` in a shell started before `apps/bat.zsh` was created:

```
User configuration ~/.config/zconfig
  zconfig.zsh  loaded        0.09 ms
  zshenv.zsh   loaded        0.08 ms
  zshrc.zsh    loaded        0.07 ms
  zlogin.zsh   not loaded    (login shells only)
  zlogout.zsh  exists        (loads on logout)
  lib/         2 libraries   2 loaded  0.21 ms
  functions/   3 functions   1 hidden by zconfig: zupdate
  apps/        1 app config  0 loaded  (created after this shell started)
  recipes/     2 recipes     1 instead of zconfig's: mc
```

A directory without files shows `empty`, and a file or directory that does not exist `not created`: every one of them is optional, so this is the usual state, not an error. Without `$ZCONFDIR`, the header is followed by a hint to run `zconfig init`.

- **A missing file is created when you edit it**, from a short template in `templates/user/` of the repository, which says when the file loads and links here. An existing file opens at once, and is never overwritten.
- **A name you type is checked first**, so that a typo such as `zconfig function zpdate` creates nothing by mistake. For `function`, `app`, `lib` and `recipe`, `zconfig` validates the name, warns about a conflict with zconfig, and then asks, e.g. `Library 'tols' does not exist in ~/.config/zconfig/lib. Create it? [y/N]`. For a command, the same question also chooses the template: `m` (or `y`) for the minimal one, and `f` for the full one, which shows everything [`fn.zsh`](FN.md) can do, so that you keep what you need. Any other answer ends with status 1 and no change. Without a terminal, e.g. in a script, it does not ask: it reports that the file does not exist and returns 1. The settings files have fixed names, so they are created without a question, as is everything `init` creates.
- **Names** are letters, digits, `_` and `-`, starting with a letter or digit, so a file can never land outside `$ZCONFDIR`. A command with a name that zconfig uses is still created, with a warning, because it would not be used (see [Extensions](#extensions)).
- **`$ZCONFDIR` can be a symlink,** e.g. to a dotfiles repository: files are created in its target, and the link stays. `zconfig link` creates it.
- **After an edit,** `zconfig` says how to apply it: `reload_zconfig` for `lib/` and `functions/`, `reload` for the others, and a new terminal for `zconfig.zsh`. `reload` is not enough there: the variables are exported, so the reloaded shell inherits the old values, and `${NAME:-value}` keeps them. For `zshenv.zsh`, `reload` works in the current terminal, but programs started before keep the values they have inherited.
- `zcheck` reports the settings files and the conflicting names too, warns when your settings are not those in `~/.dotfiles/zconfig`, which `zsync` updates, and suggests `zconfig init` when there are no settings files yet.

### Linking to Your Dotfiles

`zconfig link <folder>` makes `$ZCONFDIR` a symlink to a folder, for example the `zconfig/` directory of your [dotfiles repository](INSTALL.md#dotfiles-repository), so that the same configuration is used on every machine. `zdotfiles` does this for you; use the command for another folder, or after you have declined it there. Nothing is ever removed:

- **The folder** must exist; the link points to its absolute path, and symlinks in it are kept: a link to `~/.dotfiles/zconfig` still works when `~/.dotfiles` points elsewhere later. When it holds none of your files (the five settings files, `lib/`, `functions/`, `apps/` or `recipes/`), it is probably a wrong path, and `zconfig` asks before it links it.
- **No `$ZCONFDIR` yet:** the link is created, and the missing parent directory too.
- **`$ZCONFDIR` is a link already:** to the same folder, nothing is done (status 0), unless you give a path in `~/.dotfiles` and the link goes past it; then, and for a link to another folder, `zconfig` asks before it replaces the link. Only the link is replaced: its old target stays.
- **`$ZCONFDIR` is a folder:** after a question, it is moved to a backup next to it, `~/.config/zconfig.bak-<YYYY-MM-DD>` (or with `-2`, `-3`... if that name is taken), and only then the link takes its place; `zconfig` says where the backup is. When it is the given folder itself, e.g. because all of `~/.config` is a link to your dotfiles, nothing is done (status 0). A folder inside `$ZCONFDIR` cannot be linked, because it would move away with it.
- Every question defaults to no. Without a terminal, `zconfig` does not ask: it reports what it would ask, changes nothing, and returns 1.

After the change, open a new terminal: `reload` would keep the old values of `zconfig.zsh`.

## Settings Files

| File | Loaded | Use it for |
|------|--------|------------|
| `zconfig.zsh` | Every shell, in `.zshenv`, before the defaults of `inc/zconfig.zsh` | [Configuration variables](#configuration-variables): `ZSH_*` |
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

The locale and the timezone are described [below](#locale-and-timezone).

**`zshenv.zsh`** can change `path`. On macOS, login shells put the directories of zconfig first again after `path_helper`, so a directory added here stays in `PATH`, after them.

### Locale and Timezone

Messages are always in English. `ZSH_LOCALE` in `zconfig.zsh` chooses the regional formats (dates, numbers, sorting), and `ZSH_TIMEZONE` the timezone:

```zsh
ZSH_LOCALE=${ZSH_LOCALE:-pl_PL.UTF-8}
ZSH_TIMEZONE=${ZSH_TIMEZONE:-Europe/Warsaw}
```

On Debian and Ubuntu, these also need a change in the system: the locale must be generated, and the timezone is that of the whole system. `zdotfiles`, `zconfig link`, `zconfig config`, `zsync` and `zupdate -a` make it, when the system differs from the file, after a line that says what changes; `sudo` may then ask for your password. The default locale of the system stays as it is. A wrong value, or a system that cannot be changed (e.g. a container without systemd), gives a warning, and the command goes on. `zcheck` and `zupdate -c` only report a difference, and the start of a shell never checks it.

On macOS, nothing is changed or reported: `ZSH_TIMEZONE` does nothing there. `zinfo` shows the timezone of the system on both.

### Changes by Installers

Programs such as `conda init` or `rustup` add lines to `${ZDOTDIR:-$HOME}/.zshrc` or `.zshenv`, which are files of the zconfig repository. Such a change stops `zupdate`, and a reinstallation removes it. Other installers, such as Homebrew, write to `~/.zprofile` or `~/.zshrc`, which zsh never reads, because `ZDOTDIR` points to zconfig.

`zcheck` reports both cases and names the user file for each. Move the added lines there, then restore the files of zconfig with `git -C $ZDOTDIR checkout -- <file>`.

### Aliases

`zalias` lists the aliases of zconfig and yours: what each one runs, which program it is missing, and which ones you have changed. `zalias <keyword>` filters them, and `zalias -l` shows the file and line of each definition. A comment at the end of the line is the description of your alias.

On a terminal, `ls` and `cat` use eza and bat. In a pipe, a redirection or a heredoc, and with options that eza or bat would not understand, the real `ls` and `cat` run.

An alias in `zshrc.zsh` replaces one of zconfig with the same name, and `unalias <name>` removes one. `ZSH_LOAD_ALIASES=0` turns off all aliases of zconfig. `alias_if` defines an alias only when its program is installed, so the same file works on every machine:

```zsh
alias_if code vsc='code' # Visual Studio Code
```

### Colors

Commands print colors on a terminal, and plain text in files and pipes. `NO_COLOR=1` turns colors off on a terminal too, and `FORCE_COLOR=1` keeps them in a pipe, e.g. `FORCE_COLOR=1 zman | less -R`. Set `FORCE_COLOR` for one command only: exported, it would put color codes in every file and pipe. Your own commands get the same with [`printc`](ZSH.md#colors).

## Configuration Variables

All configuration variables are defined in `inc/zconfig.zsh` with sensible defaults. Set your own values in [`zconfig.zsh`](#settings-files), or for one shell before it starts (e.g., `ZSH_DEBUG=0 zsh`).

| Variable | Default | Description |
|----------|---------|-------------|
| `ZSH_DEBUG` | 1 | Enable debug messages |
| `ZSH_ZFILE_DEBUG` | 0 | Enable file tracking debug messages |
| `ZSH_LOGIN_INFO` | 0 | Show login info on startup |
| `ZSH_SYS_INFO` | 0 | Show system info on startup |
| `ZSH_AUTOCOMPILE` | 1 | Auto-compile `.zsh` to `.zwc` bytecode |
| `ZSH_LOCALE` | `en_US.UTF-8` | Regional formats, see [Locale and Timezone](#locale-and-timezone) |
| `ZSH_TIMEZONE` |  | Timezone of the system on Debian and Ubuntu; empty keeps the present one, see [Locale and Timezone](#locale-and-timezone) |
| `ZSH_UPDATE_CHECK_INTERVAL` | 24 | Hours between two [automatic checks](INSTALL.md#automatic-check) for new commits of zconfig; `0` turns them off |
| `ZSH_DOTFILES_CHECK_INTERVAL` | 24 | The same for your dotfiles |
| `ZSH_LOAD_LIB` | 1 | Load library files from `lib/` (also yours in `~/.config/zconfig`); `0` also turns off everything built on them: `functions/`, aliases, `apps/`, `plugins/` and auto-compilation |
| `ZSH_LOAD_USER_FUNCS` | 1 | Load commands from `functions/` (also yours in `~/.config/zconfig`) |
| `ZSH_LOAD_SHELL_FUNCS` | 1 | Autoload shell functions (zargs, zmv, etc.) |
| `ZSH_LOAD_APPS` | 1 | Load app configurations from `apps/` (also yours in `~/.config/zconfig`) |
| `ZSH_LOAD_PLUGINS` | 1 | Load plugins from `plugins/` |
| `ZSH_PLUGINS_AUTOINSTALL` | 1 | Auto-install missing plugins |
| `ZSH_LOAD_KEYS` | 1 | Load key bindings from `keys.zsh` |
| `ZSH_LOAD_ALIASES` | 1 | Load aliases (listed by `zalias`) |
| `ZSH_LOAD_COLORS` | 1 | Load colors from `colors.zsh` |
| `ZSH_LOAD_COMPLETION` | 1 | Load completion config from `completion.zsh` |
| `ZSH_LOAD_HASHDIRS` | 1 | Load directory hashes from `hashdirs.zsh` |
| `ZSH_LOAD_OPTIONS` | 1 | Load shell options from `options.zsh` |

`EDITOR` and `VISUAL` are chosen from the installed programs: the first of `nvim`, `vim`, `nano`, `vi`, and VS Code as `VISUAL` outside SSH sessions. To use another editor, export these variables in `zshenv.zsh`.

Examples:

```zsh
# Minimal shell (no apps, no plugins)
ZSH_LOAD_APPS=0 ZSH_LOAD_PLUGINS=0 zsh

# Debug a plugin issue
ZSH_LOAD_PLUGINS=0 zsh

# Quiet mode (no debug output)
ZSH_DEBUG=0 zsh
```

## Extensions

Each directory is loaded right after the matching directory of zconfig, and follows the same flags (see [Configuration Variables](#configuration-variables)):

| Directory | Loaded | Flags |
|-----------|--------|-------|
| `lib/` | Every `*.zsh` file is sourced after zconfig's `lib/`, before the user's commands and `apps/`, which can use it | `ZSH_LOAD_LIB` |
| `functions/` | Every file is autoloaded; the directory comes right after zconfig's `functions/` in `fpath` | `ZSH_LOAD_LIB`, `ZSH_LOAD_USER_FUNCS` |
| `apps/` | Every `*.zsh` file is sourced after zconfig's `apps/` | `ZSH_LOAD_LIB`, `ZSH_LOAD_APPS` |

- A missing directory is not an error. Files are loaded in alphabetical order, and symlinks are followed.
- **`lib/` and `apps/`** are sourced from inside a function (`source_zsh_dir`). Declare global variables with `typeset -g` or `export`, as in the files of zconfig: a plain `typeset` creates a local variable, which is gone once the directory is loaded.
- **`apps/`**: a file with the name of one in zconfig (e.g. `fzf.zsh`) adds to that configuration, or overrides part of it; both files are loaded.
- **`functions/`**: one command per file, written like the [commands of zconfig](GUIDELINES.md#commands-functions) (the body only, no function declaration). Files whose names start with `_` or `.` are not autoloaded. [`fn.zsh`](FN.md) is available but optional; with it, your command also [completes with Tab](FN.md#completion), and the lint in `tests/` does not check these files.
- **Names:** a zconfig command of the same name wins over yours, because it comes first in `fpath`; so does a function of zconfig's `lib/`. A function in your `lib/` replaces one of zconfig with the same name. `zcheck` reports the first two cases; avoid all three.
- `zman` lists your commands and functions too, marked with `user` (`zman -u` shows only them), and `zwhat` describes them. The description is `[info]` of `fn.zsh` or the first comment in a command, and the comment above a function in `lib/`.
- `reload_zconfig` reloads your `lib/` and `functions/` too, also a directory that did not exist when the shell started. Files in `$ZCONFDIR` are never compiled to `.zwc`.
- **`recipes/`** is not loaded: `zapp` reads it when it runs, and there your recipe wins (see [ZAPP.md](ZAPP.md#your-own-recipes)).
