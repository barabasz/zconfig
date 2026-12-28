#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License

# zoxide shell integration

# Guard: exit immediately if zoxide is not installed
is_installed zoxide || return

# Shell files tracking - keep at the top (after guards)
zfile_track_start ${0:A}

source_cached_init "$ZSH_CACHE_DIR/zoxide_init.zsh" "${commands[zoxide]}" -- zoxide init zsh

# Aliases live here and not in inc/aliases.zsh, because cd must stay the builtin
# when z is not defined (e.g. with ZSH_LOAD_APPS=0)
if (( ZSH_LOAD_ALIASES && ${+functions[z]} )); then
    alias_if zoxide cd='z' # Change directory with zoxide
    alias_if zoxide zz='z -' # Previous directory
fi

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
