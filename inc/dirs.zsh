#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start ${0:A}

##
# zconfig directories: code, user configuration, data, state and cache
# Depends on: ZDOTDIR (set by .zshenv), inc/xdg.zsh
##

## Code (the git repository)
export ZSH_INC_DIR=$ZDOTDIR/inc
export ZSH_LIB_DIR=$ZDOTDIR/lib
export ZSH_APPS_DIR=$ZDOTDIR/apps
export ZSH_FUNCS_DIR=$ZDOTDIR/functions
export ZSH_PLUGINS_DIR=$ZDOTDIR/plugins

## User configuration (zconfig only reads it)
export ZCONFDIR=$XDG_CONFIG_HOME/zconfig

## Dotfiles repository of the user: a clone, or a symlink to one (zdotfiles)
# Always set, also when nothing is there: check the directory, not the variable
export DOTSDIR=$HOME/.dotfiles

## Data, state and cache (outside the repository)
export ZSH_DATA_DIR=$XDG_DATA_HOME/zsh
export ZSH_STATE_DIR=$XDG_STATE_HOME/zsh
export ZSH_CACHE_DIR=$XDG_CACHE_HOME/zsh
export ZSH_PLUGINS_DATA_DIR=$ZSH_DATA_DIR/plugins

# Only interactive shells write there (history, caches, plugin clones); the last
# one is for temporary files (TMPDIR, see inc/env.zsh)
if [[ -o interactive ]]; then
    () {
        local dir
        for dir in $ZSH_STATE_DIR $ZSH_CACHE_DIR $ZSH_PLUGINS_DATA_DIR $HOME/.local/tmp; do
            [[ -d $dir ]] || mkdir -p -m 700 $dir
        done
    }
fi

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
