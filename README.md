<h1 align="center">zconfig</h1>

<p align="center">
  A complete Zsh environment for macOS and Debian-based Linux:<br>
  one command to install it, the same shell on every machine.
</p>

<p align="center">
  <a href="https://github.com/barabasz/zconfig/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/barabasz/zconfig/actions/workflows/ci.yml/badge.svg?branch=main"></a>
  <a href="https://github.com/barabasz/zconfig/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/barabasz/zconfig"></a>
  <a href="https://github.com/barabasz/zconfig/commits/main"><img alt="Last commit" src="https://img.shields.io/github/last-commit/barabasz/zconfig"></a>
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/github/license/barabasz/zconfig"></a>
  <a href="docs/INSTALL.md#requirements"><img alt="Platforms" src="https://img.shields.io/badge/platform-macOS%20%7C%20Ubuntu%20%7C%20Debian-blue"></a>
</p>

<p align="center">
  <a href="#installation">Installation</a> ·
  <a href="#what-you-get">What you get</a> ·
  <a href="#your-applications-and-dotfiles">Applications and dotfiles</a> ·
  <a href="#everyday-use">Everyday use</a> ·
  <a href="#customization">Customization</a> ·
  <a href="#commands">Commands</a> ·
  <a href="#documentation">Documentation</a>
</p>

<p align="center">
  <img src="zconfig.png" width="800" alt="Animation: a suggestion and the fuzzy completion menu for git, zapp installing Midnight Commander and linking its configuration, and zupdate">
</p>

## Installation

> [!IMPORTANT]
> The installer sets up a whole machine, not only the shell: it sets Zsh as your default shell and installs command-line tools, with Homebrew if it is missing. On Linux, it also updates the system packages.
> You can [read the installer](install.sh) first, or [set up only the shell by hand](docs/INSTALL.md#manual-installation).

```bash
/bin/bash -c "$(curl -fsSL https://zconfig.barabasz.in)"
```

You need `curl` and a terminal with a [Nerd Font](https://www.nerdfonts.com/). The installer normally asks its questions at the start, then works on its own. [INSTALL.md](docs/INSTALL.md) lists every step and tool.

## What You Get

**A shell that is ready to use**

- Suggestions from your history as you type, and syntax highlighting of the command line
- Fuzzy search in the completion menu, the history and files
- A prompt with the current directory, the Git branch and the state of the working tree, drawn by [Oh My Posh](https://ohmyposh.dev/)
- `cd` that remembers your directories, `ls` with icons and `cat` with colors, while scripts and pipes still get the real `ls` and `cat`

**Your applications and settings on every machine**

- `zapp` installs applications and links their configuration, from one short recipe each
- `zdotfiles` connects your dotfiles repository, and `zsync` keeps it the same on every machine
- Once a day, a new shell says in one line when an update or your dotfiles wait ([how it works, and how to turn it off](docs/INSTALL.md#automatic-check))

**A clean home directory**

- One link, `~/.zshenv`, is the only zconfig file directly in your home directory
- Your settings are in `~/.config/zconfig`, apart from the code, so an update never overwrites them

**Speed you can check**

- `zspeed` measures how fast the shell starts on your machine
- `zfiles` shows how long each file takes to load

**Tools for writing your own commands**

- [`fn.zsh`](docs/FN.md) turns a short declaration into a command with `--help`, options, and checked arguments
- Hundreds of helper functions for strings, dates, files, networks and more; `zman` lists them

**Under the hood**

zconfig is written in Zsh and does not depend on Oh My Zsh: it [loads](docs/STRUCTURE.md#startup-order) its own files and plugins such as `fzf-tab`, `zsh-autosuggestions` and `F-Sy-H`. Changed files are [compiled to bytecode](docs/GUIDELINES.md#bytecode-compilation) automatically.

## Your Applications and Dotfiles

Set up a new machine with your own tools and settings in three steps:

```zsh
# 1. Install zconfig
/bin/bash -c "$(curl -fsSL https://zconfig.barabasz.in)"

# 2. Connect your dotfiles: any repository with one directory per program, as in ~/.config
zdotfiles owner/repo

# 3. Add the applications you want
zapp install nvim
```

Step 2 is optional: zconfig works without a dotfiles repository. With one, it links your zconfig settings and the configuration of the tools that the installer has just installed.

`zapp` reads recipes. This one installs Midnight Commander with Homebrew on macOS and with `apt` on Linux. If your dotfiles have an `mc` directory, `zapp` automatically links `~/.config/mc` to it; the `config` block adds a second link, for the skins, which belong in `$XDG_DATA_HOME/mc/skins`:

```kdl
recipe id="mc" schema=1 {
    name "Midnight Commander"
    command "mc"

    install package="midnight-commander" apt="mc"

    config {
        link source="mc/skins" target="$XDG_DATA_HOME/mc/skins"
    }
}
```

```zsh
zapp list                  # What is available
zapp --test install mc     # What would be done, without doing it
zapp install mc            # Install, and link the configuration if you have one
zapp status                # What is installed and linked on this machine
```

If something is missing, `zconfig recipe <name>` starts a recipe of your own. The format is described in [ZAPP.md](docs/ZAPP.md).

## Everyday Use

| Press or type | To |
|---------------|----|
| <kbd>Ctrl</kbd>+<kbd>Space</kbd> | Accept the whole suggestion; <kbd>Ctrl</kbd>+<kbd>→</kbd> accepts one word |
| <kbd>Tab</kbd> | Search the available completions |
| <kbd>↑</kbd> <kbd>↓</kbd> | Go through the history entries that contain what you have typed |
| <kbd>Ctrl</kbd>+<kbd>R</kbd> | Search the whole history |
| <kbd>Esc</kbd> <kbd>Esc</kbd> | Add `sudo` to the command, or to the previous one if the line is empty |
| `cd proj` | Go to the directory you use most that matches `proj` |
| `extract file.tar.gz` | Extract an archive in any common format |
| `zget` | Download the file whose URL is in the clipboard |
| `zwhat <command>` | See what a command is, its version and where it comes from |
| `zgit status` | Fetch and show the state of all repositories in `~/GitHub` (`$GHDIR`) |
| `sslinfo`, `ttfb`, `mdig`, `myip` | Check a certificate, the response time of a server, DNS, your IP addresses |

`zalias` lists the aliases.

## Customization

```zsh
zconfig init               # Create your settings files, with short instructions inside
zconfig rc                 # Edit your aliases, options and key bindings
zconfig function hello     # Write a command of your own
zconfig                    # Show your files, and whether each one has loaded
```

Your `zshrc.zsh` loads last, so your aliases and key bindings win. The parts of zconfig (plugins, aliases, keys, integrations and others) can be turned off with [configuration variables](docs/USER.md#configuration-variables), also for a single shell:

```zsh
ZSH_LOAD_PLUGINS=0 zsh
```

[USER.md](docs/USER.md) describes all the files and settings.

## Commands

`zhelp` shows this list in the terminal, and every command has `--help`.

| Command | Description |
|---------|-------------|
| `zapp` | Install applications and link their configuration ([ZAPP.md](docs/ZAPP.md)) |
| `zdotfiles` | Connect your dotfiles repository ([INSTALL.md](docs/INSTALL.md#dotfiles-repository)) |
| `zconfig` | Manage your settings and extensions ([USER.md](docs/USER.md#managing-with-zconfig)) |
| `zsync` | Synchronize your dotfiles: commit, download and push ([INSTALL.md](docs/INSTALL.md#synchronizing-dotfiles)) |
| `zupdate` | Update zconfig, optionally also plugins and system packages, or only check for updates ([INSTALL.md](docs/INSTALL.md#updating)) |
| `zcheck` | Check the installation and report problems |
| `zinfo` | Show the state of the installation, also as plain text for a bug report ([INSTALL.md](docs/INSTALL.md#describing-the-installation)) |
| `zman`, `zalias` | List all functions, all aliases |
| `zdoc` | Read this documentation in the terminal |
| `zwhat`, `zwhere` | Describe a command, find where it or an alias is defined |
| `zfiles`, `zspeed` | Show the load time of each file, measure the startup |
| `zgit` | Fetch, pull and push many repositories at once |

## Is It for You?

zconfig is a complete, opinionated Zsh environment. It is a good choice if you use several machines, or want a ready-to-use shell without assembling one yourself.

It supports macOS and Debian-based Linux, and only Zsh, not Bash. If you prefer to build your own Zsh environment from individual plugins, a plugin manager such as [antidote](https://github.com/mattmc3/antidote) may suit you better.

## Documentation

### Using zconfig

| Document | Description |
|----------|-------------|
| [INSTALL.md](docs/INSTALL.md) | Installing, dotfiles, updating, [troubleshooting](docs/INSTALL.md#troubleshooting), uninstalling |
| [USER.md](docs/USER.md) | Your settings, configuration variables and extensions |
| [ZAPP.md](docs/ZAPP.md) | Applications and the format of recipes |

### Extending and Developing

| Document | Description |
|----------|-------------|
| [EXAMPLES.md](docs/EXAMPLES.md) | Common patterns with code |
| [FN.md](docs/FN.md) | Writing commands with `fn.zsh` |
| [STRUCTURE.md](docs/STRUCTURE.md) | Directories and the startup order |
| [ZFILES.md](docs/ZFILES.md) | File tracking and load times |
| [GUIDELINES.md](docs/GUIDELINES.md) | Development guidelines and tests |
| [ZSH.md](docs/ZSH.md) | Coding style |
| [NAMING.md](docs/NAMING.md) | Naming conventions |

## License

[MIT](LICENSE)
