#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# The code directory is where this file really is: ~/.zshenv is a symlink to it,
# so any clone works, wherever it is
export ZDOTDIR=${${(%):-%x}:A:h}
if [[ ! -r $ZDOTDIR/inc/zfiles.zsh ]]; then
    print -u2 "zconfig: $ZDOTDIR is not a zconfig directory; ~/.zshenv must be a symlink to its .zshenv"
    return 1
fi

# Shell files tracking initialization - keep at the top
source "$ZDOTDIR/inc/zfiles.zsh"
zfile_track_start "$ZDOTDIR/.zshenv"

# XDG Base Directory Specification
source "$ZDOTDIR/inc/xdg.zsh"

# zconfig directories (fixed before the user settings below)
source "$ZDOTDIR/inc/dirs.zsh"

# User settings: ZSH_* variables (see docs/USER.md)
if [[ -r $ZCONFDIR/zconfig.zsh ]]; then
    zfile_track_start "$ZCONFDIR/zconfig.zsh"
    source "$ZCONFDIR/zconfig.zsh"
    zfile_track_end "$ZCONFDIR/zconfig.zsh" $status
fi

# zconfig framework configuration (defaults for what the user did not set)
source "$ZSH_INC_DIR/zconfig.zsh"

# Core environment variables
source "$ZSH_INC_DIR/env.zsh"

# PATH and fpath configuration
source "$ZSH_INC_DIR/path.zsh"

# Default editors (looked up in PATH)
source "$ZSH_INC_DIR/editor.zsh"

# Locale
source "$ZSH_INC_DIR/locales.zsh"

# User environment: exports and PATH, for every shell
if [[ -r $ZCONFDIR/zshenv.zsh ]]; then
    zfile_track_start "$ZCONFDIR/zshenv.zsh"
    source "$ZCONFDIR/zshenv.zsh"
    zfile_track_end "$ZCONFDIR/zshenv.zsh" $status
fi

# Shell files tracking - keep at the end
zfile_track_end "$ZDOTDIR/.zshenv"
