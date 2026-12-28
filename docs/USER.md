# zconfig: User Configuration

Part of [zconfig](../README.md) documentation.
Your own settings and extensions live in `$ZCONFDIR` (`~/.config/zconfig`), apart from the code of zconfig. zconfig never links or compiles anything there, and writes there only on request: the `zconfig` command creates the files you ask for, or makes `$ZCONFDIR` a link to your folder, and the installer a missing `zconfig.zsh` with your locale. Every file in it is optional. The files can be symlinks, for example to your [dotfiles repository](INSTALL.md#dotfiles-repository). Where the directories are, and when each file loads, is in [STRUCTURE.md](STRUCTURE.md).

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

## Managing with `zconfig`

The `zconfig` command shows the state of these files, and creates or edits them in `$EDITOR`. The files of zconfig itself are not edited with it: they belong to the repository, and a change there stops `zupdate` (see [Changes by Installers](#changes-by-installers)).

| Command | Does |
|---------|------|
| `zconfig`, `zconfig status` | Shows which files and directories exist, whether each was loaded in this shell, how long it took, and why a file was not loaded, when that is known |
| `zconfig config`, `env`, `rc`, `login`, `logout` | Edits `zconfig.zsh`, `zshenv.zsh`, `zshrc.zsh`, `zlogin.zsh` or `zlogout.zsh`; the file names without `.zsh` work too (`zconfig zshrc`) |
| `zconfig function <name>` | Edits `functions/<name>`, a [command](#extensions); with no extension: `foo.zsh` is refused |
| `zconfig app <name>`, `zconfig lib <name>` | Edits `apps/<name>.zsh` or `lib/<name>.zsh` |
| `zconfig function`, `app`, `lib` | Lists the files of that kind |
| `zconfig init` | Creates the missing settings files and the empty `lib/`, `functions/` and `apps/` |
| `zconfig info`, `zconfig info --raw` | Describes this installation, see [Describing the Installation](#describing-the-installation) |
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
```

A directory without files shows `empty`, and a file or directory that does not exist `not created`: every one of them is optional, so this is the usual state, not an error. Without `$ZCONFDIR`, the header is followed by a hint to run `zconfig init`.

- **A missing file is created when you edit it**, from a short template in `templates/user/` of the repository, which says when the file loads and links here. An existing file opens at once, and is never overwritten.
- **A name you type is checked first**, so that a typo such as `zconfig function zpdate` creates nothing by mistake. For `function`, `app` and `lib`, `zconfig` validates the name, warns about a conflict with zconfig, and then asks, e.g. `Function 'zpdate' does not exist in ~/.config/zconfig/functions. Create it? [y/N]`. Only `y` creates the file; any other answer ends with status 1 and no change. Without a terminal, e.g. in a script, it does not ask: it reports that the file does not exist and returns 1. The settings files have fixed names, so they are created without a question, as is everything `init` creates.
- **Names** are letters, digits, `_` and `-`, starting with a letter or digit, so a file can never land outside `$ZCONFDIR`. A command with a name that zconfig uses is still created, with a warning, because it would not be used (see [Extensions](#extensions)).
- **`$ZCONFDIR` can be a symlink,** e.g. to a dotfiles repository: files are created in its target, and the link stays. `zconfig link` creates it.
- **After an edit,** `zconfig` says how to apply it: `reload_zconfig` for `lib/` and `functions/`, `reload` for the others, and a new terminal (or `reload`) for `zconfig.zsh` and `zshenv.zsh`, whose values programs started before have inherited.
- `zcheck` reports the settings files and the conflicting names too, and suggests `zconfig init` when there are no settings files yet.
- **Options:** besides `-h` and `-v`, which work everywhere, an option may belong to one command: `-r`/`--raw` works only with `info`, and any other command refuses it with status 2.

### Describing the Installation

`zconfig info` shows what is useful to know about this installation, for example to paste into a bug report or to an AI assistant:

| Section | Contents |
|---------|----------|
| zconfig | Version, commit, date, branch, the update state from the last fetch with its time (before any fetch, the time of the clone; `never fetched` if neither is known), and the startup time of this shell: the total of `zfiles`, the sum of the startup files (`.zshenv`, `.zshrc`, ...), which include the files they source |
| System | System and its version, kernel, architecture (named as in `sysinfo`, e.g. `x64`), zsh, `SHELL`, `TERM`, the terminal program, login and interactive shell, `EDITOR`, `VISUAL`, Homebrew with its prefix, oh-my-posh |
| Locale | `LANG`, `LC_ALL`, and each `LC_*` that differs from `LANG`; on a terminal, several `LC_*` with one value take a single `LC_*` line that names the exceptions, and `--raw` keeps one line each (`ZSH_LOCALE` is under Settings) |
| Directories | `ZDOTDIR`, `ZCONFDIR` (with the target of a link, or `(not created)`), other directories with `(missing)`: `XDG_*`, `ZSH_STATE_DIR`, `ZSH_CACHE_DIR`, `ZSH_PLUGINS_DATA_DIR`, `HISTFILE` |
| Environment | `path` and `fpath`, one directory per line in their order, with `(missing)`, `(not a directory)` and `(duplicate)` marks; on a terminal, three or more unmarked directories of `fpath` in a row under the parent of the first, with subdirectories, take one line such as `/usr/share/zsh/functions/** (28 dirs)` (Debian splits the functions of zsh so; `/*` when there are no subdirectories), while `path`, whose order matters most, and `--raw` list every directory; `SHLVL`; `tmux` and `ssh` (only `yes` or `no`, never the addresses of an ssh connection); `TMPDIR`; `umask`; `HOMEBREW_PREFIX` as `unset` when System has no such row |
| Settings | Every [configuration variable](../README.md#configuration-variables), with `(default: X)` after a value that differs from the default |
| User configuration | The rows of `zconfig status` |
| Plugins | Each plugin with its version or commit, and whether it is loaded |
| Options | The shell options that differ from the zsh defaults, as `setopt` lists them (an option that is on by default and now off as `no<name>`), sorted; those of the shell that runs `zconfig info`, not its own local ones |
| Modules | The loaded zsh modules (`$modules`, without those only marked for autoload), sorted |

For example, the start of `zconfig info` on a terminal, and the same part of `zconfig info --raw`:

```
This is  macos 27.2.1 (Golden Gate) with zsh 5.9 running on arm64 for 27d 19h 50m
Logged in as user@host (192.168.1.50) on  ttys001

zconfig
  version  v2.1.0-3-g5bf6169
  date     2026-12-27
  commit   5bf6169
  branch   main
  update   current, as of 2026-12-27 22:35
  startup  95,48 ms
...
Locale
  LANG        en_US.UTF-8
  LC_ALL      unset
  LC_*        pl_PL.UTF-8 (except LC_MESSAGES)
```

```
[zconfig]
version: v2.1.0-3-g5bf6169
...
startup: 95.48 ms
...
[environment]
path:
  ~/.local/bin
  /opt/homebrew/bin
  /usr/local/bin (missing)
  /usr/bin
  /bin
  /usr/bin (duplicate)
```

The first two lines show the icons of a [Nerd Font](https://www.nerdfonts.com) between the spaces, which a font without them shows as a blank or a box.

- **It shows only the data of zconfig,** never the whole environment, so tokens and keys in other variables do not end up in what you paste. Every path under the home directory is shown with `~`, in all sections; named directories such as `~zsh` are not used, as they mean nothing to others. `--raw` names no user, host or IP address.
- **It is instant:** it does not fetch, so the update state is that of the last fetch. Run `zupdate -c` for the current state ([INSTALL.md](INSTALL.md#updating)).
- **Options and modules** take one line each, wrapped to the terminal width; with `--raw`, a single `options: …` or `modules: …` line.
- **`--raw`** prints plain `key: value` lines, grouped in sections under headers such as `[system]`, without colors or other decoration, and numbers with a decimal point in every locale (on a terminal, they follow `LC_NUMERIC`, as in `zfiles` and `zconfig status`). A list such as `path` is a `path:` line followed by one indented line per directory, so that `diff` shows an added or removed directory as a single line. Use it to paste, or to compare two machines: `diff <(zconfig info -r) other-machine.txt`.
- **On a terminal,** it starts with the summary of `sysinfo` and `logininfo` (as after a login with `ZSH_SYS_INFO` and `ZSH_LOGIN_INFO`).
- Without a terminal, e.g. in a pipe or redirected to a file, the output has no colors and no such summary even without `--raw`, because the summary names the user, host and IP.

### Linking to Your Dotfiles

`zconfig link <folder>` makes `$ZCONFDIR` a symlink to a folder, for example the `zconfig/` directory of your [dotfiles repository](INSTALL.md#dotfiles-repository), so that the same configuration is used on every machine. Nothing is ever removed:

- **The folder** must exist; the link points to its absolute path. When it holds none of your files (the five settings files, `lib/`, `functions/` or `apps/`), it is probably a wrong path, and `zconfig` asks before it links it.
- **No `$ZCONFDIR` yet:** the link is created, and the missing parent directory too.
- **`$ZCONFDIR` is a link already:** to the same folder, nothing is done (status 0); to another one, `zconfig` asks before it replaces the link. Only the link is replaced: its old target stays.
- **`$ZCONFDIR` is a folder:** after a question, it is moved to a backup next to it, `~/.config/zconfig.bak-<YYYY-MM-DD>` (or with `-2`, `-3`... if that name is taken), and only then the link takes its place; `zconfig` says where the backup is. A folder inside `$ZCONFDIR` cannot be linked, because it would move away with it.
- Every question defaults to no. Without a terminal, `zconfig` does not ask: it reports what it would ask, changes nothing, and returns 1.

After the change, run `reload`, or open a new terminal.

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
