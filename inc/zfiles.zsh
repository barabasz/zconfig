#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#

##
# Shell files tracking infrastructure
##

[[ -o interactive ]] && zmodload zsh/datetime

[[ -o interactive ]] && {
    typeset -A ZFILES
    typeset -A ZFILES_TIME
    typeset -A ZFILES_START
    typeset -a ZFILES_ORDER
}

# Start tracking a sourced file
zfile_track_start() {
    [[ -o interactive ]] || return 0
    local filepath=$1
    this_file=${filepath:t}
    ZFILES[$filepath]=0
    ZFILES_ORDER+=($filepath)
    ZFILES_START[$filepath]=$EPOCHREALTIME
}

# Track this file
zfile_track_start ${0:A}

# End tracking a sourced file
# The optional second argument is the status of source: 126 means a syntax error,
# so the file stays marked as not loaded to the end. Any other status is only that
# of the last command in the file.
zfile_track_end() {
    [[ -o interactive ]] || return 0
    local filepath=$1
    (( ${2:-0} == 126 )) || ZFILES[$filepath]=1
    ZFILES_TIME[$filepath]=$(( (EPOCHREALTIME - ZFILES_START[$filepath]) * 1000 ))
    (( ZSH_ZFILE_DEBUG == 1 )) || return 0
    zfile_dir $filepath
    if [[ $REPLY == user* ]]; then
        zfile_source_time $REPLY/${filepath:t} $ZFILES_TIME[$filepath]
    else
        zfile_source_time ${filepath:t} $ZFILES_TIME[$filepath]
    fi
}

# Get the directory label of a tracked file: "user", or "user/<subdir>", for a
# file of the user in $ZCONFDIR (which can have the same name as one of zconfig),
# otherwise the name of its directory; sets REPLY
zfile_dir() {
    if [[ -n ${ZCONFDIR:-} && $1 == $ZCONFDIR/* ]]; then
        local rel=${1#$ZCONFDIR/}
        if [[ $rel == */* ]]; then
            REPLY=user/${rel:h}
        else
            REPLY=user
        fi
    else
        REPLY=${1:h:t}
    fi
}

# Print source time for a file
zfile_source_time() {
    local file_name="$1"
    local file_time="$2"
    printf "%-20s — %8.2f ms\n" "$file_name" "$file_time"
}

# Source all .zsh files in a directory
# Needed to be defined here to be available in .zshenv
# (will be overridden in lib/varia.zsh)
source_zsh_dir() {
    local f
    for f in $1/*.zsh(N); do
        source "$f"
    done
}

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
