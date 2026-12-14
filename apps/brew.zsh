#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License

# Homebrew configuration

local brew_mac_path="/opt/homebrew/bin/brew"
local brew_linux_path="/home/linuxbrew/.linuxbrew/bin/brew"

# Guard: exit immediately if Homebrew is not installed on macOS or Linux
is_file "$brew_mac_path" || is_file "$brew_linux_path" || return

# Shell files tracking - keep at the top (after guards)
zfile_track_start ${0:A}

# Homebrew shellenv integration (PATH and fpath are handled by inc/path.zsh)
if [[ -f $brew_mac_path ]]; then
    # Hardcoded variables for macOS (Apple Silicon default - fast startup)
    export HOMEBREW_PREFIX="/opt/homebrew"
    export HOMEBREW_CELLAR="/opt/homebrew/Cellar"
    export HOMEBREW_REPOSITORY="/opt/homebrew"

    # Manpages and Info setup
    [[ -z ${MANPATH-} ]] || export MANPATH=":${MANPATH#:}"
    [[ ":${INFOPATH:-}:" == *":/opt/homebrew/share/info:"* ]] || export INFOPATH="/opt/homebrew/share/info:${INFOPATH:-}"

elif [[ -f $brew_linux_path ]]; then
    # Hardcoded variables for Linux
    export HOMEBREW_PREFIX="/home/linuxbrew/.linuxbrew"
    export HOMEBREW_CELLAR="/home/linuxbrew/.linuxbrew/Cellar"
    export HOMEBREW_REPOSITORY="/home/linuxbrew/.linuxbrew/Homebrew"

    [[ -z ${MANPATH-} ]] || export MANPATH=":${MANPATH#:}"
    [[ ":${INFOPATH:-}:" == *":/home/linuxbrew/.linuxbrew/share/info:"* ]] || export INFOPATH="/home/linuxbrew/.linuxbrew/share/info:${INFOPATH:-}"
fi

# Homebrew environment variables
export HOMEBREW_NO_ENV_HINTS=1
export HOMEBREW_NO_EMOJI=1
export HOMEBREW_LOADED=1

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
