#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License

# fzf (fuzzy finder) integration

# Guard: exit immediately if fzf is not installed
is_installed fzf || return

# Shell files tracking - keep at the top (after guards)
zfile_track_start ${0:A}

source_cached_init "$ZSH_CACHE_DIR/fzf_init.zsh" "${commands[fzf]}" -- fzf --zsh

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
