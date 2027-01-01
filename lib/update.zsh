#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start ${0:A}

##
# Shared by zupdate and zsync: the download and the state of the dotfiles
# repository, and the changes that an update brings to the running shell.
# Nothing here commits or pushes: only zsync does.
#
# The functions use local variables of the calling command (dynamic scoping):
#   opts         its options; no-reload is read
#   quiet        1 for less output
#   dots_asked   1 when the dotfiles were asked for, so that missing ones are an error
#   dots_label   set by _dots_ready: the path of the repository for messages
#   dots_changed the user's files changed by a download, for _update_apply
#   config_old, config_new  the commits of zconfig before and after its update
# Depends on: autocheck.zsh, git.zsh, files.zsh, strings.zsh, print.zsh, shell.zsh (reload_zconfig)
##

## Changes in this shell

# Apply the changes of zconfig and of the user's settings to this shell, with one reload
# Usage: _update_apply
# Returns: 0 success, 1 the reload failed
_update_apply() {
    local entry file
    # Of the settings: what a reload takes up, what needs a new shell, and zconfig.zsh
    local -i reload_user=0 restart_user=0 settings_user=0
    for entry in $dots_changed; do
        file=${entry#*:}
        case $file in
            # Removed files, and commands in a directory that is not in fpath yet,
            # cannot be taken up by a reload
            lib/*.zsh)
                [[ $entry == D:* ]] && restart_user=1 || reload_user=1 ;;
            functions/[^_.]*)
                if [[ $entry == D:* ]] || (( ! ${fpath[(Ie)$ZCONFDIR/functions]} )); then
                    restart_user=1
                else
                    reload_user=1
                fi
                ;;
            zconfig.zsh) settings_user=1 ;;
            (zshenv|zshrc|zlogin|zlogout).zsh|apps/*.zsh) restart_user=1 ;;
        esac
    done

    local -i failed=0
    if [[ -n $config_new ]] || (( reload_user )); then
        if (( ${+opts[no-reload]} )); then
            (( reload_user )) && printi "Your lib/ or functions/ changed: run ${g}reload_zconfig${x} to apply it."
        elif (( ! ${+functions[reload_zconfig]} )); then
            printw "Run ${c}reload${x} to apply the changes."
        else
            local -a reload_opt=()
            (( quiet )) && reload_opt=(-q)
            reload_zconfig $reload_opt || failed=1
        fi
    fi
    # Files that are read only at shell startup need a new shell
    if [[ -n $config_old && -n $config_new ]] && (( ! ${+opts[no-reload]} )); then
        local -a changed=("${(@f)$(git -C "${ZDOTDIR:A}" diff --name-only "$config_old" "$config_new" 2>/dev/null)}")
        local -a startup=(${(M)changed:#(.z(shenv|profile|shrc|login|logout)|(inc|apps)/*.zsh|plugins/*.zsh)})
        if (( ${#startup} )); then
            # Information, not a problem: unlike startup files changed by an installer
            printi "The update changed files read at shell startup: ${startup[*]}"
            printi "Run ${c}reload${x} to apply them (functions and lib are already reloaded)."
        fi
    fi
    if (( settings_user )); then
        printi "Your settings changed: open a new terminal to apply them (${g}reload${x} keeps the old values)."
    elif (( restart_user )); then
        printi "Your configuration changed: open a new terminal, or run ${g}reload${x}, to apply it."
    fi
    return $failed
}

## Dotfiles

# Check that the dotfiles repository can be updated; its problems are reported
# Usage: _dots_ready
# Returns: 0 yes, 1 no, 2 there is none, and it was not asked for by name
_dots_ready() {
    # A shell older than DOTSDIR: never build a path from an empty prefix
    if [[ -z ${DOTSDIR:-} ]]; then
        printe "DOTSDIR is not set in this shell: open a new terminal to update your dotfiles."
        return 1
    fi
    get_tilde_path $DOTSDIR >/dev/null
    dots_label=$c$REPLY$x
    if [[ ! -e $DOTSDIR && ! -L $DOTSDIR ]]; then
        (( dots_asked )) || return 2
        printe "There is no dotfiles repository in $dots_label. Clone yours with ${g}zdotfiles <owner/repo>${x}"
        return 1
    fi
    if [[ ! -e $DOTSDIR ]]; then
        printe "$dots_label is a broken link."
        return 1
    fi
    if ! is_git_repo $DOTSDIR; then
        printe "$dots_label is not a git repository."
        return 1
    fi
    local problem=""
    if ! get_git_status $DOTSDIR >/dev/null; then
        problem="git cannot read it"
    elif [[ -n ${reply[9]} ]]; then
        problem="a ${reply[9]} is in progress; finish or abort it first"
    elif (( reply[8] )); then
        problem="it has unresolved conflicts"
    else
        case $REPLY in
            detached)    problem="it is on no branch (detached HEAD)" ;;
            no-upstream) problem="its branch '${reply[1]}' has no upstream" ;;
            gone)        problem="the upstream of its branch '${reply[1]}' does not exist" ;;
        esac
    fi
    [[ -z $problem ]] && return 0
    printe "Dotfiles in $dots_label were left as they are: $problem."
    return 1
}

# List the files of the dotfiles repository that are not committed
# Usage: _dots_changes
# Sets: reply to "<XY> <path>" entries, new files one by one
_dots_changes() {
    # Submodules: only a new commit in one can be committed here
    reply=(${(0)"$(git -C $DOTSDIR status --porcelain -z --untracked-files=all --no-renames \
        --ignore-submodules=dirty 2>/dev/null)"})
}

# Count the commits of the dotfiles that are not in the upstream
# Usage: _dots_unpushed
# Sets: REPLY
_dots_unpushed() {
    REPLY=$(git -C $DOTSDIR rev-list --count '@{upstream}..HEAD' 2>/dev/null)
    REPLY=${REPLY:-0}
}

# Count what waits in the dotfiles repository, as the last fetch knows it, with one
# run of git, because it is also used before the first prompt of a shell
# Usage: _dots_count
# Sets: reply to (new commits, commits not pushed, files not committed)
_dots_count() {
    local -a lines words
    # The same files as in _dots_changes
    lines=(${(0)"$(git --no-optional-locks -C $DOTSDIR status --porcelain=v2 --branch -z \
        --untracked-files=all --no-renames --ignore-submodules=dirty 2>/dev/null)"})
    words=(${=${(M)lines:#\# branch.ab *}})
    reply=(${${words[4]:-0}#-} ${${words[3]:-0}#+} ${#lines:#\# *})
}

# Say how many files are not committed and how many commits are not pushed
# Usage: _dots_local
# Sets: REPLY, empty when there are none; reply as _dots_count
_dots_local() {
    local -a parts=()
    _dots_count
    if (( reply[3] )); then
        str_plural ${reply[3]} "file" >/dev/null
        parts+=("$REPLY not committed")
    fi
    if (( reply[2] )); then
        str_plural ${reply[2]} "commit" >/dev/null
        parts+=("$REPLY not pushed")
    fi
    REPLY=${(j:, :)parts}
}

# Print what git said about a failure, without passwords from URLs or its hints
# Usage: _dots_git_says <output>
_dots_git_says() {
    hide_url_credentials "$1" >/dev/null
    local -a lines=(${${(f)REPLY}:#hint:*})
    (( ${#lines} )) && print -rlu2 -- "  "${^lines}
}

# Show which files a download changed, as git pull does for zconfig
# Usage: _dots_stat <old_head> <new_head>
_dots_stat() {
    (( quiet )) || [[ $1 == "$2" ]] && return 0
    git -C $DOTSDIR --no-pager diff --no-color --no-ext-diff --stat --summary $1 $2 2>/dev/null
    return 0
}

# Remember which files of the user's settings a download changed, if
# $ZCONFDIR leads to the repository
# Usage: _dots_note <old_head> <new_head>
# Sets: dots_changed to "<status letter>:<path in zconfig/>" entries
_dots_note() {
    [[ $1 != "$2" && -d ${ZCONFDIR:-} && ${ZCONFDIR:A} == ${DOTSDIR:A}/* ]] || return 0
    [[ ${ZCONFDIR:A} == ${${:-$DOTSDIR/zconfig}:A} ]] || return 0
    local dir=${${ZCONFDIR:A}#${DOTSDIR:A}/} state file
    for state file in ${(0)"$(git -C $DOTSDIR diff --name-status --no-renames -z $1 $2 -- $dir 2>/dev/null)"}; do
        dots_changed+=("$state:${file#$dir/}")
    done
}

# Download changes, without a commit, a stash or a merge
# Usage: _dots_pull
# Returns: 0 success, 1 failure (reported)
_dots_pull() {
    local old_head new_head output
    old_head=$(git -C $DOTSDIR rev-parse HEAD 2>/dev/null)
    # Messages in English, to tell the reasons of a failure apart; --no-rebase,
    # because older versions of git let pull.rebase win over --ff-only
    output=$(LC_ALL=C git -C $DOTSDIR pull --no-rebase --ff-only --no-autostash 2>&1)
    if (( status != 0 )); then
        if [[ $output == *"ossible to fast-forward"* ]]; then
            printe "Your dotfiles and their remote have different commits. Run ${g}zsync${x} to join them."
        elif [[ $output == *"would be overwritten by"* ]]; then
            printe "The update of your dotfiles would overwrite local changes. Run ${g}zsync${x} to commit them first."
            _dots_git_says "$output"
        else
            printe "Your dotfiles could not be downloaded:"
            _dots_git_says "$output"
        fi
        return 1
    fi
    _autocheck_record dotfiles
    new_head=$(git -C $DOTSDIR rev-parse HEAD 2>/dev/null)
    if [[ $old_head == "$new_head" ]]; then
        (( quiet )) || prints "Your dotfiles are already up to date."
    else
        str_plural $(git -C $DOTSDIR rev-list --count $old_head..$new_head 2>/dev/null) "new commit" >/dev/null
        prints "Your dotfiles are updated: $REPLY."
        _dots_stat $old_head $new_head
        _dots_note $old_head $new_head
    fi
}

# Update the dotfiles, download only
# Usage: _dots_download
# Returns: 0 success, or none and not asked for, 1 failure
_dots_download() {
    local dots_label
    _dots_ready
    case $status in
        1) return 1 ;;
        2) return 0 ;;
    esac
    (( quiet )) || printi "Checking dotfiles..."
    _dots_pull || return 1
    _dots_local
    [[ -n $REPLY ]] && printi "Your dotfiles have local changes: $REPLY. Run ${g}zsync${x} to commit and push."
    return 0
}

## State

# Say what waits in the dotfiles repository, here or in the remote; without -f only
# the last fetch is used, so there is no connection
# Usage: _dots_state [-f]
# Sets: REPLY, empty when nothing waits; reply to the command that does what is needed
# Returns: 0 success, 1 the fetch failed
_dots_state() {
    local -i rc=0
    if [[ ${1:-} == -f ]]; then
        _git_fetch $DOTSDIR && _autocheck_record dotfiles || rc=1
    fi
    local run="zsync -d"
    _dots_local
    [[ -n $REPLY ]] && run=zsync
    local -a parts=($REPLY)
    if (( reply[1] )); then
        str_plural ${reply[1]} "new commit" >/dev/null
        parts=($REPLY $parts)
    fi
    REPLY=${(j:, :)parts}
    reply=("$run")
    return $rc
}

# Count the new commits of zconfig, as the last fetch knows it
# Usage: _zconfig_state
# Sets: REPLY, 0 also when it is not known
_zconfig_state() {
    REPLY=$(git -C ${ZDOTDIR:A} rev-list --count 'HEAD..@{upstream}' 2>/dev/null)
    REPLY=${REPLY:-0}
}

# Check the dotfiles
# Usage: _dots_check
# Returns: 0 confirmed up to date, or none and not asked for, 1 otherwise
_dots_check() {
    local dots_label
    _dots_ready
    case $status in
        1) return 1 ;;
        2) return 0 ;;
    esac
    printi "Checking dotfiles..."
    local -i rc=0
    if ! _dots_state -f; then
        printw "Your dotfiles could not be checked: fetch failed."
        rc=1
    fi
    if [[ -n $REPLY ]]; then
        printw "Dotfiles: $REPLY. Run ${g}${reply[1]}${x}."
        rc=1
    fi
    (( rc )) || prints "Your dotfiles are up to date."
    return $rc
}

## Notices: one line about the other repository, only when something waits there

# As the last fetch knows it, so without a connection
# Usage: _dots_notice
# Returns: 0 always: it is no part of the result of a command
_dots_notice() {
    local dots_label dots_asked=0
    _dots_ready || return 0
    _dots_state
    [[ -n $REPLY ]] && printi "Dotfiles: $REPLY. Run ${g}${reply[1]}${x}."
    return 0
}

# Usage: _zconfig_notice
# Returns: 0 always
_zconfig_notice() {
    _zconfig_state
    (( REPLY )) || return 0
    str_plural $REPLY "new commit" >/dev/null
    printi "zconfig: $REPLY. Run ${g}zupdate${x}."
    return 0
}

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
