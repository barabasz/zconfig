#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start ${0:A}

##
# Function metadata and argument parsing library
# Provides standardized help generation, option parsing, argument validation, and type checking.
# Depends on: print.zsh (printe, printi), color variables ($r, $g, $y, $c, $p, $x),
#             strings.zsh (clean_ansi), date.zsh (days_in_month), zsh/parameter (functions_source);
#             optional: git.zsh (get_git_version)
# Documentation: docs/FN.md
##

# Type validation patterns (extensible - add custom types here)
# Each key is a type name, value is an extended regex pattern
typeset -gA _FN_TYPES=(
    [string]='^.*$'
    [char]='^.$'
    [digit]='^[0-9]$'
    [integer]='^[-+]?[0-9]+$'
    [float]='^[-+]?([0-9]+(\.[0-9]*)?|\.[0-9]+)([eE][-+]?[0-9]+)?$'
    [date]='^[0-9]{4}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])$'
    [time]='^([01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]$'
    [datetime]='^[0-9]{4}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])T([01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]$'
    [bool]='^(true|false|yes|no|1|0)$'
    [ipv4]='^((25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])\.){3}(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])$'
    [ipv6]='^([0-9a-fA-F]{1,4}:){7}[0-9a-fA-F]{1,4}$|^::$|^([0-9a-fA-F]{1,4}:){1,7}:$|^:(:([0-9a-fA-F]{1,4})){1,7}$|^([0-9a-fA-F]{1,4}:){1,6}:[0-9a-fA-F]{1,4}$|^([0-9a-fA-F]{1,4}:){1,5}(:[0-9a-fA-F]{1,4}){1,2}$|^([0-9a-fA-F]{1,4}:){1,4}(:[0-9a-fA-F]{1,4}){1,3}$|^([0-9a-fA-F]{1,4}:){1,3}(:[0-9a-fA-F]{1,4}){1,4}$|^([0-9a-fA-F]{1,4}:){1,2}(:[0-9a-fA-F]{1,4}){1,5}$|^[0-9a-fA-F]{1,4}:(:[0-9a-fA-F]{1,4}){1,6}$'
    [email]='^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$'
    [domain]='^([a-zA-Z0-9]([a-zA-Z0-9-]*[a-zA-Z0-9])?\.)+[a-zA-Z]{2,}$'
    [url]='^[a-zA-Z][a-zA-Z0-9+.-]*://[^[:space:]]+$'
    # These have to exist on disk, which _fn_validate_type checks
    [file]='.'
    [directory]='.'
    [path]='.'
    [symlink]='.'
)

# Human-readable type descriptions for error messages
typeset -gA _FN_TYPE_DESC=(
    [string]="any text"
    [char]="a single character"
    [digit]="a single digit (0-9)"
    [integer]="an integer"
    [float]="a number"
    [date]="a date (YYYY-MM-DD)"
    [time]="a time (HH:MM:SS)"
    [email]="an email address"
    [domain]="a domain name"
    [url]="a URL"
    [datetime]="a date with time (YYYY-MM-DDTHH:MM:SS)"
    [ipv4]="an IPv4 address (e.g., 192.168.1.1)"
    [ipv6]="an IPv6 address (e.g., 2001:db8::1)"
    [bool]="true/false, yes/no or 1/0"
    [file]="an existing, readable file"
    [directory]="an existing directory"
    [path]="an existing file or directory"
    [symlink]="a symbolic link"
)

# _fn_print - Run a command that prints, without colors if they are not wanted
# They are not with NO_COLOR (https://no-color.org) and when stdout is not a terminal.
# The codes are removed from the finished text, because they are also in the
# declarations of a command, expanded before _fn_init.
# Usage: _fn_print <command> [argument...]
_fn_print() {
    local REPLY
    if [[ -z ${NO_COLOR:-} && -t 1 ]]; then
        "$@"
    else
        local plain
        plain=$("$@" 2>&1)
        clean_ansi "$plain"
    fi
}

# _fn_printe - Print an error message to stderr, like printe
# Usage: _fn_printe <message>
_fn_printe() {
    _fn_print printe "$1" >&2
}

# _fn_section - Print section header
# Usage: _fn_section "Section Title"
# Prints a formatted section header
_fn_section() {
    print "\n${y}$1:${x}"
}

# _fn_description - Print function description
# Usage: _fn_description "Description text"
# Normalizes whitespace (2+ spaces → 1), trims leading spaces, adds 2-space indent
_fn_description() {
    local line
    for line in "${(@f)1}"; do
        # Collapse runs of spaces, drop one leading space, indent by two
        while [[ $line == *"  "* ]]; do line=${line//  / }; done
        print -r -- "  ${line# }"
    done
}

# _fn_parse_url_schemas - Parse url type with optional schema list
# Usage: _fn_parse_url_schemas "url[http,https,ftp]"
# Sets: reply=(base schemas) - base is "url" (or empty), schemas a comma-separated list or empty
_fn_parse_url_schemas() {
    local type="$1"
    reply=("" "")

    if [[ "$type" =~ '^(url)\[([a-zA-Z0-9,+-]+)\]$' ]]; then
        reply=("${match[1]}" "${match[2]}")
    elif [[ "$type" == "url" ]]; then
        reply=(url "")
    fi
}

# _fn_parse_enum - Parse a list of allowed words
# Usage: _fn_parse_enum "enum[json,yaml]"
# Sets: reply=(word...), empty if the type is not a correct enum
# Returns: 0 if correct, 1 otherwise
_fn_parse_enum() {
    reply=()
    [[ $1 == enum\[*\] ]] || return 1
    local -a words=("${(@s:,:)${1#enum\[}%\]}")
    local word
    for word in "${(@)words}"; do
        # Not empty, and nothing that Tab completion would take as syntax
        [[ -n $word && $word != *[[:space:]\(\)\[\]\\:\;\"\'\`\$]* ]] || return 1
    done
    (( ${#words} == ${#${(@u)words}} )) || return 1
    reply=($words)
}

# _fn_type_label - Name of a type as shown in the help
# Usage: _fn_type_label <type>
# Sets: REPLY
_fn_type_label() {
    local -a reply
    REPLY=${1:-string}
    ! _fn_parse_enum "$REPLY" || REPLY=${(j:|:)reply}
}

# _fn_parse_ranged_type - Parse type with optional range
# Usage: _fn_parse_ranged_type "integer[3;9]" or "float(0;1]"
# Sets: reply=(base min max min_inc max_inc)
#   min, max: bounds, empty if there is none
#   min_inc/max_inc: 1 if inclusive ([ or ]), 0 if exclusive (( or ))
_fn_parse_ranged_type() {
    local MATCH MBEGIN MEND
    local -a match mbegin mend
    if [[ $1 =~ '^([a-z]+)(\[|\()([-0-9.]*);([-0-9.]*)(\]|\))$' ]]; then
        reply=("${match[1]}" "${match[3]}" "${match[4]}" 1 1)
        [[ ${match[2]} == '(' ]] && reply[4]=0
        [[ ${match[5]} == ')' ]] && reply[5]=0
        return 0
    else
        reply=("$1" "" "" 1 1)
    fi
}

# _fn_compare_integers - Compare two integers of any length as text
# Arithmetic of zsh has 64 bits, and a float loses the last digits.
# Usage: _fn_compare_integers <a> <b>
# Sets: REPLY=-1 (a < b), 0 (equal) or 1 (a > b)
_fn_compare_integers() {
    emulate -L zsh
    setopt extendedglob
    # Without the sign and leading zeros; zero becomes empty and has no sign
    local a=${${1#[-+]}##0#} b=${${2#[-+]}##0#}
    local -i a_sign=1 b_sign=1
    [[ $1 != -* || -z $a ]] || a_sign=-1
    [[ $2 != -* || -z $b ]] || b_sign=-1
    if (( a_sign != b_sign )); then
        REPLY=$a_sign
    elif [[ $a == $b ]]; then
        REPLY=0
    elif (( ${#a} != ${#b} )); then
        REPLY=$(( ${#a} > ${#b} ? a_sign : -a_sign ))
    else
        [[ $a > $b ]] && REPLY=$a_sign || REPLY=$(( -a_sign ))
    fi
}

# _fn_next_integer - Add 1 to an integer of any length
# Usage: _fn_next_integer <integer>
# Sets: REPLY
_fn_next_integer() {
    emulate -L zsh
    setopt extendedglob
    local digits=${${1#[-+]}##0#} kept
    if [[ $1 == -* && -n $digits ]]; then
        # Closer to zero: the zeros at the end become nines
        kept=${digits%%0#}
        REPLY=-${kept[1,-2]}$(( ${kept[-1]} - 1 ))${${digits#$kept}//0/9}
    else
        kept=${digits%%9#}
        REPLY=${kept[1,-2]}$(( ${kept[-1]:-0} + 1 ))${${digits#$kept}//9/0}
    fi
}

# _fn_validate_type - Validate value against type
# Usage: _fn_validate_type "value" "type"
# Supports ranged types: integer[min;max], float(min;max), string[min;max], url[schemas]
# Returns: 0 if valid, 1 if invalid
_fn_validate_type() {
    local value="$1" type="${2:-string}"
    [[ $type == string ]] && return 0
    local MATCH MBEGIN MEND
    local -a match mbegin mend reply

    if [[ $type == enum\[* ]]; then
        _fn_parse_enum "$type"
        (( ${reply[(Ie)$value]} ))
        return
    fi

    # Check for URL with schema restrictions first
    if [[ $type == url || $type == url\[* ]]; then
        _fn_parse_url_schemas "$type"
        if [[ "${reply[1]}" == "url" ]]; then
            local url_pattern="${_FN_TYPES[url]}" url_schemas="${reply[2]}"
            [[ -z "$value" ]] && return 1
            [[ "$value" =~ $url_pattern ]] || return 1

            # If schemas specified, check if URL uses allowed schema
            if [[ -n "$url_schemas" ]]; then
                local url_schema="${value%%://*}"
                local allowed_schemas=",${url_schemas},"
                [[ "$allowed_schemas" == *",${url_schema},"* ]] || return 1
            fi
            return 0
        fi
    fi

    # Parse type for range specifier
    _fn_parse_ranged_type "$type"
    local base_type="${reply[1]}" min_val="${reply[2]}" max_val="${reply[3]}"
    local min_inc="${reply[4]}" max_inc="${reply[5]}"

    local pattern="${_FN_TYPES[$base_type]}"

    # Unknown type - treat as string (always valid)
    [[ -z "$pattern" ]] && return 0

    # Empty value is invalid for typed fields (except string without range)
    if [[ -z "$value" && "$base_type" != "string" ]]; then
        return 1
    fi

    # Match against base type pattern
    [[ "$value" =~ $pattern ]] || return 1

    case $base_type in
        date|datetime)
            # The pattern accepts up to 31 days in every month
            local REPLY
            days_in_month ${value[6,7]} ${value[1,4]} >/dev/null
            (( 10#${value[9,10]} <= REPLY )) || return 1
            ;;
        file)      [[ -f $value && -r $value ]] || return 1 ;;
        directory) [[ -d $value ]] || return 1 ;;
        path)      [[ -e $value ]] || return 1 ;;
        symlink)   [[ -L $value ]] || return 1 ;;
    esac

    # Check range constraints
    [[ -n $min_val$max_val ]] || return 0
    case $base_type in
        float)
            [[ -z $min_val ]] || (( min_inc ? value >= min_val : value > min_val )) || return 1
            [[ -z $max_val ]] || (( max_inc ? value <= max_val : value < max_val )) || return 1
            ;;
        integer|string)
            # The limits of a text are those of its length
            [[ $base_type == integer ]] || value=${#value}
            local REPLY
            if [[ -n $min_val ]]; then
                _fn_compare_integers "$value" "$min_val"
                (( min_inc ? REPLY >= 0 : REPLY > 0 )) || return 1
            fi
            if [[ -n $max_val ]]; then
                _fn_compare_integers "$value" "$max_val"
                (( max_inc ? REPLY <= 0 : REPLY < 0 )) || return 1
            fi
            ;;
    esac
    return 0
}

# _fn_type_error_msg - Build type validation error message
# Usage: _fn_type_error_msg "name" "value" "type" ["option"]
# Returns: error message via REPLY
_fn_type_error_msg() {
    local name="$1" value="$2" type="$3" is_option="$4"
    local desc=""
    local -a reply

    # Check for URL with schema restrictions first
    if [[ $type == url || $type == url\[* ]]; then
        _fn_parse_url_schemas "$type"
        if [[ "${reply[1]}" == "url" ]]; then
            if [[ -n "${reply[2]}" ]]; then
                local schemas_readable="${reply[2]//,/, }"
                desc="a URL with schema: ${schemas_readable}"
            else
                desc="a URL"
            fi
            if [[ -n "$is_option" ]]; then
                REPLY="Invalid value for option ${p}--${name}${x}: '${value//\\/\\\\}' is not ${desc}."
            else
                REPLY="Invalid value for argument ${c}<${name}>${x}: '${value//\\/\\\\}' is not ${desc}."
            fi
            return
        fi
    fi

    # Parse type for range specifier
    _fn_parse_ranged_type "$type"
    local base_type="${reply[1]}" min_val="${reply[2]}" max_val="${reply[3]}"
    local min_inc="${reply[4]}" max_inc="${reply[5]}"

    desc="${_FN_TYPE_DESC[$base_type]:-$base_type}"
    ! _fn_parse_enum "$type" || desc="one of: ${(j:, :)reply}"

    # Add range info to description in user-friendly format
    if [[ -n "$min_val" || -n "$max_val" ]]; then
        # Build constraint description
        local min_op max_op constraint=""
        (( min_inc )) && min_op="≥" || min_op=">"
        (( max_inc )) && max_op="≤" || max_op="<"

        if [[ -n "$min_val" && -n "$max_val" ]]; then
            constraint="${min_op} ${min_val} and ${max_op} ${max_val}"
        elif [[ -n "$min_val" ]]; then
            constraint="${min_op} ${min_val}"
        elif [[ -n "$max_val" ]]; then
            constraint="${max_op} ${max_val}"
        fi

        # For string, describe length constraint
        if [[ "$base_type" == "string" ]]; then
            if [[ -n "$constraint" ]]; then
                desc="a text with length ${constraint}"
            fi
        else
            # For numeric types
            if [[ -n "$constraint" ]]; then
                desc+=" ${constraint}"
            fi
        fi
    fi

    if [[ -n "$is_option" ]]; then
        REPLY="Invalid value for option ${p}--${name}${x}: '${value//\\/\\\\}' is not ${desc}."
    else
        REPLY="Invalid value for argument ${c}<${name}>${x}: '${value//\\/\\\\}' is not ${desc}."
    fi
}

# _fn_cmd_error - Print unknown command error
# Usage: _fn_cmd_error "command"
_fn_cmd_error() {
    local cmd="$1"

    _fn_owns _fn_commands || local -a _fn_commands=()
    local names="${(j:, :)${(@)_fn_commands%%\|*}}"
    _fn_printe "Unknown command: ${c}${cmd//\\/\\\\}${x}.${names:+ Use one of: $names.}"
    _fn_usage_short >&2

    REPLY=2; return 2
}

# _fn_check_required - Check if required commands are available
# Reads: _fn[required] - space-separated list of required commands
# Returns: 0 if all available, 1 if any missing (with error message)
_fn_check_required() {
    [[ -z "${_fn[required]:-}" ]] && return 0

    local -a required=( ${=_fn[required]} )
    local -a missing=()
    local cmd

    for cmd in "${required[@]}"; do
        (( ${+commands[$cmd]} )) || missing+=( "$cmd" )
    done

    (( ${#missing} == 0 )) && return 0

    # Build error message
    local missing_str="${(j:, :)missing}"
    if (( ${#missing} == 1 )); then
        _fn_printe "Required command not found: ${g}${missing[1]}${x}"
    else
        _fn_printe "Required commands not found: ${g}${missing_str}${x}"
    fi

    # Suggest installation
    local install_hint=""
    if [[ -f /opt/homebrew/bin/brew || -f /usr/local/bin/brew || -f /home/linuxbrew/.linuxbrew/bin/brew ]]; then
        install_hint="brew install ${(j: :)missing}"
    elif [[ -f /etc/debian_version ]]; then
        install_hint="sudo apt install ${(j: :)missing}"
    fi
    [[ -n "$install_hint" ]] && _fn_print printi "Install with: ${c}${install_hint}${x}" >&2

    return 1
}

# _fn_find_own - Find which definition arrays the command assigns itself (internal)
# zsh scoping is dynamic: an array that the current command does not assign may
# come from a command higher in the call stack (lns called by zapp would accept
# the options of zapp) or from the global scope.
# So do opts and args, which would overwrite the results of that command.
# Sets: _fn[_own], names of the arrays, read by _fn_owns
_fn_find_own() {
    local name own="" body=""
    local -a words
    for name in opts args _fn_args _fn_opts _fn_conflicts _fn_defaults _fn_commands _fn_examples; do
        (( ${(P)+name} )) || continue
        # A local array can only be its own when nothing called the command:
        # the stack holds this function, _fn_init and the command
        if (( ${#funcstack} > 3 )) || [[ ${(tP)name} != *local* ]]; then
            # Otherwise only the source tells. It is split into words of zsh, so
            # a name in a description does not count; slow, so only up to _fn_init.
            if [[ -z $body ]]; then
                body=${functions[${_fn[_caller]:-_}]:-}
                words=(${(z)body%%$'\n\t'_fn_init *})
            fi
            [[ -z $body ]] || (( ${words[(I)$name(|(|+)=*)]} )) || continue
        fi
        own+=" $name"
    done
    _fn[_own]="$own "
}

# _fn_owns - Check if the command assigns a definition array itself
# Every function that reads the arrays hides the others with a local.
# Usage: _fn_owns <array_name>
# Returns: 0 if it does, 1 otherwise
_fn_owns() {
    [[ ${_fn[_own]:-} == *" $1 "* ]]
}

# _fn_given - Check if the user gave an option or argument, rather than its default
# For commands, after _fn_init.
# Usage: _fn_given <name>
# Returns: 0 if given, 1 otherwise
_fn_given() {
    [[ ${_fn[_given]:-} == *" $1 "* ]]
}

# _fn_has_args - Check if _fn_args is defined and non-empty
# Returns: 0 if has arguments, 1 otherwise
_fn_has_args() {
    (( ${+_fn_args} && ${#_fn_args} > 0 ))
}

# _fn_has_opts - Check if _fn_opts is defined and non-empty
# Returns: 0 if has options, 1 otherwise
_fn_has_opts() {
    (( ${+_fn_opts} && ${#_fn_opts} > 0 ))
}

# _fn_has_commands - Check if _fn_commands is defined and non-empty
# Returns: 0 if has commands, 1 otherwise
_fn_has_commands() {
    (( ${+_fn_commands} && ${#_fn_commands} > 0 ))
}

# _fn_is_command - Check if command is defined in _fn_commands
# Usage: _fn_is_command "command"
_fn_is_command() {
    local command="$1" spec

    _fn_has_commands || return 1

    for spec in "${_fn_commands[@]}"; do
        [[ "${spec%%|*}" == "$command" ]] && return 0
    done

    return 1
}

# _fn_is_arg_optional - Check if argument spec is optional
# Usage: _fn_is_arg_optional "spec"
# Returns: 0 if optional, 1 if required
_fn_is_arg_optional() {
    local -a fld=( "${(@s:|:)1}" )
    [[ "${fld[3]:-r}" == "o" ]]
}

# _fn_has_required_command - Check for a single required command argument
# Returns: 0 if exactly one required argument named "command" is defined, 1 otherwise
_fn_has_required_command() {
    _fn_has_commands || return 1
    (( ${+_fn_args} && ${#_fn_args} == 1 )) || return 1

    local spec="${_fn_args[1]}"

    [[ "${spec%%|*}" == "command" ]] || return 1
    _fn_is_arg_optional "$spec" && return 1

    return 0
}

# _fn_def_error - Print definition error message
# Usage: _fn_def_error "array_name" "index" "message" ["spec"]
_fn_def_error() {
    local array="$1" idx="$2" msg="$3" spec="$4"
    _fn_printe "Definition error in ${array}[${idx}]: ${msg}"
    [[ -n "$spec" ]] && print "  → \"${spec}\"" >&2
}

# _fn_validate_type_name - Check if type name is valid
# Usage: _fn_validate_type_name "type"
# Supports ranged types: integer[min;max], float(min;max), string[min;max], url[schemas]
# Returns: 0 if valid, 1 if unknown, or with a range that is malformed or empty
_fn_validate_type_name() {
    emulate -L zsh
    # Empty is the default (string)
    [[ -z $1 ]] || (( ${+_FN_TYPES[$1]} )) && return 0

    local -a reply
    if [[ $1 == enum\[* ]]; then
        _fn_parse_enum "$1"
        return
    elif [[ $1 == url\[* ]]; then
        _fn_parse_url_schemas "$1"
        [[ ${reply[1]} == url ]]
        return
    fi

    _fn_parse_ranged_type "$1"
    local base=${reply[1]} min=${reply[2]} max=${reply[3]}
    local -i min_inc=${reply[4]} max_inc=${reply[5]}

    # Bounds are checked as text first: arithmetic would evaluate anything
    local bound number
    case $base in
        integer) number='^-?[0-9]+$' ;;
        float)   number='^-?([0-9]+(\.[0-9]*)?|\.[0-9]+)$' ;;
        string)  number='^[0-9]+$' ;;
        *)       return 1 ;;
    esac
    for bound in $min $max; do
        [[ $bound =~ $number ]] || return 1
    done

    # The range has to contain a value; no lower bound of a length means 0
    [[ $base == string && -z $min ]] && min=0 min_inc=1
    [[ -n $min && -n $max ]] || return 0
    if [[ $base == float ]]; then
        (( min < max || (min == max && min_inc && max_inc) ))
        return
    fi
    local REPLY
    _fn_compare_integers $min $max
    case $REPLY in
        1) return 1 ;;
        0) (( min_inc && max_inc )) ;;
        # Between two neighbors that are both excluded there is nothing
        *) (( min_inc || max_inc )) && return 0
           _fn_next_integer $min
           _fn_compare_integers $REPLY $max
           (( REPLY < 0 )) ;;
    esac
}

# _fn_validate_args - Validate _fn_args definitions (internal, called by _fn_init)
# Sets the locals of _fn_init: arg_names, arg_types, min_args, opt_args, arg_rest
# Returns: 0 if valid, 1 if errors found
_fn_validate_args() {
    local -i idx=0
    local spec error optional=""
    local -a fld
    for spec in "${(@)_fn_args}"; do
        (( idx++ ))
        fld=("${(@s:|:)spec}")
        error=""
        if [[ -n $arg_rest ]]; then
            error="no argument can follow '$arg_rest...'"
        elif (( ${#fld} > 4 )); then
            error="too many fields (max 4)"
        elif [[ -z ${fld[1]} ]]; then
            error="argument name is required"
        elif [[ ${fld[1]} != [a-zA-Z_][a-zA-Z0-9_-]#(|...) ]]; then
            error="invalid argument name '${fld[1]}'"
        elif (( ${arg_names[(Ie)${fld[1]%...}]} )); then
            error="duplicate argument name '${fld[1]}'"
        elif [[ ${fld[3]} != (|r|o) ]]; then
            error="invalid required/optional marker '${fld[3]}' (use 'r' or 'o')"
        elif [[ ${fld[3]} != o && -n $optional ]]; then
            error="required argument '${fld[1]}' after the optional '$optional'"
        elif [[ ${fld[4]} == command ]]; then
            (( ${#_fn_commands} )) || error="type 'command' needs _fn_commands"
        elif ! _fn_validate_type_name "${fld[4]}"; then
            error="invalid type '${fld[4]}'"
        fi
        if [[ -n $error ]]; then
            _fn_def_error _fn_args $idx "$error" "$spec"
            return 1
        fi
        [[ ${fld[1]} != *... ]] || arg_rest=${fld[1]%...}
        arg_names+=(${fld[1]%...})
        arg_types+=(${fld[4]:-string})
        if [[ ${fld[3]} == o ]]; then
            optional=${fld[1]}
            opt_args+=(${fld[1]%...})
        else
            (( min_args++ ))
        fi
    done
    # A single required "command" has the type command by itself
    ! _fn_has_required_command || arg_types=(command)
    return 0
}

# _fn_validate_opts - Validate _fn_opts definitions (internal, called by _fn_init)
# Reads the local of _fn_init: arg_names (call _fn_validate_args first)
# Sets the locals of _fn_init: opt_names, opt_types, opt_repeats
# Returns: 0 if valid, 1 if errors found
_fn_validate_opts() {
    local -i idx=0
    local spec error long short
    local -a fld
    for spec in "${(@)_fn_opts}"; do
        (( idx++ ))
        fld=("${(@s:|:)spec}")
        long=${fld[1]} short=${fld[2]}
        error=""
        if (( ${#fld} > 5 )); then
            error="too many fields (max 5)"
        elif [[ -z $long ]]; then
            error="long option name is required"
        elif [[ $long != [a-zA-Z][a-zA-Z0-9-]# ]]; then
            error="invalid long option name '$long'"
        elif (( ${arg_names[(Ie)$long]} )); then
            # _fn_given, _fn_defaults and _fn_complete take either by its name
            error="option '$long' has the name of an argument"
        elif (( ${+opt_names[--$long]} )); then
            error="duplicate long option name '$long'"
        elif [[ -n $short && $short != [a-zA-Z0-9] ]]; then
            error="short option must be single character, got '$short'"
        elif [[ -n $short ]] && (( ${+opt_names[-$short]} )); then
            error="duplicate short option '$short'"
        elif [[ ${fld[4]} == ... ]]; then
            error="value name is required before '...'"
        elif [[ -n ${fld[5]} && -z ${fld[4]} ]]; then
            error="type '${fld[5]}' specified but no argument name (flags don't have types)"
        elif ! _fn_validate_type_name "${fld[5]}"; then
            error="invalid type '${fld[5]}'"
        fi
        if [[ -n $error ]]; then
            _fn_def_error _fn_opts $idx "$error" "$spec"
            return 1
        fi
        opt_names[--$long]=$long
        [[ -z $short ]] || opt_names[-$short]=$long
        [[ -z ${fld[4]} ]] || opt_types[$long]=${fld[5]:-string}
        [[ ${fld[4]} != *... ]] || opt_repeats+=($long)
    done
    return 0
}

# _fn_validate_conflicts - Validate _fn_conflicts definitions (internal, called by _fn_init)
# Reads the local of _fn_init: opt_names
# Returns: 0 if valid, 1 if errors found
_fn_validate_conflicts() {
    local -i idx=0
    local spec error long
    local -a group
    for spec in "${(@)_fn_conflicts}"; do
        (( idx++ ))
        group=("${(@s:|:)spec}")
        error=""
        (( ${#group} > 1 )) || error="at least two options are required"
        for long in "${(@)group}"; do
            if (( ! ${+opt_names[--$long]} )); then
                error="unknown option '$long' (use the long names of _fn_opts)"
            elif (( ${group[(ie)$long]} != ${group[(Ie)$long]} )); then
                error="duplicate option '$long'"
            fi
        done
        if [[ -n $error ]]; then
            _fn_def_error _fn_conflicts $idx "$error" "$spec"
            return 1
        fi
    done
    return 0
}

# _fn_validate_defaults - Validate _fn_defaults definitions (internal, called by _fn_init)
# Reads the locals of _fn_init: arg_names, arg_types, opt_args, opt_types
# Returns: 0 if valid, 1 if errors found
_fn_validate_defaults() {
    local name error type
    local -a types
    for name in ${(ok)_fn_defaults}; do
        error=""
        types=()
        (( ! ${+opt_types[$name]} )) || types+=(${opt_types[$name]})
        (( ! ${opt_args[(Ie)$name]} )) || types+=(${arg_types[${arg_names[(Ie)$name]}]})
        if (( ! ${#types} )); then
            error="no optional argument and no option with a value is called '$name'"
        fi
        for type in $types; do
            case $type in
                # What is on disk is checked when the default is used
                file|directory|path|symlink) ;;
                command) _fn_is_command "${_fn_defaults[$name]}" || error="unknown command" ;;
                *)       _fn_validate_type "${_fn_defaults[$name]}" $type || error="not of the type $type" ;;
            esac
        done
        if [[ -n $error ]]; then
            _fn_def_error _fn_defaults "$name" "$error" "${_fn_defaults[$name]}"
            return 1
        fi
    done
    local group
    local -a names=(${(k)_fn_defaults})
    for group in "${(@)_fn_conflicts}"; do
        types=(${${(s:|:)group}:*names})
        (( ${#types} > 1 )) || continue
        _fn_def_error _fn_defaults "${types[2]}" "'${types[1]}' excludes it (_fn_conflicts) and has a default too" ""
        return 1
    done
    return 0
}

# _fn_show_defaults - Add the defaults to the descriptions (internal)
# Changes: _fn_args and _fn_opts
_fn_show_defaults() {
    local -i i
    local -a fld
    local value
    for (( i = 1; i <= ${#_fn_args}; i++ )); do
        fld=("${(@s:|:)_fn_args[i]}")
        value=${_fn_defaults[${fld[1]%...}]:-}
        # A | would end the description
        [[ -n $value && $value != *\|* ]] || continue
        fld[2]+="${fld[2]:+ }(default: $value)"
        _fn_args[i]="${(j:|:)fld}"
    done
    for (( i = 1; i <= ${#_fn_opts}; i++ )); do
        fld=("${(@s:|:)_fn_opts[i]}")
        value=${_fn_defaults[${fld[1]}]:-}
        [[ -n $value && $value != *\|* ]] || continue
        fld[3]+="${fld[3]:+ }(default: $value)"
        _fn_opts[i]="${(j:|:)fld}"
    done
}

# _fn_validate_commands - Validate _fn_commands definitions (internal, called by _fn_init)
# Returns: 0 if valid, 1 if errors found
_fn_validate_commands() {
    local -i idx=0
    local spec error name
    local -a seen=()
    for spec in "${(@)_fn_commands}"; do
        (( idx++ ))
        name=${spec%%\|*}
        error=""
        if [[ $spec == *\|*\|* ]]; then
            error="too many fields (max 2)"
        elif [[ -z $name ]]; then
            error="command name is required"
        elif [[ $name != [a-zA-Z0-9_][a-zA-Z0-9_.:-]# ]]; then
            error="invalid command name '$name'"
        elif (( ${seen[(Ie)$name]} )); then
            error="duplicate command name '$name'"
        fi
        if [[ -n $error ]]; then
            _fn_def_error _fn_commands $idx "$error" "$spec"
            return 1
        fi
        seen+=($name)
    done
    return 0
}

# _fn_get_file - Get function source file path
# Sets: REPLY
# Returns: 0 found, 1 not found
_fn_get_file() {
    local name=${_fn[name]} dir

    # functions_source (zsh/parameter) knows the file of loaded functions
    REPLY=${functions_source[$name]:-}
    [[ -n $REPLY && -f $REPLY ]] && return 0

    for dir in $fpath; do
        REPLY=$dir/$name
        [[ -f $REPLY ]] && return 0
    done

    REPLY=""
    return 1
}

# _fn_has_help - Check if help option is defined
# Returns: 0 if help option exists, 1 otherwise
_fn_has_help() {
    _fn_has_opts || return 1
    local opt_spec
    for opt_spec in "${_fn_opts[@]}"; do
        # Check first field (long name) for "help"
        [[ "${opt_spec%%|*}" == "help" ]] && return 0
    done
    return 1
}

# _fn_usage_line - Print how to call the command: its name, options and arguments
_fn_usage_line() {
    local name=${_fn[name]}
    local usage="${g}${name}${x}"

    _fn_has_opts && usage+=" ${p}[options]${x}"

    if _fn_has_args; then
        local arg_spec
        for arg_spec in "${_fn_args[@]}"; do
            local arg_name="${arg_spec%%|*}" arg_more=""
            [[ $arg_name != *... ]] || arg_more=... arg_name=${arg_name%...}
            if _fn_is_arg_optional "$arg_spec"; then
                usage+=" ${c}[${arg_name}]${arg_more}${x}"
            else
                usage+=" ${c}<${arg_name}>${arg_more}${x}"
            fi
        done
    fi

    print "$usage"
}

# _fn_usage_short - Print short usage (for errors)
_fn_usage_short() {
    _fn_print _fn_usage_short_text
}

# _fn_usage_short_text - The same, always with colors (internal)
_fn_usage_short_text() {
    emulate -L zsh
    _fn_owns _fn_args || local -a _fn_args=()
    _fn_owns _fn_opts || local -a _fn_opts=(${(f)_fn[_opts]})
    local name=${_fn[name]}

    # Show usage line if we have any args or opts defined
    if _fn_has_opts || _fn_has_args; then
        print -n "${y}Usage:${x} "
        _fn_usage_line
    fi

    if _fn_has_help; then
        print "For more information use \`${g}${name} --help${x}\`"
    else
        local REPLY
        _fn_get_file
        print "For more information check source code:"
        print "${c}${REPLY:-unknown}${x}"
    fi
}

# _fn_color_word - Color a single word of a usage example (internal)
# Called from _fn_usage_text; reads its locals name and _ex_valid_opts (dynamic scope)
# Usage: _fn_color_word <word> <is_first>
# Sets: REPLY (colored word)
_fn_color_word() {
    local word=$1 is_first=${2:-0}
    if (( is_first )) || [[ "$word" == "${name}" ]]; then
        REPLY="${g}${word}${x}"
    elif (( ${+_ex_valid_opts[$word]} )) || [[ "$word" == -[^-] ]] || [[ "$word" == --?* ]]; then
        REPLY="${p}${word}${x}"
    elif [[ "$word" == ("|"|"||"|"&&"|"|&"|";"|"&"|"!"|">"*|"<"*|[0-9]">&"*|">&"*) ]]; then
        REPLY="${word}"
    else
        REPLY="${c}${word}${x}"
    fi
}

# _fn_color_example - Color an entire usage example command (internal)
# Usage: _fn_color_example <cmd>
# Sets: REPLY (colored command)
_fn_color_example() {
    local cmd=$1 result="" word is_first=1
    for word in ${=cmd}; do
        _fn_color_word "$word" "$is_first"
        result+="${REPLY} "
        is_first=0
    done
    REPLY="${result% }"
}

# _fn_usage - Generate and print full usage/help message
# Reads: _fn, _fn_args, _fn_opts, _fn_conflicts, _fn_defaults, _fn_commands, _fn_examples
_fn_usage() {
    _fn_print _fn_usage_text
}

# _fn_usage_text - The same, always with colors (internal)
_fn_usage_text() {
    emulate -L zsh
    local REPLY
    local -a reply
    _fn_owns _fn_args || local -a _fn_args=()
    _fn_owns _fn_opts || local -a _fn_opts=(${(f)_fn[_opts]})
    _fn_owns _fn_defaults || local -A _fn_defaults=()
    _fn_owns _fn_conflicts || local -a _fn_conflicts=()
    _fn_owns _fn_commands || local -a _fn_commands=()
    _fn_owns _fn_examples || local -a _fn_examples=()
    # Copies, because the defaults are added to them
    local -a _fn_args=($_fn_args) _fn_opts=($_fn_opts)
    _fn_show_defaults
    local name=${_fn[name]}
    local version=${_fn[version]:-""}
    local author=${_fn[author]:-""}

    # Short description if available
    if [[ -n "${_fn[info]}" ]]; then
        print "$g$name$x - ${_fn[info]}"
    fi

    _fn_section "Usage"
    print -n "  "
    _fn_usage_line

    # Long description
    if [[ -n "${_fn[desc]}" ]]; then
        _fn_section "Description"
        _fn_description "${_fn[desc]}"
    fi

    # Calculate max width for left column (arguments + options)
    local _max_width=0 _len _label _spec
    local -a _fld=()

    # Check argument widths
    if _fn_has_args; then
        for _spec in "${_fn_args[@]}"; do
            _fld=( "${(@s:|:)_spec}" )
            _label="[${_fld[1]}]"  # [name] or <name> - same length
            _len=${#_label}
            (( _len > _max_width )) && _max_width=$_len
        done
    fi

    # Check command widths
    if _fn_has_commands; then
        for _spec in "${_fn_commands[@]}"; do
            _fld=( "${(@s:|:)_spec}" )
            _label="${_fld[1]}"
            _len=${#_label}
            (( _len > _max_width )) && _max_width=$_len
        done
    fi

    # Check option widths
    if _fn_has_opts; then
        for _spec in "${_fn_opts[@]}"; do
            _fld=( "${(@s:|:)_spec}" )
            if [[ -n "${_fld[2]}" ]]; then
                _label="-${_fld[2]}, --${_fld[1]}"
            else
                _label="    --${_fld[1]}"
            fi
            [[ -n "${_fld[4]}" ]] && _label+=" <${_fld[4]}>"
            _len=${#_label}
            (( _len > _max_width )) && _max_width=$_len
        done
    fi

    # Add 2 spaces padding
    (( _max_width += 2 ))

    # Arguments section
    if _fn_has_args; then
        _fn_section "Arguments"
        local _arg_spec _arg_name _arg_desc _arg_type _arg_meta _arg_label _arg_is_req
        local -a _arg_fld=()
        for _arg_spec in "${_fn_args[@]}"; do
            _arg_fld=( "${(@s:|:)_arg_spec}" )
            _arg_name="${_arg_fld[1]}"
            _arg_desc="${_arg_fld[2]:-}"
            _arg_type="${_arg_fld[4]:-}"

            # Check if required
            _arg_is_req=1
            _fn_is_arg_optional "$_arg_spec" && _arg_is_req=0

            # Build metadata suffix: [required, type] or [type]
            _fn_type_label "$_arg_type"
            _arg_type=$REPLY
            _arg_meta=""
            if (( _arg_is_req )); then
                _arg_meta=" ${y}[${r}required${y}, ${c}${_arg_type}${y}]${x}"
            else
                _arg_meta=" ${y}[${c}${_arg_type}${y}]${x}"
            fi

            if (( _arg_is_req )); then
                _arg_label="<${_arg_name%...}>"
            else
                _arg_label="[${_arg_name%...}]"
            fi
            [[ $_arg_name != *... ]] || _arg_label+=...
            printf "  ${c}%-${_max_width}s${x}%s%s\n" "$_arg_label" "$_arg_desc" "$_arg_meta"
        done
    fi

    # Commands section
    if _fn_has_commands; then
        _fn_section "Commands"
        local _cmd_spec _cmd_name _cmd_desc
        local -a _cmd_fld=()
        for _cmd_spec in "${_fn_commands[@]}"; do
            _cmd_fld=( "${(@s:|:)_cmd_spec}" )
            _cmd_name="${_cmd_fld[1]}"
            _cmd_desc="${_cmd_fld[2]:-}"
            printf "  ${c}%-${_max_width}s${x}%s\n" "$_cmd_name" "$_cmd_desc"
        done
    fi

    # Options section
    if _fn_has_opts; then
        _fn_section "Options"
        local _opt_spec _opt_long _opt_short _opt_desc _opt_arg _opt_type _opt_disp _opt_disp_colored _opt_meta _opt_pad _opt_more
        local -a _opt_fld=()
        for _opt_spec in "${_fn_opts[@]}"; do
            _opt_fld=( "${(@s:|:)_opt_spec}" )
            _opt_long="${_opt_fld[1]}"
            _opt_short="${_opt_fld[2]:-}"
            _opt_desc="${_opt_fld[3]:-}"
            _opt_arg="${_opt_fld[4]:-}"
            _opt_type="${_opt_fld[5]:-}"
            _opt_more=""
            [[ $_opt_arg != *... ]] || _opt_more=... _opt_arg=${_opt_arg%...}

            # Build display string (plain, for width calculation)
            if [[ -n "$_opt_short" ]]; then
                _opt_disp="-${_opt_short}, --${_opt_long}"
            else
                _opt_disp="    --${_opt_long}"
            fi
            [[ -n "$_opt_arg" ]] && _opt_disp+=" <${_opt_arg}>$_opt_more"

            # Build colored display string (options purple, arguments cyan)
            if [[ -n "$_opt_short" ]]; then
                _opt_disp_colored="${p}-${_opt_short}, --${_opt_long}${x}"
            else
                _opt_disp_colored="    ${p}--${_opt_long}${x}"
            fi
            [[ -n "$_opt_arg" ]] && _opt_disp_colored+=" ${c}<${_opt_arg}>$_opt_more${x}"

            # Build metadata suffix: [type] for options that take a value
            _opt_meta=""
            if [[ -n "$_opt_arg" ]]; then
                _fn_type_label "$_opt_type"
                _opt_meta=" ${y}[${c}${REPLY}${y}]${x}"
            fi

            # Calculate padding (max_width - actual length)
            _opt_pad=$(( _max_width - ${#_opt_disp} ))
            printf "  %s%*s%s%s\n" "$_opt_disp_colored" "$_opt_pad" "" "$_opt_desc" "$_opt_meta"
        done
        for _opt_spec in "${(@)_fn_conflicts}"; do
            print "  Use only one of: ${p}--${_opt_spec//|/${x}, ${p}--}${x}"
        done
    fi

    # Requirements section
    if [[ -n "${_fn[required]:-}" ]]; then
        _fn_section "Requirements"
        local -a _req_cmds=( ${=_fn[required]} )
        local _req_str="${(j:, :)_req_cmds}"
        print "  ${g}${_req_str//, /${x}, ${g}}${x}"
    fi

    # Examples section
    if (( ${+_fn_examples} && ${#_fn_examples} > 0 )); then
        _fn_section "Examples"

        # Build set of valid options from _fn_opts for coloring
        local -A _ex_valid_opts=()
        if (( ${+_fn_opts} )); then
            local _ex_opt_spec _ex_opt_long _ex_opt_short
            local -a _ex_opt_fld=()
            for _ex_opt_spec in "${_fn_opts[@]}"; do
                _ex_opt_fld=( "${(@s:|:)_ex_opt_spec}" )
                _ex_opt_long="${_ex_opt_fld[1]}"
                _ex_opt_short="${_ex_opt_fld[2]:-}"
                [[ -n "$_ex_opt_long" ]] && _ex_valid_opts["--${_ex_opt_long}"]=1
                [[ -n "$_ex_opt_short" ]] && _ex_valid_opts["-${_ex_opt_short}"]=1
            done
        fi

        local _ex_entry _ex_cmd _ex_desc _ex_cmd_colored
        for _ex_entry in "${_fn_examples[@]}"; do
            _ex_cmd="${_ex_entry%|*}"
            _ex_desc="${_ex_entry##*|}"

            _fn_color_example "$_ex_cmd"
            _ex_cmd_colored="$REPLY"

            if [[ "$_ex_desc" == "$_ex_cmd" ]]; then
                print "  ${_ex_cmd_colored}"
            else
                print "  ${_ex_cmd_colored} - ${_ex_desc}"
            fi
        done
    fi

    # Notes section
    if [[ -n "${_fn[notes]}" ]]; then
        _fn_section "Notes"
        _fn_description "${_fn[notes]}"
    fi

    # Footer: version, author, dates, license
    print
    local footer=""
    local created="${_fn[created]:-}"
    local modified="${_fn[modified]:-}"
    local license="${_fn[license]:-}"

    # Version with optional date
    if [[ -n "$version" ]]; then
        footer="${g}${name}${x} ver. ${c}${version}${x}"
        # Date in parentheses: modified or created
        local date_display="${modified:-$created}"
        [[ -n "$date_display" ]] && footer+=" (${date_display})"
    fi

    # Copyright with author
    if [[ -n "$author" ]]; then
        local year_created="${created:0:4}"
        local year_modified="${modified:0:4}"
        local years=""

        if [[ -n "$year_created" && -n "$year_modified" ]]; then
            # A range never goes back, e.g. when the clock was wrong at creation
            if [[ "$year_modified" > "$year_created" ]]; then
                years="${year_created}-${year_modified}"
            else
                years="$year_created"
            fi
        elif [[ -n "$year_created" ]]; then
            years="$year_created"
        elif [[ -n "$year_modified" ]]; then
            years="$year_modified"
        fi

        if [[ -n "$years" ]]; then
            footer+=" © ${years} ${c}${author}${x}"
        else
            footer+=" © ${c}${author}${x}"
        fi
    fi

    # License
    [[ -n "$license" ]] && footer+=" (license: ${c}${license}${x})"

    [[ -n "$footer" ]] && print "$footer"

    if _fn_zconfig_version; then
        local _fn_zconfig_repo="GitHub: ${c}barabasz/zconfig${x}"
        if [[ -n ${reply[2]} ]]; then
            print "Part of ${g}zconfig${x} ${c}${reply[1]}${x} (${reply[2]}) ${_fn_zconfig_repo}"
        else
            print "Part of ${g}zconfig${x} ${c}${reply[1]}${x} ${_fn_zconfig_repo}"
        fi
    fi

    _fn_get_file && print "This function is defined in ${c}${REPLY}${x}"
    return 0
}

# Get zconfig repository version for -h and -v output (internal)
# Usage: _fn_zconfig_version
# Sets: REPLY and reply=(ref date) from get_git_version
# Returns: 0 available, 1 unavailable, or a command of the user, not of zconfig
_fn_zconfig_version() {
    [[ -n ${ZCONFDIR:-} && ${functions_source[${_fn[name]}]:-} == $ZCONFDIR/* ]] && return 1
    [[ -n ${ZDOTDIR:-} ]] && (( ${+functions[get_git_version]} )) || return 1
    get_git_version "$ZDOTDIR" >/dev/null
}

# _fn_version - Print version string
_fn_version() {
    _fn_print _fn_version_text
}

# _fn_version_text - The same, always with colors (internal)
_fn_version_text() {
    if [[ -n "${_fn[version]}" ]]; then
        local zver=""
        if _fn_zconfig_version; then
            if [[ -n ${reply[2]} ]]; then
                zver=" (zconfig ${reply[1]}, ${reply[2]})"
            else
                zver=" (zconfig ${reply[1]})"
            fi
        fi
        print "$g${_fn[name]}$x ${_fn[version]}${zver}"
    else
        print "$g${_fn[name]}$x: version not set"
    fi
}

# _fn_init - Parse options, handle -h/-v, validate args
# Usage:
#   local -A opts=()
#   local -A args=()
#   _fn_init "$@" || return $REPLY
#
# Order: definitions, help and version, options and their conflicts, number of
# arguments, types, required commands. The syntax of options is described in docs/FN.md.
#
# Return codes (via $REPLY when _fn_init returns non-zero):
#   0 - clean exit (help/version was shown)
#   1 - a required command is missing, or a file named by the user
#   2 - user input error (invalid option, missing argument, wrong type)
#   3 - definition error (invalid _fn, opts, args, or one of the _fn_* arrays)
#
# Modifies caller's: opts (assoc array), args (assoc array)
_fn_init() {
    # Options of the user's shell (ksh_arrays, no_unset, ...) must not change the parser
    emulate -L zsh
    setopt extendedglob
    local MATCH MBEGIN MEND
    local -a match mbegin mend reply

    # These must be declared by the caller: created here, they would be global
    local -a declared=(${(M)${(t)_fn}:#association*} ${(M)${(t)opts}:#association*} ${(M)${(t)args}:#association*})
    if (( ${#declared} < 3 )); then
        _fn_printe "Definition error: declare ${c}local -A _fn=(...) opts=() args=()${x} before calling _fn_init."
        REPLY=3; return 3
    fi
    # funcstack[1] is _fn_init, funcstack[2] the command
    local caller=${funcstack[2]:-}
    if [[ ${_fn[_caller]-$caller} != "$caller" ]]; then
        _fn_printe "Definition error: ${g}${caller}${x} has no ${c}local -A _fn=(...)${x} of its own."
        REPLY=3; return 3
    fi
    _fn[_caller]=$caller
    : ${_fn[name]:=${caller:-unknown}}

    # An array that the command does not assign is empty, whatever a command
    # higher in the call stack or the global scope has in it
    _fn_find_own
    if ! { _fn_owns opts && _fn_owns args }; then
        _fn_printe "Definition error: ${g}${caller}${x} has no ${c}local -A opts=() args=()${x} of its own."
        REPLY=3; return 3
    fi
    opts=()
    args=()
    _fn_owns _fn_args || local -a _fn_args=()
    _fn_owns _fn_opts || local -a _fn_opts=()
    _fn_owns _fn_conflicts || local -a _fn_conflicts=()
    _fn_owns _fn_defaults || local -A _fn_defaults=()
    _fn_owns _fn_commands || local -a _fn_commands=()
    _fn_owns _fn_examples || local -a _fn_examples=()
    # Empty specifications are skipped
    _fn_args=($_fn_args) _fn_opts=($_fn_opts)
    _fn_conflicts=($_fn_conflicts) _fn_commands=($_fn_commands)

    ## Definitions

    local -A opt_names=()       # -s and --long -> long
    local -A opt_types=()       # long -> type, only for options with a value
    local -a opt_repeats=()     # long names of the options that can repeat
    local -a arg_names=() arg_types=() opt_args=()
    local arg_rest=""           # the last argument, if it takes any number of values
    local -i min_args=0
    if ! { _fn_validate_args && _fn_validate_opts && _fn_validate_conflicts &&
           _fn_validate_commands && _fn_validate_defaults }; then
        REPLY=3; return 3
    fi

    ## Help and version

    # Added unless defined by the command; a used letter gives way to the
    # uppercase one, and then to no letter
    local short
    if [[ -n ${_fn[version]} ]] && (( ! ${+opt_names[--version]} )); then
        for short in v V ""; do [[ -n $short && -n ${opt_names[-$short]} ]] || break; done
        _fn_opts=("version|$short|Show version" $_fn_opts)
        opt_names[--version]=version
        [[ -z $short ]] || opt_names[-$short]=version
    fi
    if [[ -n ${_fn[info]}${_fn[desc]}${_fn[notes]} ]] ||
       (( ${#_fn_opts} + ${#_fn_args} + ${#_fn_commands} + ${#_fn_examples} )) &&
       (( ! ${+opt_names[--help]} )); then
        for short in h H ""; do [[ -n $short && -n ${opt_names[-$short]} ]] || break; done
        _fn_opts=("help|$short|Show this help message" $_fn_opts)
        opt_names[--help]=help
        [[ -z $short ]] || opt_names[-$short]=help
    fi
    # For help printed when _fn_opts is hidden or not declared by the caller
    _fn[_opts]=${(F)_fn_opts}

    # Tab completion only reads the definitions (lib/fncomplete.zsh)
    if (( ${+_fn_describe} )); then
        _fn_show_defaults
        def_args=($_fn_args) def_opts=($_fn_opts)
        def_conflicts=($_fn_conflicts) def_commands=($_fn_commands)
        def_names=("${(@kv)opt_names}")
        [[ ${(t)_fn_complete} != association* ]] || def_complete=("${(@kv)_fn_complete}")
        return 1
    fi

    # As separate words before --, they win over everything else, also in the
    # place of the value of another option
    local arg
    for arg in "${(@)argv[1,${argv[(ie)--]}-1]}"; do
        [[ $arg == -* ]] && _fn_help_or_version "${opt_names[$arg]}" && { REPLY=0; return 1 }
    done

    ## Options

    local -A parsed_opts=()
    local -a positional=()
    local name long value rest
    local -i i=1
    while (( i <= ARGC )); do
        arg=${argv[i]}
        (( i++ ))
        if [[ $arg == -- ]]; then
            # Everything after the first -- is positional, as it is
            positional+=("${(@)argv[i,-1]}")
            break
        elif [[ $arg == --* ]]; then
            name=${arg%%=*}
            long=${opt_names[$name]}
            if [[ -z $long ]]; then
                _fn_input_error "Unknown option: $name"
                return 2
            fi
            if (( ! ${+opt_types[$long]} )); then
                if [[ $arg == *=* ]]; then
                    _fn_input_error "Option $name takes no value."
                    return 2
                fi
                value=""
            elif [[ $arg == *=* ]]; then
                value=${arg#*=}
            elif (( i <= ARGC )) && [[ ${argv[i]} != -- ]]; then
                value=${argv[i]}
                (( i++ ))
            else
                _fn_input_error "Option $name requires a value."
                return 2
            fi
            (( ! ${opt_repeats[(Ie)$long]} || ! ${+parsed_opts[$long]} )) || value=${parsed_opts[$long]}$'\0'$value
            parsed_opts[$long]=$value
        elif [[ $arg == -?* ]] && { [[ $arg != -(|.)[0-9]* ]] || (( ${+opt_names[${arg[1,2]}]} )) }; then
            # One or more short options; a negative number is none, unless its
            # first digit is an option
            rest=${arg[2,-1]}
            while [[ -n $rest ]]; do
                name=-${rest[1]}
                rest=${rest[2,-1]}
                long=${opt_names[$name]}
                if [[ -z $long ]]; then
                    _fn_input_error "Unknown option: $name"
                    return 2
                fi
                if (( ! ${+opt_types[$long]} )); then
                    if [[ $rest == "="* ]]; then
                        _fn_input_error "Option $name takes no value."
                        return 2
                    fi
                    _fn_help_or_version $long && { REPLY=0; return 1 }
                    parsed_opts[$long]=""
                    continue
                fi
                # The rest of the word is the value: -n5 or -n=5
                if [[ -n $rest ]]; then
                    value=${rest#=}
                elif (( i <= ARGC )) && [[ ${argv[i]} != -- ]]; then
                    value=${argv[i]}
                    (( i++ ))
                else
                    _fn_input_error "Option $name requires a value."
                    return 2
                fi
                (( ! ${opt_repeats[(Ie)$long]} || ! ${+parsed_opts[$long]} )) || value=${parsed_opts[$long]}$'\0'$value
                parsed_opts[$long]=$value
                rest=""
            done
        else
            positional+=("$arg")
        fi
    done

    local -a given=(${(k)parsed_opts})
    for arg in "${(@)_fn_conflicts}"; do
        # The options of the group that were given, in its order
        declared=(${${(s:|:)arg}:*given})
        (( ${#declared} > 1 )) || continue
        _fn_input_error "Use only one of: --${(j:, --:)declared}"
        return 2
    done

    ## Number of arguments

    local -i max_args=${#arg_names} got_args=${#positional}
    if (( max_args == 0 && got_args > 0 )); then
        _fn_input_error "${_fn[name]} takes no arguments."
        return 2
    elif (( got_args == 0 && min_args == 1 )); then
        _fn_input_error "Missing argument: <${arg_names[1]}>"
        return 2
    elif (( got_args < min_args )) || { [[ -z $arg_rest ]] && (( got_args > max_args )) }; then
        local expected="$min_args to $max_args arguments"
        if [[ -n $arg_rest ]]; then
            expected="at least $min_args arguments"
        elif (( min_args == max_args )); then
            expected="exactly $min_args argument${${min_args:#1}:+s}"
        fi
        local problem="Too many arguments"
        (( got_args < min_args )) && problem="Not enough arguments"
        _fn_input_error "$problem. Expected $expected, got $got_args."
        return 2
    fi

    ## Values

    # Several values of one option or argument are separated with NUL, which no
    # argument of a program can contain
    local -A parsed_args=()
    for (( i = 1; i <= got_args && i <= max_args; i++ )); do
        parsed_args[${arg_names[i]}]=${positional[i]}
    done
    (( got_args <= max_args )) || parsed_args[$arg_rest]="${(pj:\0:)${(@)positional[max_args,-1]}}"

    _fn[_given]=" ${(k)parsed_opts} ${(k)parsed_args} "
    for name in ${(k)_fn_defaults}; do
        if (( ${+opt_types[$name]} && ! ${+parsed_opts[$name]} )); then
            # No default next to an option of the user that excludes it
            for arg in "${(@)_fn_conflicts}"; do
                [[ "|$arg|" != *"|$name|"* ]] || (( ! ${#${(@)${(s:|:)arg}:*given}} )) || continue 2
            done
            parsed_opts[$name]=${_fn_defaults[$name]}
        fi
        (( ! ${opt_args[(Ie)$name]} || ${+parsed_args[$name]} )) || parsed_args[$name]=${_fn_defaults[$name]}
    done

    for (( i = 1; i <= max_args; i++ )); do
        name=${arg_names[i]}
        [[ ${arg_types[i]} == command ]] && (( ${+parsed_args[$name]} )) || continue
        for value in "${(@0)parsed_args[$name]}"; do
            _fn_is_command "$value" && continue
            _fn_cmd_error "$value"
            return 2
        done
    done

    # All wrong types are reported together
    local -a errors=()
    local -i code=1
    for long in ${(ok)parsed_opts}; do
        (( ${+opt_types[$long]} )) || continue
        _fn_check_values $long "${opt_types[$long]}" "${parsed_opts[$long]}" option
    done
    for (( i = 1; i <= max_args; i++ )); do
        name=${arg_names[i]}
        [[ ${arg_types[i]} != command ]] && (( ${+parsed_args[$name]} )) || continue
        _fn_check_values $name "${arg_types[i]}" "${parsed_args[$name]}"
    done
    if (( ${#errors} )); then
        for arg in "${(@)errors}"; do _fn_printe "$arg"; done
        (( code == 1 )) || _fn_usage_short >&2
        REPLY=$code; return $code
    fi

    # Last, so that a usage error is reported also without the required commands
    _fn_check_required || { REPLY=1; return 1 }

    # opts and args are filled only on success
    opts=("${(@kv)parsed_opts}")
    args=("${(@kv)parsed_args}")
}

# _fn_check_values - Check the values of one option or argument (internal)
# Usage: _fn_check_values <name> <type> <values> [option]
# Changes the locals of _fn_init: errors, and code, which stays 1 when the call
# is correct and only something on disk is missing
_fn_check_values() {
    local value
    for value in "${(@0)3}"; do
        ! _fn_validate_type "$value" "$2" || continue
        _fn_type_error_msg "$1" "$value" "$2" ${4:-}
        errors+=("$REPLY")
        [[ -n $value && $2 == (file|directory|path|symlink) ]] || code=2
    done
}

# _fn_help_or_version - Show help or version if the option asks for it (internal)
# Usage: _fn_help_or_version <long_name>
# Returns: 0 if shown, 1 for any other option
_fn_help_or_version() {
    (( ! ${+opt_types[$1]} )) || return 1
    case $1 in
        help)    _fn_usage ;;
        version) _fn_version ;;
        *)       return 1 ;;
    esac
    return 0
}

# _fn_input_error - Report an error in the user's input (internal)
# Usage: _fn_input_error <message>
# Sets: REPLY=2
_fn_input_error() {
    _fn_printe "${1//\\/\\\\}"
    _fn_usage_short >&2
    REPLY=2
}

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
