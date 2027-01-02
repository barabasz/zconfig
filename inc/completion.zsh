#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start ${0:A}

##
# Completion features
##

autoload -Uz compinit
() {
    setopt localoptions noaliases
    local dump="$ZSH_CACHE_DIR/zcompdump"
    [[ -d ${dump:h} ]] || mkdir -p "${dump:h}"

    # Run full compinit (with compaudit) when the dump is missing, older than
    # 24h, or any fpath directory changed (e.g. after brew install)
    local -a fresh=($dump(N.mh-24L+0))
    if (( ${#fresh} )); then
        local dir
        for dir in $fpath; do
            [[ $dir -nt $dump ]] && { fresh=(); break }
        done
    fi
    if (( ${#fresh} )); then
        compinit -C -d "$dump"
    else
        compinit -d "$dump"
        # compinit leaves a valid dump untouched, so refresh mtime for the 24h window
        [[ -f $dump ]] && touch "$dump"
    fi

    # Compile dump to .zwc when newer so loading it on startup is faster too
    if [[ -s $dump && ( ! -f $dump.zwc || $dump -nt $dump.zwc ) ]]; then
        LC_ALL=C zcompile "$dump" 2>/dev/null
    fi
}

zstyle ':completion:*:*:*:*:*' menu select
zstyle ':completion:*' auto-description 'specify: %d'
# Completions with a cache (e.g. brew) would save it in $ZDOTDIR, the repository
zstyle ':completion:*' cache-path "$ZSH_CACHE_DIR/zcompcache"
zstyle ':completion:*' completer _expand _complete
zstyle ':completion:*' format 'Completing %d'
zstyle ':completion:*' group-name ''
zstyle ':completion:*' list-colors ''
zstyle ':completion:*' list-prompt %SAt %p: Hit TAB for more, or the character to insert%s
zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}'
zstyle ':completion:*' rehash true
zstyle ':completion:*' select-prompt %SScrolling active: current selection at %p%s
zstyle ':completion:*' use-compctl false
zstyle ':completion:*' verbose true
zstyle ':completion:*:kill:*' command 'ps -u $USER -o pid,%cpu,tty,cputime,command'
# fzf-tab: no dot before the matches, it looks bad next to an option (·--help);
# the color shows the group
zstyle ':fzf-tab:*' prefix ''

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
