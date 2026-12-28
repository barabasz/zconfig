#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License

# GitHub configuration integration

# Guard: exit immediately if GitHub directory does not exist
is_dir "$HOME/GitHub" || return

# Shell files tracking - keep at the top (after guards)
zfile_track_start ${0:A}

# The directory of git repositories (zgit), and the dotfiles repository in it
# (zapp, zdotfiles), only if it exists
export GHDIR="$HOME/GitHub"
[[ -d "$GHDIR/config" ]] && export GHCONFDIR="$GHDIR/config"

# Shell files tracking - keep at the end
zfile_track_end ${0:A}