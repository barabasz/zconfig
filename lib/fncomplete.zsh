#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start ${0:A}

##
# Tab completion of commands built on fn.zsh, from their own declarations
# Depends on: fn.zsh; the completion system (inc/completion.zsh)
# Documentation: docs/FN.md#completion
##

# Use the completion from declarations for all commands in functions/
# Needs the names only: a command is read when Tab is pressed for the first time.
# A completion that the user has for an own command stays, and with -k every one.
# Usage: register_completions [-k]
# Returns: 0 success, 1 no completion system, 2 invalid usage
register_completions() {
    local -a keep
    zparseopts -D -F k=keep 2>/dev/null && (( ARGC == 0 )) || return 2
    (( ${+functions[compdef]} )) || return 1
    local -a names=($ZSH_FUNCS_DIR/[^_.]*(N.:t))
    (( ! ${#names} )) || compdef ${keep:+-n} _fn_completer ${names:#*.zwc}
    [[ -n ${ZCONFDIR:-} ]] || return 0
    names=($ZCONFDIR/functions/[^_.]*(N-.:t))
    (( ! ${#names} )) || compdef -n _fn_completer ${names:#*.zwc}
    return 0
}

# Read the declarations of a command without running it: only the statements
# before _fn_init that declare _fn and its arrays are used. A substitution in them,
# as in [info]="$(get_text)", does run, each time.
# Usage: _fn_read_definitions <command>
# Sets: the locals of _fn_completer, through _fn_init (see there)
# Returns: 0 success, 1 not a command built on fn.zsh, or a wrong declaration
_fn_read_definitions() {
    emulate -L zsh
    setopt noaliases extendedglob
    local _fn_describe=1 body word REPLY
    # Loads an autoloaded function, and does not run it
    [[ ${functions[$1]:-} != *"builtin autoload"* ]] || autoload +X -Uz $1 2>/dev/null || return 1
    body=${functions[$1]:-}
    [[ $body == *$'\n\t'_fn_init\ * ]] || return 1
    # Keep only the statements that declare something for _fn_init
    local declarations=""
    local -a statement=()
    for word in "${(@)${(@z)${body%%$'\n\t'_fn_init *}}}" ';'; do
        if [[ $word == "()" ]] && (( ${#statement} )); then
            # An empty array comes as two words
            statement[-1]+="()"
            continue
        elif [[ $word != (';'|'&&'|'||'|'|'|'&'|$'\n') ]]; then
            statement+=("$word")
            continue
        fi
        [[ ${statement[1]:-} == (local|typeset) && -n ${(M)statement:#_fn(|_[a-z]##)=*} ]] &&
            declarations+="${(j: :)statement}"$'\n'
        statement=()
    done
    functions[_fn_definitions]="${declarations}local -A opts=() args=()"$'\n_fn_init'
    _fn_definitions 2>/dev/null
    unfunction _fn_definitions
    (( ${#def_names} ))
}

# Completion function of all commands built on fn.zsh
_fn_completer() {
    # Set by _fn_init, when called from _fn_read_definitions
    local -a def_args=() def_opts=() def_conflicts=() def_commands=()
    local -A def_names=() def_complete=()
    if ! _fn_read_definitions $service; then
        _default
        return
    fi

    local spec text names action
    local -a fld reply specs=()
    for spec in "${(@)def_opts}"; do
        fld=("${(@s:|:)spec}")
        # Special characters of _arguments
        text=${${fld[3]}//(#m)[\[\]\\]/\\$MATCH}
        _fn_complete_action "${fld[1]}" "${fld[5]}"
        action=$REPLY
        _fn_complete_type "${fld[5]}"
        action=":${${fld[4]%...}//:/\\:}$REPLY:$action"
        if [[ ${fld[1]} == (help|version) && -z ${fld[4]} ]]; then
            names="(- *)"
        else
            # No longer offered after this option: itself and those in conflict
            _fn_complete_excluded "$spec"
            names="($reply)"
            [[ ${fld[4]} != *... ]] || names+="*"
        fi
        # The short form is known but not offered ("!"), or the list would have
        # every option twice
        if [[ -n ${fld[4]} ]]; then
            [[ -z ${fld[2]} ]] || specs+=("!$names-${fld[2]}+[$text]$action")
            specs+=("$names--${fld[1]}=[$text]$action")
        else
            [[ -z ${fld[2]} ]] || specs+=("!$names-${fld[2]}[$text]")
            specs+=("$names--${fld[1]}[$text]")
        fi
    done

    # The subcommands belong to the argument of the type command; without one, to
    # the first argument, unless it has another type
    local -i i=0 commands_at=0
    if (( ${#def_commands} )); then
        commands_at=${def_args[(i)*\|*\|*\|command]}
        (( commands_at <= ${#def_args} )) || [[ ${def_args[1]} == *\|*\|*\|?* ]] || commands_at=1
    fi
    for spec in "${(@)def_args}"; do
        (( i++ ))
        fld=("${(@s:|:)spec}")
        text=${fld[2]:-${fld[1]%...}}
        if (( ! ${+def_complete[${fld[1]%...}]} )) && [[ $i == $commands_at ]]; then
            action=" _fn_complete_commands"
        else
            _fn_complete_action "${fld[1]%...}" "${fld[4]}"
            action=$REPLY
        fi
        if [[ ${fld[1]} == *... ]]; then
            # Any number of values
            specs+=("*:${text//:/\\:}:$action")
        elif [[ ${fld[3]} == o ]]; then
            specs+=("$i::${text//:/\\:}:$action")
        else
            specs+=("$i:${text//:/\\:}:$action")
        fi
    done
    _arguments -s -S : "${(@)specs}"
}

# Names, short and long, that are not offered after an option: its own, unless it
# can repeat, and of those that cannot be used with it
# Usage: _fn_complete_excluded <specification>
# Sets: reply
_fn_complete_excluded() {
    local name group
    local -a fld=("${(@s:|:)1}") longs=()
    for group in "${(@)def_conflicts}"; do
        [[ "|$group|" != *"|${fld[1]}|"* ]] || longs+=(${(s:|:)group})
    done
    if [[ ${fld[4]} == *... ]]; then
        longs=(${longs:#${fld[1]}})
    else
        longs+=(${fld[1]})
    fi
    reply=()
    for name in ${(ok)def_names}; do
        (( ! ${longs[(Ie)${def_names[$name]}]} )) || reply+=($name)
    done
}

# Choose how to complete a value: as the command declares in _fn_complete, or by type
# Usage: _fn_complete_action <name> <type>
# Sets: REPLY (an action of _arguments)
_fn_complete_action() {
    local declared=${def_complete[$1]:-}
    if (( ${+def_complete[$1]} )); then
        case $declared in
            "")       REPLY=" " ;;
            _*|\(*\)) REPLY=$declared ;;
            *)        REPLY=" _fn_complete_lines $declared" ;;
        esac
        return
    fi
    local -a reply
    case ${2%%[\[\(]*} in
        ""|string|file|path) REPLY=_files ;;
        directory) REPLY=_directories ;;
        symlink)   REPLY="_files -g '*(@)'" ;;
        command)   REPLY=" _fn_complete_commands" ;;
        enum)      _fn_parse_enum "$2"; REPLY="($reply)" ;;
        bool)      REPLY="(yes no true false)" ;;
        domain)    REPLY=_hosts ;;
        url)       REPLY=_urls ;;
        *)         REPLY=" " ;;
    esac
}

# Type of a value, as added to its name in the list
# Usage: _fn_complete_type <type>
# Sets: REPLY, empty without a type
_fn_complete_type() {
    _fn_type_label "$1"
    REPLY=${1:+ (${REPLY//:/\\:})}
}

# Complete the names in _fn_commands, followed by the options not used yet
_fn_complete_commands() {
    local -a commands_list=("${(@)def_commands/|/:}") options_list=() excluded=() fld reply
    local -a used=("${(@)words[2,CURRENT-1]}")
    local spec
    local -i ret=1
    _describe -t commands command commands_list && ret=0

    # After "-" the options come from _arguments, and after "--" there are none
    [[ $PREFIX != -* ]] && (( ! ${used[(I)--]} )) || return ret
    for spec in "${(@)def_opts}"; do
        fld=("${(@s:|:)spec}")
        # Short options may be joined, as in -tq
        (( ${used[(I)--${fld[1]}(|=*)]} )) ||
            { [[ -n ${fld[2]} ]] && (( ${used[(I)-(|[^-]*)${fld[2]}*]} )) } || continue
        _fn_complete_excluded "$spec"
        excluded+=($reply)
    done
    for spec in "${(@)def_opts}"; do
        fld=("${(@s:|:)spec}")
        (( ${excluded[(Ie)--${fld[1]}]} )) || options_list+=("--${fld[1]}:${fld[3]}")
    done
    # Not the tag "options": zsh offers it only after "-" (style prefix-needed)
    _describe -t command-options option options_list && ret=0
    return ret
}

# Complete the lines printed by a function
# Usage: _fn_complete_lines <function>
_fn_complete_lines() {
    local -a values=(${(f)"$($1 2>/dev/null)"})
    (( ${#values} )) && compadd -- $values
}

## Values of single commands, named in their _fn_complete

# zconfig <command> <name>: your files of that kind, or a folder to link
_zconfig_names() {
    case ${words[2]} in
        link) _directories ;;
        function|app|lib|recipe)
            local -a reply
            get_user_files ${words[2]} >/dev/null && compadd -- ${${reply:t}%.(zsh|kdl)} ;;
        *)    _message "no name" ;;
    esac
}

# zdoc <file>: names of the files in docs/
_zdoc_names() {
    local -a names=($ZDOTDIR/docs/*.md(N:t:r))
    compadd -- ${(L)names}
}

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
