# zconfig: Installation Instructions

Part of [zconfig](../README.md) documentation.

## Requirements

- [macOS](https://www.apple.com/os/macos/) or Debian-based Linux ([Debian](https://www.debian.org/), [Kali Linux](https://www.kali.org/), [Linux Mint](https://linuxmint.com/), [Ubuntu](https://ubuntu.com/), etc.)
- [curl](https://curl.se/) CLI command available in terminal (see: [How to install curl](#how-to-install-curl))
- [Nerd Font](https://www.nerdfonts.com/) installed and configured in your terminal

To get the most out of zconfig, you’ll want a modern [terminal emulator](https://en.wikipedia.org/wiki/Terminal_emulator). I highly recommend [kitty](https://sw.kovidgoyal.net/kitty/) 😻, [Ghostty](https://ghostty.org/) 👻, [WezTerm](https://wezterm.org/), or [Alacritty](https://alacritty.org/).

## Quick Install (Recommended)

Run this single command:

```bash
/bin/bash -c "$(curl -fsSL https://zconfig.barabasz.in)"
```

The short address redirects to `install.sh` in the repository. If it does not work, use the full one: `https://raw.githubusercontent.com/barabasz/zconfig/HEAD/install.sh`.

The installer will:
1. Check system requirements (macOS or Debian-based Linux) and ask everything it has to ask (see [Questions](#questions))
2. Install `sudo` (Linux, if missing)
3. Sync the clock and update system packages (Linux: `apt update && apt upgrade`)
4. Generate the English [locale](#locale-and-timezone) and install core utilities (Linux: `unzip`, `coreutils`)
5. Install `git`
6. Install Homebrew (if not present)
7. Install utilities: `7z`, `bat`, `curl`, `dasel`, `dig`, `eza`, `fzf`, `gh`, `glow`, `grep`, `htop`, `kitty-terminfo`, `lsof`, `man`, `sed`, `tldr`, `tmux`, `tput`, `yazi`, `yq`, `zoxide`, `zsh`
8. Install `oh-my-posh`, the prompt engine, with Homebrew (like `git` and Homebrew, it is part of zconfig, and a failure stops the installer)
9. Clone the repository to a temporary directory
10. Replace any existing installation with the new clone
11. Create symlink `~/.zshenv` → `~/.local/share/zconfig/.zshenv`
12. Minimize login info (Linux: `.hushlogin`, disable MOTD scripts)
13. Set zsh as your default shell
14. Remove the old installation, and your old settings if you chose so
15. Start zsh with new configuration

Then, if you keep your configuration in a repository, connect it with one command: see [Dotfiles Repository](#dotfiles-repository). Otherwise `zconfig init` creates your settings files when you need them ([USER.md](USER.md)).

### Questions

Every question comes at the beginning, before the first change in the system, and then the installer works on its own. On a clean machine the only one is the password for `sudo`; on macOS only if Homebrew is missing or the default shell is not zsh.

- **Local work in the old code directory:** uncommitted changes, unpushed commits, stashes, and other worktrees of its repository are listed, and are lost (a worktree is cut off from the repository) only after you type `yes`. Work that appears after the answer stops the installer.
- **Your settings in `~/.config/zconfig`:** a directory can be kept (the default), moved to `~/.config/zconfig.bak-<YYYY-MM-DD>` or deleted, and a link can be kept (the default) or removed, never its target. This is done at the very end, after a successful installation. Settings that belong to a git repository, and all settings when there is no terminal, are kept without a question.

Exceptions, which may need you later: `sudo` that has to be set up with the root password, the Xcode Command Line Tools on macOS, and a machine without `git`, where the question about local work comes before the replacement. With `INTERACTIVE=1`, the installer also asks before single steps.

### What Is Replaced

Only the code: the history and the plugins are elsewhere and stay (see [STRUCTURE.md](STRUCTURE.md#installation-layout)). When a step fails, or you press Ctrl+C, the old code and the old `~/.zshenv` come back. A `~/.zshenv` that is not a link to zconfig is kept as `~/.zshenv.bak-<YYYY-MM-DD>`, and a directory that is not zconfig is never removed.

### Installation Directory

The code goes to `~/.local/share/zconfig` (`$XDG_DATA_HOME/zconfig`). Choose another directory with `ZCONFIG_DIR`:

```bash
ZCONFIG_DIR=~/src/zconfig /bin/bash -c "$(curl -fsSL https://zconfig.barabasz.in)"
```

### Locale and Timezone

The installer generates `en_US.UTF-8` and synchronizes the clock, and leaves the timezone alone. Choose your own locale and timezone in your settings, see [USER.md](USER.md#locale-and-timezone).

## Manual Installation

If you prefer to install manually:

1. **Clone** the repository:

   ```zsh
   git clone https://github.com/barabasz/zconfig.git ~/.local/share/zconfig
   ```

2. **Link** the main configuration file. Any clone works, for example a working copy in `~/GitHub/zconfig`: zconfig runs from the directory this link points to.

   ```zsh
   ln -s ~/.local/share/zconfig/.zshenv ~/.zshenv
   ```

3. **Set** zsh as your default shell (if not already):

   ```zsh
   chsh -s $(which zsh)
   ```

4. **Restart** your terminal or run:

   ```zsh
   exec zsh
   ```

   The first startup may take a moment as zconfig will automatically download plugins and compile files for faster loading.

5. **Explore** with the help command:

   ```zsh
   zhelp
   ```

## Dotfiles Repository

zconfig works on its own. To use your settings from another machine, and your configuration of other programs, clone your dotfiles repository (one directory per program, as in `~/.config`) after the installation:

```zsh
zdotfiles owner/repo
```

The whole repository is in `~/.dotfiles` (`$DOTSDIR`, `~dots`), and `~/.config` holds links only to the programs you have connected:

- **Your zconfig settings,** if the repository has them in `zconfig/`, are connected at once, as with [`zconfig link`](USER.md#linking-to-your-dotfiles). They are code that runs at every start of a shell, so the repository must be one you trust.
- **Programs of the installer** (`git` and those of [step 7](#quick-install-recommended)) are linked as with [`zapp link`](ZAPP.md#usage), when they are installed, and have a recipe and configuration in the repository. When something else is in the place of a link, one question lists all such places: files and directories are kept as `.bak`, and links are replaced; the default answer is no, and without a terminal they are skipped. This is done only by the run that connects the repository, so a program that you unlink stays so.
- **Other programs** are never linked automatically. `zapp status` shows them, and `zapp link <app>` links one, see [ZAPP.md](ZAPP.md).

To keep the repository elsewhere, or to use a clone you already have, add the folder. `~/.dotfiles` is then a link to it, and the only place that remembers it; when the repository moves, change that one link:

```zsh
zdotfiles owner/repo ~/GitHub/config
```

Without the folder, `zdotfiles` still finds a clone of the same repository that `~/.config/zconfig` is linked from, when there is no `~/.dotfiles` yet: it makes `~/.dotfiles` a link to that clone, and leads the link of your settings through it.

`zdotfiles` can be run again at any time: it skips what is done, for example after a failure, and never changes another repository or folder that is in the way. When `~/.config` (or the place of a single link) belongs to another repository, nothing is linked there, and the `zconfig link` and `zapp link` commands that would do it are shown. A private GitHub repository is handled too: when the plain clone fails, `zdotfiles` runs `gh auth login` if needed, which also works on a server without a browser, and lets `git` use that login later.

A program whose whole folder is linked writes its files straight to the repository. Put its state and cache in `.gitignore`, so that [`zsync`](#synchronizing-dotfiles) does not commit them.

## Updating

Two commands keep a machine up to date: `zupdate` for zconfig and programs, which only come from outside, and
[`zsync`](#synchronizing-dotfiles) for your [dotfiles](#dotfiles-repository), which also go back to your repository.
Each says in one line when something waits for the other one, as far as the last download or
[check](#automatic-check) knows.

```zsh
zupdate       # Update zconfig
zupdate -a    # Update everything (zconfig, plugins, system packages) and download your dotfiles
zupdate -r    # Update only zconfig, without a look at your dotfiles
zupdate -p    # Update only plugins
zupdate -s    # Update system packages
zupdate -n    # Update zconfig without reloading it in the current shell
```

`zupdate` never commits or pushes your dotfiles, whatever the options.

System packages are those of Homebrew on macOS. On Linux they are those of `apt` and, if it is
installed, of Homebrew. `zupdate -b` and `zupdate -A` choose one manager.

When the update pulls zconfig changes, `zupdate` reloads `functions/` and `lib/`
in the current shell (via `reload_zconfig`), so new versions work right away.
Changes to startup files (`.zshenv`, `.zshrc`, `inc/`, `apps/`, plugin wrappers)
are listed with a hint to run `reload`. `zsync` does the same for changes of your
settings, and `zupdate -a` reloads once for both.

The update of zconfig stops when an installer (e.g. `conda init`) has changed its
startup files; see [USER.md](USER.md#changes-by-installers).

### Synchronizing Dotfiles

```zsh
zsync       # Commit your changes, download and push
zsync -d    # Only download
zsync -c    # Only check both sides
```

`zsync` works on the current branch of `~/.dotfiles`:

1. It lists the changed, deleted and new files, and asks before it commits them all as
   `Sync from <host>`. Check the list: ignored files are the only ones left out. Without a terminal
   it commits nothing.
2. It downloads the changes of other machines, puts your commits on top, and pushes.

After a conflict, a failed download or a failed push your commit stays on this machine, nothing is
forced, and the output says what to do. Commits you have made yourself are pushed without a question,
also without a terminal.

`zsync -d` and `zupdate -a` download only as a fast-forward: your uncommitted files and unpushed commits
stay, and are counted. If they get in the way, nothing is changed, and `zsync` is suggested. The downloaded
files are listed, as for zconfig. Without `~/.dotfiles`, `zsync` is an error, and `zupdate` skips this part.

### Python Environment

`zapp install python` makes a virtual environment, `$VENVDIR/python` (`~/.local/venv/python`), with
`pip` and `pipx`. It is tied to one minor version of Python, so it stops working when the system
moves from, say, 3.14 to 3.15. After the system packages (`-a`, `-s`, `-b`, `-A`), also when their
update failed, `zupdate` checks it, and rebuilds it if any of these is true:

- its Python does not run, or its packages are for another version of Python;
- the current Python has another minor version (a new patch version, such as 3.15.3, is no reason);
- its `pip` or `pipx` does not work.

The current Python is that of Homebrew, and on Linux without it `/usr/bin/python3`. `PATH` does not
matter, so an active environment of a project, conda or pyenv is never used. Without a current Python,
the environment is left as it is, which is an error.

The rebuild keeps the old environment as `python.old` until the new one has `pip` and `pipx`, and brings it
back if that fails, for example without a network. An interrupted rebuild is repeated the next time. The
packages that you installed yourself are installed again, in their newest versions and without their extras
(`name[extra]`). Those from git or a directory, and those without a version for the new Python, are listed
with what to do about them. A shell that is inside the environment is moved to the same place in the new one,
or to its main directory. On Debian and Ubuntu, `/usr/bin/python3` needs the package `python3-venv`; without it,
the error names the command that installs it.

Then the `pipx` applications that do not work are reinstalled, also when the environment itself is current; those
that work with an older Python are left alone. When `pipx` does not know whether an application was installed with
`--preinstall`, it refuses, and `zupdate` shows the command to run.

Without this environment, `zupdate` does nothing here. `zupdate` alone and `zcheck` only say that it is
outdated, and `zupdate -c` also names the applications that do not work. `zapp install python` makes the
same repair.

### Timezone and Locale

On Debian and Ubuntu, `zsync` and `zupdate -a` end with a comparison of the system with your
[locale and timezone](USER.md#locale-and-timezone), and correct what differs. `zupdate -c` only reports
the difference.

### Checking for Updates

To only check for updates, without changing anything, add `-c` (`--check`) to the same choice:

```zsh
zupdate -c       # Check zconfig and your dotfiles
zupdate -c -r    # Check only zconfig
zupdate -c -p    # Check plugins
zupdate -c -a    # Check everything
```

It returns 0 when everything is confirmed up to date, and 1 when there are updates, dotfiles
that are not committed or pushed, or something could not be checked, e.g. without a network; the output says which.
Homebrew and apt are checked against the package lists of their last update
(`brew update`, `apt update`), without `sudo`: apt lists older than 24 hours do not
confirm anything, and the output suggests `sudo apt update`.

### Automatic Check

Once a day zconfig checks by itself whether something waits for `zupdate` or `zsync`. It only checks:
nothing is ever updated, committed or pushed without a command. The check runs in the background, so
it does not slow down the start of the shell, and the next new shell says in one line what it found:

```
zconfig: 3 new commits (zupdate) · dotfiles: 1 new commit, 2 files not committed (zsync)
```

The line appears once for each check, in one terminal only, and leaves out what you have done in the
meantime. A check that fails, for example without a network, says nothing and is repeated after an hour.
`zupdate` and `zsync` count as a check of what they download. `zinfo` shows when the last one succeeded.

For the check, `git fetch` connects to the server of the zconfig repository (GitHub) and to that of your
dotfiles, if you have them, with the access that `git` already has: it never asks for a password. To change
how often it runs, or to turn it off, set the number of hours in your [`zconfig.zsh`](USER.md#settings-files):

```zsh
ZSH_UPDATE_CHECK_INTERVAL=${ZSH_UPDATE_CHECK_INTERVAL:-0}         # 0 = never
ZSH_DOTFILES_CHECK_INTERVAL=${ZSH_DOTFILES_CHECK_INTERVAL:-168}   # Once a week
```

It needs a prompt, so scripts, `zsh -c` and `zsh -ic` never start it.

## Describing the Installation

`zinfo` shows what is useful to know about this installation, for example to paste into a bug report or to an AI assistant. Without options it is a summary; the options choose what else to show:

| Option | Shows |
|--------|-------|
| (none) | The zconfig section, and one line each for your [configuration](USER.md) (how many files and directories are loaded, and the names of those that are not) and the plugins (how many are loaded, and the names of those that are not), then a hint to `zinfo -f` and `zcheck` |
| `-f`, `--full` | Every section, with the hint to `zupdate -c` |
| `-z`, `-s`, `-l`, `-d`, `-e`, `-c`, `-u`, `-p`, `-o`, `-m` | Only the chosen sections, in any combination such as `-le`: zconfig, System, Locale, Directories, Environment, Settings (`-c`, the `ZSH_*` variables), User configuration, Plugins, Options, Modules; long names: `--zconfig`, `--system`, `--locale`, `--dirs`, `--env`, `--config`, `--user`, `--plugins`, `--options`, `--modules` |
| `-r`, `--raw` | Plain text: every section, or with section options only those |

The sections always come in the order of the table below, whatever the order of the options. `-f` with a section option is a usage error (status 2).

| Section | Contents |
|---------|----------|
| zconfig | Version, commit, date, branch, the update state from the last fetch with its time (before any fetch, the time of the clone; `never fetched` if neither is known), how often the [automatic check](#automatic-check) runs and when it last succeeded (`check`), and the startup time of this shell: the total of `zfiles`, the sum of the startup files (`.zshenv`, `.zshrc`, ...), which include the files they source |
| System | System and its version, kernel, architecture (named as in `sysinfo`, e.g. `x64`), the timezone of the system (whatever `TZ` says; `ZSH_TIMEZONE` is under Settings), zsh, `SHELL`, `TERM`, the terminal program, login and interactive shell, `EDITOR`, `VISUAL`, Homebrew with its prefix, oh-my-posh |
| Locale | `LANG`, `LC_ALL`, and each `LC_*` that differs from `LANG`; with `-f`, several `LC_*` with one value take a single `LC_*` line that names the exceptions, while `-l` and `-r` keep one line each (`ZSH_LOCALE` is under Settings) |
| Directories | `ZDOTDIR`, `ZCONFDIR` (with the target of a link, or `(not created)`), `DOTSDIR` (with the target of a link, or `(missing)`), other directories with `(missing)`: `XDG_*`, `ZSH_STATE_DIR`, `ZSH_CACHE_DIR`, `ZSH_PLUGINS_DATA_DIR`, `HISTFILE` |
| Environment | `path` and `fpath`, one directory per line in their order, with `(missing)`, `(not a directory)` and `(duplicate)` marks; with `-f`, three or more unmarked directories of `fpath` in a row under the parent of the first, with subdirectories, take one line such as `/usr/share/zsh/functions/** (28 dirs)` (Debian splits the functions of zsh so; `/*` when there are no subdirectories), while `path`, whose order matters most, `-e` and `-r` list every directory; `SHLVL`; `tmux` and `ssh` (only `yes` or `no`, never the addresses of an ssh connection); `TMPDIR`; `umask`; `HOMEBREW_PREFIX` when System is not shown or has no such row (then `unset`) |
| Settings | Every [configuration variable](USER.md#configuration-variables), with `(default: X)` after a value that differs from the default |
| User configuration | The rows of [`zconfig status`](USER.md#managing-with-zconfig) |
| Plugins | Each plugin with its version or commit, and whether it is loaded |
| Options | The shell options that differ from the zsh defaults, as `setopt` lists them (an option that is on by default and now off as `no<name>`), sorted; those of the shell that runs `zinfo`, not its own local ones |
| Modules | The loaded zsh modules (`$modules`, without those only marked for autoload), sorted |

For example, `zinfo` on a terminal:

```
This is  macos 27.2.1 (Golden Gate) with zsh 5.9 running on arm64 for 27d 19h 50m
Logged in as user@host (192.168.1.50) on  ttys001

zconfig
  version  v2.1.0-17-g1a2b3c4
  date     2026-12-28
  commit   1a2b3c4
  branch   main
  update   current, as of 2026-12-28 09:12
  startup  76,70 ms
  user     4 files and 0 directories loaded
  plugins  4 loaded, not loaded: fzf-tab

zinfo -f for everything, zcheck for health.
```

One section, `zinfo -l`, and the same with `-r` (`zinfo -rl`). A section chosen by name is shown whole: here every `LC_*` on its own line, which `zinfo -f` takes into one `LC_*` line:

```
Locale
  LANG               en_US.UTF-8
  LC_ALL             unset
  LC_CTYPE           pl_PL.UTF-8
  LC_NUMERIC         pl_PL.UTF-8
  ...
  LC_IDENTIFICATION  pl_PL.UTF-8
```

```
[locale]
LANG: en_US.UTF-8
LC_ALL: unset
LC_CTYPE: pl_PL.UTF-8
...
```

And a part of `zinfo -re`, where a list such as `path` takes one line per directory:

```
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

- **It shows only the data of zconfig,** never the whole environment, so tokens and keys in other variables do not end up in what you paste. Every path under the home directory is shown with `~`, in all sections; named directories such as `~zsh` are not used, as they mean nothing to others. `-r` names no user, host or IP address.
- **It is instant:** it does not fetch, so the update state is that of the last fetch. Run `zupdate -c` for the current state ([Updating](#updating)).
- **Options and modules** take one line each, wrapped to the terminal width; with `-r`, a single `options: …` or `modules: …` line.
- **`-r`** prints plain `key: value` lines, grouped in sections under headers such as `[system]`, without colors or other decoration, and numbers with a decimal point in every locale (otherwise they follow `LC_NUMERIC`, as in `zfiles` and `zconfig status`). A list such as `path` is a `path:` line followed by one indented line per directory, so that `diff` shows an added or removed directory as a single line. Use it to paste, or to compare two machines: `diff <(zinfo -r) other-machine.txt`, or one section of them: `diff <(zinfo -rs) other-system.txt`.
- **On a terminal,** the summary and `-f` start with the summary of `sysinfo` and `logininfo` (as after a login with `ZSH_SYS_INFO` and `ZSH_LOGIN_INFO`); chosen sections do not, and end without a hint.
- Without a terminal, e.g. in a pipe or redirected to a file, the output has no colors and no such summary even without `-r`, because the summary names the user, host and IP.

## Troubleshooting

### Shell Starts Slowly

1. Run `zspeed` to benchmark startup time across shell modes
2. Run `zfiles` to identify slow files (> 10ms is suspicious)
3. Use `zwhat -i <command>` to inspect specific tools and their load cost
4. Consider lazy loading heavy apps (see [EXAMPLES.md](EXAMPLES.md#lazy-loading-pattern))
5. Check for unnecessary external commands — prefer zsh builtins

### Function Not Found

1. Run `zman` to list all available functions
2. Run `zwhat <name>` to check if the command exists and where it's defined
3. For `functions/`: verify the file exists and has correct permissions
4. Reload the shell: `reload` or `exec zsh`

### Changes Not Applied

1. Run `reload` to restart the shell with the new configuration; after editing `zconfig.zsh`, open a new terminal instead (see [USER.md](USER.md#managing-with-zconfig))
2. After editing `functions/` or `lib/`: `reload_zconfig` reloads them in the current shell
   (`zupdate` does this automatically after pulling changes)

### Check Installation

Run `zcheck` to verify zconfig installation, the core tools (git, Homebrew, oh-my-posh), directory structure, and loaded components.
`zinfo` shows the state of the installation, and for a bug report `zinfo -r` describes it as plain text ([Describing the Installation](#describing-the-installation)).

## Uninstalling

To remove zconfig:

```zsh
rm ~/.zshenv
rm -rf ~/.local/share/zconfig
```

Your settings, dotfiles, the history, the plugins and the cache stay. To remove them too:

```zsh
rm -rf ~/.config/zconfig ~/.local/state/zsh ~/.local/share/zsh ~/.cache/zsh
```

Then set your shell back to bash (if desired):

```zsh
chsh -s /bin/bash
```

## How to install curl

### macOS

`curl` is pre-installed on macOS. You can verify it by running:

```bash
curl --version
```

### Debian-based Linux

It is extremely unlikely that `curl` is not installed on a Debian-based Linux system, but you can check by running:

```bash
curl --version
```

If `curl` is not installed, you can install it using the package manager:

```bash
# Log in as root
su -
# Update package lists
apt update
# Install curl
apt install curl -y
```
