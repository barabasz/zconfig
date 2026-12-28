#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# This file is sourced when a zsh login shell exits.

# User logout actions
if [[ -r $ZCONFDIR/zlogout.zsh ]]; then
    zfile_track_start "$ZCONFDIR/zlogout.zsh"
    source "$ZCONFDIR/zlogout.zsh"
    zfile_track_end "$ZCONFDIR/zlogout.zsh" $status
fi
