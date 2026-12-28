#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start ${0:A}

##
# Core environment variables
# Depends on: inc/xdg.zsh
##

## Directory aliases (derived from XDG where applicable)
export CONFDIR=${XDG_CONFIG_HOME:-$HOME/.config}
export CACHEDIR=${XDG_CACHE_HOME:-$HOME/.cache}
export DATADIR=${XDG_DATA_HOME:-$HOME/.local/share}
export STATEDIR=${XDG_STATE_HOME:-$HOME/.local/state}
export BINDIR=${XDG_BIN_HOME:-$HOME/.local/bin}

export LOCALDIR=$HOME/.local
# Without the directory (inc/dirs.zsh creates it) every mktemp would fail
if [[ -d $LOCALDIR/tmp && -w $LOCALDIR/tmp ]]; then
    export TMPDIR=$LOCALDIR/tmp
else
    export TMPDIR=${TMPDIR:-/tmp}
fi
export TMP=$TMPDIR
export TEMP=$TMPDIR
export VENVDIR=$LOCALDIR/venv
export LIBDIR=$LOCALDIR/lib

export DLDIR=${XDG_DOWNLOAD_DIR:-$HOME/Downloads}
export DOCDIR=${XDG_DOCUMENTS_DIR:-$HOME/Documents}

## Java
if [[ $OSTYPE == darwin* ]]; then
    () {
        local target_java_home="/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home"
        [[ -d "$target_java_home" ]] && export JAVA_HOME="$target_java_home"
    }
fi

## macOS Terminal sessions
# /etc/zshrc_Apple_Terminal would keep sessions in $ZDOTDIR/.zsh_sessions, inside
# the repository, and give every window its own history instead of the shared one
[[ $OSTYPE == darwin* ]] && SHELL_SESSIONS_DISABLE=1

## Pager (editors are set in inc/editor.zsh, once PATH is ready)
export PAGER='less -r'

## Shell parameters
# Don't consider certain characters part of the word
WORDCHARS='_-'

# Time format for the 'time' command
TIMEFMT=$'\nreal\t%E\nuser\t%U\nsys\t%S\ncpu\t%P'

## Logging configuration
export LOG_SHOW_ICONS=1  # log.sh: 1 for icons, 0 for nothing
export LOG_COLOR_TEXTS=1 # log.sh: 1 for colors, 0 for white
export LOG_EMOJI_ICONS=0 # log.sh: 1 for emoji, 0 for text

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
