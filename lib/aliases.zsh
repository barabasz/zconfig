#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start ${0:A}

##
# Functions behind the aliases of inc/aliases.zsh
# A function that replaces a standard command has a name of its own, and only an
# alias points to it: a function named ls or cat would also change what lib/,
# plugins and completion get from these commands.
##

## Defining aliases

# Define aliases only if the command they need is installed
# Usage: alias_if <command> <name=value>...
# Example: alias_if nvim vi='nvim' vim='nvim'
# Returns: 0 success, 1 command not installed, 2 invalid usage
alias_if() {
    (( ARGC >= 2 )) || return 2
    (( ${+commands[$1]} )) || return 1
    builtin alias -- "${@:2}"
}

## Reading definitions

# Find the aliases that zsh files define
# The files are parsed, not loaded: alias and alias_if at the end of a line, with
# an optional comment as the description. Suffix aliases (alias -s) are skipped.
# Usage: get_alias_defs <file>...
# Output: "file line section needs name value description" lines, separated by
#         tabs (stdout); also sets reply to the same fields, seven per alias
# Returns: 0 success, 2 invalid usage
get_alias_defs() {
    (( ARGC )) || return 2
    setopt localoptions extendedglob
    reply=()
    local file line section needs desc def
    local -a words lines
    local -i at n
    for file; do
        [[ -r $file ]] || continue
        section=""
        n=0
        lines=("${(@f)$(<$file)}")
        for line in "${lines[@]}"; do
            (( ++n ))
            [[ $line == '## '* ]] && section=${line#\#\# }
            # Cheap test first: splitting into words is slow for whole files
            [[ $line == *alias* && $line != [[:space:]]#\#* ]] || continue
            words=("${(@Z:c:)line}")
            at=${words[(I)(alias|alias_if)]}
            (( at )) || continue
            desc=""
            [[ ${words[-1]} == \#* ]] && desc=${words[-1]##\#[[:space:]]#}
            needs=""
            [[ ${words[at]} == alias_if ]] && needs=${(Q)words[++at]}
            for def in "${(@)words[at + 1,-1]}"; do
                [[ $def == -s ]] && break
                [[ $def == -* ]] && continue
                def=${(Q)def}
                [[ $def == [^=[:space:]\$\(\)]##=* ]] || break
                reply+=("$file" $n "$section" "$needs" "${def%%=*}" "${def#*=}" "$desc")
            done
        done
    done
    local -i i
    for (( i = 1; i <= ${#reply}; i += 7 )); do
        print -r -- "${(pj:\t:)reply[i,i+6]}"
    done
}

# Read the definitions of zconfig or of the user, in the order of loading, so the
# last definition of a name is the one in use (internal)
# Usage: _alias_defs <zconfig|user>
# Output: none; sets reply as get_alias_defs
_alias_defs() {
    if [[ $1 == user ]]; then
        [[ -n ${ZCONFDIR:-} ]] || { reply=(); return 0 }
        get_alias_defs $ZCONFDIR/{zconfig,zshenv}.zsh $ZCONFDIR/{lib,apps}/*.zsh(N) \
            $ZCONFDIR/{zshrc,zlogin}.zsh >/dev/null
    else
        get_alias_defs $ZDOTDIR/inc/aliases.zsh $ZDOTDIR/apps/*.zsh(N) >/dev/null
    fi
}

# Find where an alias in use is defined
# Zsh does not remember it, so the files are searched. An alias of the user comes
# first; one of zconfig counts only if it still runs the same command.
# Usage: get_alias_source <alias>
# Example: get_alias_source la -> /home/me/.local/share/zconfig/inc/aliases.zsh:37
# Output: file:line (stdout); also sets REPLY
# Returns: 0 found, 1 not an alias, or defined elsewhere, 2 invalid usage
get_alias_source() {
    (( ARGC == 1 )) || return 2
    REPLY=""
    (( ${+aliases[$1]} || ${+galiases[$1]} )) || return 1
    local value=${aliases[$1]-${galiases[$1]}} origin
    local -a reply
    local -i i
    for origin in user zconfig; do
        _alias_defs $origin
        for (( i = ${#reply} - 6; i > 0; i -= 7 )); do
            [[ ${reply[i+4]} == "$1" ]] || continue
            [[ $origin == user || ${reply[i+5]} == "$value" ]] || continue
            REPLY="${reply[i]}:${reply[i+1]}"
            print -r -- "$REPLY"
            return 0
        done
    done
    return 1
}

## Replacements of standard commands

# Show files with bat on a terminal, otherwise run the real cat
# With an option, without a file (input from stdin, e.g. a heredoc), or when the
# output is redirected, the real cat runs, so scripts pasted into the terminal work.
# Usage: bat_cat [cat options] [file]...
# Returns: exit code of bat or cat
bat_cat() {
    if [[ -t 1 ]] && (( ARGC && ! ${#${(M)argv:#-*}} )); then
        command bat -pp "$@"
    else
        command cat "$@"
    fi
}

# List files with eza on a terminal, otherwise run the real ls
# The common options of ls (aAdFhilrRSt1) are translated, because some mean
# something else in eza (-t, -S). Other short options go to the real ls, and with
# a long option the whole command line goes to eza as it is.
# Usage: eza_ls [ls options | eza options] [file]...
# Returns: exit code of eza or ls
eza_ls() {
    [[ -t 1 ]] || { command ls "$@"; return }
    setopt localoptions extendedglob
    local -a flags files
    local arg sort=""
    local -i reverse=0 only_files=0
    for arg; do
        if (( only_files )) || [[ $arg != -?* ]]; then
            files+=("$arg")
        elif [[ $arg == -- ]]; then
            only_files=1
        elif [[ $arg == --* ]]; then
            command eza --icons --group-directories-first "$@"
            return
        elif [[ $arg == -[aAdFhilrRSt1]## ]]; then
            [[ $arg == *[aA]* ]] && flags+=(--all)
            [[ $arg == *d* ]] && flags+=(-d)
            [[ $arg == *F* ]] && flags+=(--classify)
            [[ $arg == *i* ]] && flags+=(--inode)
            [[ $arg == *l* ]] && flags+=(--long)
            [[ $arg == *R* ]] && flags+=(--recurse)
            [[ $arg == *1* ]] && flags+=(--oneline)
            [[ $arg == *S* ]] && sort=size
            [[ $arg == *t* ]] && sort=modified
            [[ $arg == *r* ]] && reverse=1
        else
            command ls "$@"
            return
        fi
    done
    if [[ -n $sort ]]; then
        # ls puts the newest and the largest first, eza last
        flags+=(--sort=$sort)
        (( reverse = ! reverse ))
    else
        flags+=(--group-directories-first)
    fi
    (( reverse )) && flags+=(--reverse)
    command eza --icons ${(u)flags} -- "${files[@]}"
}

# Show three months, or what the arguments of cal ask for
# (cal -3 with a year alone is an error)
# Usage: cal_months [cal arguments]
# Returns: exit code of cal
cal_months() {
    if (( ARGC )); then
        command cal "$@"
    else
        command cal -3
    fi
}

# Show the whole command history, or its last entries
# Usage: history_list [count | fc options]
# Example: history_list 20
# Returns: exit code of fc
history_list() {
    if (( ARGC == 1 )) && [[ $1 == <1-> ]]; then
        fc -l -$1
    else
        fc -l "${@:-0}"
    fi
}

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
