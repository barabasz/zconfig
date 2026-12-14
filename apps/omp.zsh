#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License

# Oh My Posh integration

# Guard: exit immediately using hash table if oh-my-posh is not installed
(( ${+commands[oh-my-posh]} )) || return

# Shell files tracking - keep at the top (after guards)
zfile_track_start ${0:A}

local omp_config="$ZSH_APPS_DIR/omp.yaml"
export OMP_THEME="$omp_config"

if [[ -f "$omp_config" ]]; then
    source_cached_init "$ZSH_CACHE_DIR/omp_init.zsh" \
        "${commands[oh-my-posh]}" "$omp_config" -- oh-my-posh init zsh --config "$omp_config"
else
    source_cached_init "$ZSH_CACHE_DIR/omp_init.zsh" \
        "${commands[oh-my-posh]}" -- oh-my-posh init zsh
fi

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
