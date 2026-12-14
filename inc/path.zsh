#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start ${0:A}

##
# PATH and fpath configuration
# Runs in .zshenv, and is re-applied in .zprofile on macOS after /etc/zprofile
# (path_helper) so priority order stays defined in one place.
##

# Ensure path arrays maintain unique elements natively in Zsh
typeset -U path fpath manpath cdpath

# Apply priority order to PATH and prepend Homebrew completions to fpath (internal)
_zconfig_setup_path() {
    local -a path_components=()

    ## Highest priority (venvs and language runtimes)
    path_components+=(
        $VENVDIR/python/bin(N)             # 1. Main Python venv
        ${CARGO_HOME:-$HOME/.cargo}/bin(N) # 2. Rust / Cargo
    )

    ## Platform-specific paths and Homebrew completions
    if [[ $OSTYPE == darwin* ]]; then
        path_components+=(
            /opt/homebrew/opt/python@3/libexec/bin(N) # 3. Homebrew Python fallback (before /usr/bin)
            /opt/homebrew/bin(N)
            /opt/homebrew/sbin(N)
            $BINDIR(N)
            $HOME/.local/bin(N)
            $HOME/Library/Python/*/bin(N)
            /Applications/Visual\ Studio\ Code.app/Contents/Resources/app/bin(N)
            /Applications/kitty.app/Contents/MacOS(N)
        )
        fpath=(/opt/homebrew/share/zsh/site-functions(N) $fpath)
    elif [[ $OSTYPE == linux* ]]; then
        path_components+=(
            /home/linuxbrew/.linuxbrew/bin(N)
            /home/linuxbrew/.linuxbrew/sbin(N)
            $BINDIR(N)
            $HOME/.local/bin(N)
            /snap/bin(N)
        )
        fpath=(/home/linuxbrew/.linuxbrew/share/zsh/site-functions(N) $fpath)
    fi

    ## Re-order PATH strictly
    # Prepend target components; typeset -U path keeps the first occurrence
    path=(
        $path_components
        $path
    )

    # Keep only existing directories without external commands
    path=($^path(N-/))
}

_zconfig_setup_path

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
