#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start ${0:A}

##
# Automatic check for updates of zconfig and of the dotfiles: before the first
# prompt, a check that is due starts in the background, and the next shell says in
# one line what it found. Nothing is ever updated here. See docs/INSTALL.md.
#
# The names of the two checks are zconfig and dotfiles. Each has two files in
# $ZSH_STATE_DIR/updates: <name>.state, replaced as a whole, and <name>.lock, which
# is never removed, so that all shells lock the same file. An ordinary start only
# reads the state files, and runs no other program.
#
# The functions use local variables of their caller (dynamic scoping):
#   state    associative array: last_attempt and last_success (epoch, 0 = never),
#            pending (1 = something was found, and nobody has been told yet)
#   lock_fd  the descriptor of the held lock
# Depends on: git.zsh, update.zsh, strings.zsh, print.zsh
##

## State

# Get how often a check runs
# Usage: _autocheck_interval <name>
# Sets: REPLY to hours, 0 = never
# Returns: 0 success, 1 the setting is invalid, so the default is used
_autocheck_interval() {
    case $1 in
        zconfig)  REPLY=${ZSH_UPDATE_CHECK_INTERVAL:-24} ;;
        dotfiles) REPLY=${ZSH_DOTFILES_CHECK_INTERVAL:-24} ;;
    esac
    [[ $REPLY == <0-99999> ]] && return 0
    REPLY=24
    return 1
}

# Get the repository of a check
# Usage: _autocheck_repo <name>
# Sets: REPLY
# Returns: 0 success, 1 there is none
_autocheck_repo() {
    [[ $1 == zconfig ]] && REPLY=${ZDOTDIR:A} || REPLY=${DOTSDIR:-}
    [[ -n $REPLY && -e $REPLY/.git ]]
}

# Read the state of a check; whatever is not a known number is ignored
# Usage: _autocheck_read <name>
# Sets: state
_autocheck_read() {
    local file=$ZSH_STATE_DIR/updates/$1.state key value
    state=(last_attempt 0 last_success 0 pending 0)
    [[ -r $file ]] || return 0
    while read -r key value; do
        [[ $key == (last_attempt|last_success|pending) && $value == <-> ]] || continue
        (( ${#value} <= 12 )) && state[$key]=$value
    done < $file
    return 0
}

# Write the state of a check; call it only with the lock
# Usage: _autocheck_write <name>
# Returns: 0 success, 1 failure
_autocheck_write() {
    local file=$ZSH_STATE_DIR/updates/$1.state key
    {
        for key in last_attempt last_success pending; do
            print -r -- "$key ${state[$key]}"
        done >| $file.new
    } 2>/dev/null && command mv -f -- $file.new $file 2>/dev/null
}

# Take the lock of a check, without waiting. The system releases it when the
# process ends, however that happens
# Usage: _autocheck_lock <name>
# Sets: lock_fd
# Returns: 0 success, 1 another shell has it, or it cannot be made
_autocheck_lock() {
    local dir=$ZSH_STATE_DIR/updates
    # Not in the directory of another user, e.g. for root in a sudo shell
    [[ -O $ZSH_STATE_DIR ]] && zsystem supports flock || return 1
    [[ -d $dir ]] || mkdir -p -m 700 $dir 2>/dev/null || return 1
    { : >>| $dir/$1.lock } 2>/dev/null || return 1
    zsystem flock -t 0 -f lock_fd $dir/$1.lock 2>/dev/null || return 1
}

# Get whether it is time for a check: after the interval, and an hour after a
# failure or an interrupted check
# Usage: _autocheck_due <name>
# Returns: 0 yes, 1 no
_autocheck_due() {
    _autocheck_interval $1
    (( REPLY )) || return 1
    (( state[last_success] == state[last_attempt] )) || REPLY=1
    # A time in the future: the clock was wrong then
    (( state[last_attempt] > EPOCHSECONDS || EPOCHSECONDS - state[last_attempt] >= REPLY * 3600 ))
}

# Note that a repository has just been fetched by a command, which also said what it
# found, so that the automatic check does not repeat it
# Usage: _autocheck_record <name>
# Returns: 0 always
_autocheck_record() {
    local -A state=(last_attempt $EPOCHSECONDS last_success $EPOCHSECONDS pending 0)
    local lock_fd
    # Taken: a check is running, and its result will be just as new
    _autocheck_lock $1 || return 0
    _autocheck_write $1
    zsystem flock -u $lock_fd
    return 0
}

## Check

# Get what waits in a repository, as the last fetch knows it
# Usage: _autocheck_waiting <name>
# Sets: REPLY to a text for a message, empty when nothing waits
_autocheck_waiting() {
    if [[ $1 == zconfig ]]; then
        _zconfig_state
        if (( REPLY )); then
            str_plural $REPLY "new commit" >/dev/null
            REPLY="zconfig: $REPLY (${g}zupdate${x})"
        else
            REPLY=""
        fi
    else
        _dots_state
        [[ -n $REPLY ]] && REPLY="dotfiles: $REPLY (${g}${reply[1]}${x})"
    fi
    return 0
}

# Check a repository, if it is still time for it: another shell may have been faster
# Usage: _autocheck_run <name>
# Returns: 0 checked, 1 not
_autocheck_run() {
    local -A state
    local lock_fd repo
    _autocheck_repo $1 || return 1
    repo=$REPLY
    _autocheck_lock $1 || return 1
    {
        _autocheck_read $1
        _autocheck_due $1 || return 1
        # Written before the attempt, so that an interrupted one also counts
        state[last_attempt]=$EPOCHSECONDS
        _autocheck_write $1 || return 1
        # Without an upstream there is nothing to fetch, but files can still wait
        if git -C $repo rev-parse -q --verify '@{upstream}' &>/dev/null; then
            _git_fetch $repo || return 1
        fi
        state[last_success]=${state[last_attempt]}
        _autocheck_waiting $1
        [[ -n $REPLY ]] && state[pending]=1 || state[pending]=0
        _autocheck_write $1
    } always {
        zsystem flock -u $lock_fd
    }
}

# Start checks in the background, detached from the shell and its terminal
# Usage: _autocheck_start <name>...
_autocheck_start() {
    (
        # Closing the terminal must not stop it, nor may it hold a directory
        trap '' HUP
        builtin cd -q /
        # No windows that ask for a password, and no lock in the way of the user's git
        export GCM_INTERACTIVE=never GIT_OPTIONAL_LOCKS=0
        local name
        for name in "$@"; do
            _autocheck_run $name
        done
    ) </dev/null &>/dev/null &!
}

## Before the first prompt

# Say what the last check found, once in all shells, and start the checks that are due
# In precmd rather than in .zshrc, so that zsh -c and zsh -ic do neither
# Usage: _autocheck_precmd
# Returns: 0 always
_autocheck_precmd() {
    precmd_functions=(${precmd_functions:#_autocheck_precmd})
    local -A state
    local -a messages=() due=()
    local name lock_fd
    for name in zconfig dotfiles; do
        _autocheck_interval $name
        (( REPLY )) && _autocheck_repo $name || continue
        _autocheck_read $name
        if (( state[pending] )) && _autocheck_lock $name; then
            # Read again: another shell may have said it in the meantime
            _autocheck_read $name
            if (( state[pending] )); then
                state[pending]=0
                if _autocheck_write $name; then
                    # The repository may have changed since the check
                    _autocheck_waiting $name
                    [[ -n $REPLY ]] && messages+=("$REPLY")
                fi
            fi
            zsystem flock -u $lock_fd
        fi
        _autocheck_due $name && due+=($name)
    done
    (( ${#messages} )) && printi "${(j: · :)messages}"
    (( ${#due} )) && _autocheck_start $due
    return 0
}

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
