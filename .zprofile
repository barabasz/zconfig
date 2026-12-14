#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start "$ZDOTDIR/.zprofile"

# This file is sourced when a zsh login shell starts (after /etc/zprofile, before .zshrc).

# On macOS, /etc/zprofile runs /usr/libexec/path_helper which pushes /usr/bin
# ahead of user and Homebrew paths; re-apply our priority order from inc/path.zsh
if [[ $OSTYPE == darwin* ]] && (( ${+functions[_zconfig_setup_path]} )); then
    _zconfig_setup_path
fi

# Shell files tracking - keep at the end
zfile_track_end "$ZDOTDIR/.zprofile"
