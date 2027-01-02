#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start ${0:A}

##
# The user's configuration in $ZCONFDIR (docs/USER.md): paths, state, conflicts,
# the settings of zconfig.zsh with their defaults,
# and creation from the templates in templates/user/. Used by zconfig, zinfo and zcheck.
# zconfig itself never writes there: only the zconfig command does, when asked.
# Depends on: print.zsh (output), files.zsh (get_tilde_path), strings.zsh
# (str_plural), zsh/stat (zstat), zsh/mathfunc (int)
##

# The layout of $ZCONFDIR, in the order of loading, as pairs: kind and name
# Settings files (without .zsh), and directories
typeset -ga _USER_SETTINGS=(config zconfig env zshenv rc zshrc login zlogin logout zlogout)
typeset -ga _USER_DIRS=(lib lib function functions app apps recipe recipes)

## Internal helpers

# Validate the name of a user file, so it can never point outside $ZCONFDIR (internal)
# Command files have no extension, so a name ending in .zsh is refused for them.
# The other names come here without their extension.
# Usage: _user_name_ok <kind> <name>
# Returns: 0 valid, 2 invalid name
_user_name_ok() {
    if [[ $1 == function && $2 == *.zsh ]]; then
        printe "Command files have no extension: use '${2%.zsh}', not '$2'."
        return 2
    fi
    if [[ ! $2 =~ '^[[:alnum:]][[:alnum:]_-]*$' ]]; then
        printe "Invalid name: '$2' (letters, digits, '_' and '-', starting with a letter or digit)."
        return 2
    fi
}

## Paths

# Get the path of a user file in $ZCONFDIR
# Kinds: config, env, rc, login, logout (the settings files, no name), and
# function, app, lib, recipe (with a name; the extension .zsh or .kdl is optional,
# but not allowed for function).
# Usage: get_user_file <kind> [<name>]
# Example: get_user_file app fzf -> ~/.config/zconfig/apps/fzf.zsh
# Output: the path; also sets REPLY
# Returns: 0 success, 2 invalid usage, kind or name
get_user_file() {
    REPLY=""
    (( ARGC == 1 || ARGC == 2 )) || return 2
    if [[ -z ${ZCONFDIR:-} ]]; then
        printe "ZCONFDIR is not set."
        return 2
    fi
    local -A settings=($_USER_SETTINGS) dirs=($_USER_DIRS)
    local -A extensions=(app .zsh lib .zsh recipe .kdl)
    local kind=$1 name=${2:-}
    if (( ${+settings[$kind]} )); then
        (( ARGC == 1 )) || return 2
        REPLY=$ZCONFDIR/${settings[$kind]}.zsh
    elif (( ${+dirs[$kind]} )); then
        (( ARGC == 2 )) || return 2
        name=${name%${extensions[$kind]:-}}
        _user_name_ok $kind $name || return 2
        REPLY=$ZCONFDIR/${dirs[$kind]}/$name${extensions[$kind]:-}
    else
        return 2
    fi
    print -r -- $REPLY
}

# List the existing user files of a kind
# Kinds: settings (the five settings files, in loading order), function, app, lib, recipe.
# Symlinks to files count; .zwc files and commands starting with _ or . do not.
# Usage: get_user_files <kind>
# Output: paths, one per line; also sets reply
# Returns: 0 at least one found, 1 none, 2 invalid usage
get_user_files() {
    reply=()
    (( ARGC == 1 )) && [[ -n ${ZCONFDIR:-} ]] || return 2
    local -A dirs=($_USER_DIRS)
    local kind name dir=$ZCONFDIR/${dirs[$1]:-}
    case $1 in
        settings)
            for kind name in $_USER_SETTINGS; do
                [[ -f $ZCONFDIR/$name.zsh ]] && reply+=($ZCONFDIR/$name.zsh)
            done
            ;;
        function)
            reply=($dir/[^_.]*(N-.))
            reply=(${reply:#*.zwc})
            ;;
        app|lib) reply=($dir/*.zsh(N-.)) ;;
        recipe)  reply=($dir/*.kdl(N-.)) ;;
        *)       return 2 ;;
    esac
    (( ${#reply} )) || return 1
    print -rl -- $reply
}

# Check if a directory holds a user configuration: at least one of the five
# settings files or the directories lib/, functions/, apps/, recipes/ (e.g. before linking)
# Usage: is_user_config_dir <dir>
# Returns: 0 true, 1 false, 2 invalid usage
is_user_config_dir() {
    (( ARGC == 1 )) && [[ -n $1 ]] || return 2
    [[ -d $1 ]] || return 1
    local kind name
    for kind name in $_USER_SETTINGS; do
        [[ -f $1/$name.zsh ]] && return 0
    done
    for kind name in $_USER_DIRS; do
        [[ -d $1/$name ]] && return 0
    done
    return 1
}

## Settings

# List the settings that can be set in zconfig.zsh, with their defaults
# Read from the lines "export ZSH_NAME=${ZSH_NAME:-default}" of inc/zconfig.zsh,
# so the defaults are written in one place only
# Usage: get_zconfig_settings
# Output: "name|default", one per line, in the order of inc/zconfig.zsh; also sets reply
# Returns: 0 success, 1 the file cannot be read, 2 invalid usage
get_zconfig_settings() {
    (( ARGC == 0 )) || return 2
    reply=()
    local file=${ZDOTDIR:-}/inc/zconfig.zsh line
    [[ -r $file ]] || return 1
    local -a match mbegin mend
    for line in "${(@f)$(<$file)}"; do
        [[ $line =~ '^export (ZSH_[A-Z0-9_]+)=\$\{([A-Z0-9_]+):-([^}]*)\}' ]] || continue
        [[ ${match[1]} == ${match[2]} ]] && reply+=("${match[1]}|${match[3]}")
    done
    print -rl -- $reply
}

## State

# Get the user commands whose names zconfig already uses
# A zconfig command of the same name wins (it comes first in fpath), and so does
# a function of zconfig's lib/. Without names, checks every file in functions/.
# Usage: get_user_conflicts [<name>...]
# Output: "name|command" or "name|lib", one per line; also sets reply
# Returns: 0 at least one conflict, 1 none
get_user_conflicts() {
    local -a names=("$@")
    if (( ! ARGC )); then
        get_user_files function >/dev/null
        names=(${reply:t})
    fi
    reply=()
    local name
    for name in $names; do
        if [[ -n ${ZSH_FUNCS_DIR:-} && -f $ZSH_FUNCS_DIR/$name ]]; then
            reply+=("$name|command")
        elif [[ -n ${ZSH_LIB_DIR:-} && ${functions_source[$name]:-} == $ZSH_LIB_DIR/* ]]; then
            reply+=("$name|lib")
        fi
    done
    (( ${#reply} )) || return 1
    print -rl -- $reply
}

# Get whether a user file was loaded in this shell and, if not, why, when known
# Files are tracked only in interactive shells (docs/ZFILES.md).
# Usage: get_user_load_state <file>
# Output: "state|reason" (loaded, missing, not loaded); also sets
# reply=(state [reason]) and REPLY to the state
# Returns: 0 loaded, 1 not loaded or missing, 2 invalid usage
get_user_load_state() {
    reply=() REPLY=""
    (( ARGC == 1 )) || return 2
    local file=$1 reason="" dir=${1:h:t}
    local -a mtime
    if [[ ${ZFILES[$file]:-} == 1 ]]; then
        reply=(loaded)
    elif [[ ! -f $file ]]; then
        reply=(missing)
    else
        if [[ ${ZFILES[$file]:-} == 0 ]]; then
            reason="did not finish loading"
        elif [[ ${file:t} == zlogout.zsh ]]; then
            reason="loads on logout"
        elif [[ ${file:t} == zlogin.zsh && ! -o login ]]; then
            reason="login shells only"
        elif [[ $dir == (lib|apps) ]] && (( ! ${ZSH_LOAD_LIB:-1} )); then
            reason="ZSH_LOAD_LIB=0"
        elif [[ $dir == apps ]] && (( ! ${ZSH_LOAD_APPS:-1} )); then
            reason="ZSH_LOAD_APPS=0"
        elif (( ! ${#ZFILES} )); then
            reason="files are tracked in interactive shells only"
        # mtime has whole seconds: a file changed in the second the shell started counts
        elif [[ -n ${ZFILES_START[$ZDOTDIR/.zshenv]:-} ]] && zstat -A mtime +mtime -- $file 2>/dev/null &&
             (( mtime[1] >= int(ZFILES_START[$ZDOTDIR/.zshenv]) )); then
            reason="created after this shell started"
        fi
        reply=("not loaded" ${reason:+$reason})
    fi
    REPLY=${reply[1]}
    print -r -- "${(j:|:)reply}"
    [[ $REPLY == loaded ]]
}

# Get the state of every settings file and directory of the user, as zconfig
# status shows it
# Each row is name|state|details|extra|loaded. state is, for a file: loaded, not
# loaded, exists (zlogout.zsh), not created; for a directory: not created, empty,
# or a count such as "2 libraries". details and extra may be empty: a load time,
# a reason in parentheses, or for lib/ and apps/ "N loaded" and their time.
# recipes/ is never loaded: zapp reads it, so details only name the recipes of
# zconfig that yours override.
# loaded is 1 for a file loaded in this shell, and for a directory of which
# something is in use (functions/ in fpath), else 0.
# Usage: get_user_status
# Output: one row per line; also sets reply
# Returns: 0 success, 1 $ZCONFDIR does not exist, 2 invalid usage
get_user_status() {
    reply=()
    (( ARGC == 0 )) || return 2
    [[ -n ${ZCONFDIR:-} && -d $ZCONFDIR ]] || return 1
    local -a rows=() files reasons
    local kind name dir file state detail extra
    local -i in_use
    for kind name in $_USER_SETTINGS; do
        file=$ZCONFDIR/$name.zsh
        get_user_load_state $file >/dev/null
        state=${reply[1]} detail="" in_use=0
        # Every file of the user is optional: "missing" would read as an error
        [[ $state == missing ]] && state="not created"
        if [[ $state == loaded ]]; then
            in_use=1
            printf -v detail "%.2f ms" ${ZFILES_TIME[$file]:-0}
        elif [[ ${reply[2]:-} == "loads on logout" ]]; then
            state=exists detail="(${reply[2]})"
        elif [[ -n ${reply[2]:-} ]]; then
            detail="(${reply[2]})"
        fi
        rows+=("$name.zsh|$state|$detail||$in_use")
    done

    local -A singular=(lib library function function app "app config" recipe recipe)
    local -A plural=(lib libraries function functions app "app configs" recipe recipes)
    integer loaded
    float ms
    for kind dir in $_USER_DIRS; do
        detail="" extra="" in_use=0
        if [[ ! -d $ZCONFDIR/$dir ]]; then
            state="not created"
        elif ! get_user_files $kind >/dev/null; then
            state=empty
        else
            files=($reply)
            str_plural ${#files} ${singular[$kind]} ${plural[$kind]} >/dev/null
            state=$REPLY
            if [[ $kind == recipe ]]; then
                reasons=()
                for file in $files; do
                    [[ -e ${ZSH_RECIPES_DIR:-$ZDOTDIR/recipes}/${file:t} ]] && reasons+=(${file:t:r})
                done
                (( ${#reasons} )) && detail="${#reasons} instead of zconfig's: ${(j:, :)reasons}"
            elif [[ $kind == function ]]; then
                (( ${fpath[(Ie)$ZCONFDIR/functions]} )) && in_use=1
                if (( ! ${ZSH_LOAD_LIB:-1} )); then
                    detail="(ZSH_LOAD_LIB=0)"
                elif (( ! ${ZSH_LOAD_USER_FUNCS:-1} )); then
                    detail="(ZSH_LOAD_USER_FUNCS=0)"
                elif get_user_conflicts >/dev/null; then
                    detail="${#reply} hidden by zconfig: ${(j:, :)${reply%%|*}}"
                fi
            else
                loaded=0 ms=0 reasons=()
                for file in $files; do
                    if get_user_load_state $file >/dev/null; then
                        (( loaded++ ))
                        (( ms += ${ZFILES_TIME[$file]:-0} ))
                    elif [[ -n ${reply[2]:-} ]]; then
                        reasons+=(${reply[2]})
                    fi
                done
                (( loaded )) && in_use=1
                detail="$loaded loaded"
                (( loaded )) && printf -v extra "%.2f ms" $ms
                (( ${#reasons} )) && extra+="${extra:+ }(${(j:, :)${(@u)reasons}})"
            fi
        fi
        rows+=("$dir/|$state|$detail|$extra|$in_use")
    done
    reply=("${rows[@]}")
    print -rl -- $reply
}

## Creation

# Create a user file from its template in templates/user/
# A command has two templates: the minimal one, and with "full" one that shows all of fn.zsh
# Never overwrites a file. Missing directories are created inside $ZCONFDIR, which
# can be a symlink, e.g. to a dotfiles repository; a broken symlink is an error.
# Usage: create_user_file <kind> [<name>] [full]
# Example: create_user_file function hello -> ~/.config/zconfig/functions/hello
# Output: the path; also sets REPLY
# Returns: 0 created, 1 it exists already, 2 invalid usage or error
create_user_file() {
    local full=""
    if (( ARGC == 3 )) && [[ $1 == function && $3 == full ]]; then
        full=-full
        shift -p
    fi
    get_user_file "$@" >/dev/null || return 2
    local file=$REPLY template name
    if [[ -L $file && ! -e $file ]]; then
        get_tilde_path $file >/dev/null
        printe "Broken symlink: $REPLY"
        return 2
    fi
    if [[ -e $file ]]; then
        print -r -- $file
        return 1
    fi
    case $1 in
        function) template=function$full name=${file:t} ;;
        app|lib)  template=$1.zsh name=${file:t:r} ;;
        recipe)   template=recipe.kdl name=${file:t:r} ;;
        *)        template=${file:t} ;;
    esac
    template=$ZDOTDIR/templates/user/$template
    if [[ ! -r $template ]]; then
        printe "Template not found: $template"
        return 2
    fi
    if ! mkdir -p -- ${file:h} 2>/dev/null; then
        get_tilde_path ${file:h} >/dev/null
        printe "Cannot create the directory $REPLY"
        return 2
    fi
    local content=$(<$template)
    content=${content//@NAME@/$name}
    content=${content//@DATE@/${(%):-%D{%Y-%m-%d}}}
    print -r -- $content > $file || return 2
    REPLY=$file
    print -r -- $file
}

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
