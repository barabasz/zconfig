#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start ${0:A}

##
# Git repository helpers: discovery, parallel fetch, status parsing (used by zgit)
# update checks (used by zupdate and zinfo) and addresses (used by zdotfiles)
# Depends on: git, varia.zsh (run_timeout), files.zsh (get_file_mtime)
##

## Discovery

# Check if a directory is the top level of a git working tree
# A .git directory, or a .git file (worktrees, submodules), must be present
# Usage: is_git_repo <dir>
# Returns: 0 true, 1 false, 2 invalid usage
is_git_repo() {
    (( ARGC == 1 )) || return 2
    [[ -n $1 && -d $1 && ( -d $1/.git || -f $1/.git ) ]]
}

# List git repositories that are direct subdirectories of a directory
# Hidden directories, plain files (e.g. .DS_Store) and directories that are
# not git clones are skipped; symlinks to repositories are included
# Usage: get_git_repos <dir>
# Output: one repository path per line
# Sets: reply to array of repository paths (sorted by name)
# Returns: 0 at least one repository found, 1 none found, 2 invalid usage
get_git_repos() {
    (( ARGC == 1 )) || return 2
    reply=()
    local dir
    for dir in $1/*(N-/on); do
        is_git_repo $dir && reply+=($dir)
    done
    (( ${#reply} )) || return 1
    print -rl -- $reply
}

# Get the top directory of the git working tree in which a path lies
# The place of the path itself counts: a symlink at its end is not followed, but
# those above it are. The path does not have to exist. A directory that is itself
# a repository lies in the one around it, if any: see is_git_repo.
# Usage: get_git_root <path>
# Example: get_git_root ~/.config/zconfig -> ~/.dotfiles, when ~/.config is a link to it
# Output: the directory (stdout); also sets REPLY
# Returns: 0 success, 1 not in a repository, 2 invalid usage
get_git_root() {
    (( ARGC == 1 )) && [[ -n $1 ]] || return 2
    REPLY=""
    local dir=${1:a:h}
    dir=${dir:A}
    while ! is_git_repo $dir; do
        [[ $dir == / ]] && return 1
        dir=${dir:h}
    done
    REPLY=$dir
    print -r -- "$REPLY"
}

## Addresses

# Get a form of a repository address that is the same for every way to write it
# On GitHub https, ssh, a missing .git and the letter case make no difference; a
# local path becomes absolute, without symlinks; any other address stays as it is.
# Usage: get_git_url_id <url>
# Example: get_git_url_id git@github.com:Me/Dots.git -> github.com/me/dots
# Output: the form to compare (stdout); also sets REPLY
# Returns: 0 success, 2 invalid usage
get_git_url_id() {
    (( ARGC == 1 )) && [[ -n $1 ]] || return 2
    local lower=${(L)1}
    local -a match mbegin mend
    if [[ $lower =~ '^(https?|git|ssh|git\+ssh)://([^/]*@)?((www|ssh)\.)?github\.com(:[0-9]+)?/+([^/]+)/([^/]+)/*$' ]]; then
        REPLY=github.com/${match[6]}/${match[7]%.git}
    elif [[ $lower =~ '^([^/@:]+@)?(ssh\.)?github\.com:/*([^/]+)/([^/]+)/*$' ]]; then
        REPLY=github.com/${match[3]}/${match[4]%.git}
    elif [[ $1 == *://* || ${1%%/*} == *:* ]]; then
        REPLY=$1
    else
        REPLY=${1:A}
    fi
    print -r -- "$REPLY"
}

# Remove user names, passwords and tokens from every URL in a text, e.g. before
# printing an address or a message of git
# Usage: hide_url_credentials <text>
# Example: hide_url_credentials https://me:token@example.com/x -> https://example.com/x
# Output: the text (stdout); also sets REPLY
# Returns: 0 success, 2 invalid usage
hide_url_credentials() {
    (( ARGC == 1 )) || return 2
    setopt local_options extended_glob
    # Up to the last @ before the path: a password can contain one
    REPLY=${1//:\/\/[^\/[:space:]]##@/:\/\/}
    print -r -- "$REPLY"
}

## Remote

# Fetch a repository without questions and within a time limit (internal)
# Password, askpass and ssh prompts are disabled (credential helpers and
# ssh-agent still work), so a fetch that needs a password fails instead of
# blocking the shell; an unreachable remote fails after the time limit
# Usage: _git_fetch <repo> [<git fetch option>...]
# Returns: status of git fetch, 124 timed out
_git_fetch() {
    local repo=$1
    shift
    local -x GIT_TERMINAL_PROMPT=0 GIT_ASKPASS=true
    # Keep the user's ssh command (env or core.sshCommand), only add options;
    # a custom ssh wrapper program (GIT_SSH) is left untouched
    if [[ -z ${GIT_SSH:-} ]]; then
        local ssh_cmd=${GIT_SSH_COMMAND:-$(git -C $repo config --get core.sshCommand 2>/dev/null)}
        local -x GIT_SSH_COMMAND="${ssh_cmd:-ssh} -o BatchMode=yes -o ConnectTimeout=5"
    fi
    run_timeout 15 git -C $repo fetch --quiet "$@" </dev/null >/dev/null 2>&1
}

# Fetch all remotes of many repositories in parallel (quietly, with --prune),
# without questions and within a time limit (see _git_fetch)
# Usage: fetch_git_repos <repo>...
# Output: nothing
# Sets: reply to array of repositories whose fetch failed
# Returns: 0 all fetched, 1 at least one fetch failed, 2 invalid usage
fetch_git_repos() {
    (( ARGC )) || return 2
    # No job control messages ([1] 12345, done ...) in interactive shells
    setopt local_options no_monitor no_notify
    local repo
    local -a pids=()
    for repo in "$@"; do
        _git_fetch $repo --all --prune &
        pids+=($!)
    done
    reply=()
    local -i i
    for (( i = 1; i <= ARGC; i++ )); do
        wait $pids[i] || reply+=(${argv[i]})
    done
    (( ${#reply} == 0 ))
}

## Status

# Read the state of a repository relative to its upstream, plus local changes
# Uses only local data: run fetch_git_repos (or git fetch) first to compare
# with the current state of the remote
# Usage: get_git_status <repo>
# Output: the sync state (same as REPLY)
# Sets: REPLY to sync state, one of: up-to-date ahead behind diverged
#       no-upstream gone (upstream branch deleted) detached
# Sets: reply=(branch upstream ahead behind staged modified untracked conflicts operation)
#       operation is one of: merge rebase cherry-pick revert bisect (or empty)
# Returns: 0 success, 1 not a git repository or git failed, 2 invalid usage
get_git_status() {
    (( ARGC == 1 )) || return 2
    REPLY="" reply=()
    is_git_repo $1 || return 1
    local -a lines
    lines=("${(@f)$(git -C $1 status --porcelain=v2 --branch 2>/dev/null)}") || return 1

    local branch="" upstream="" line
    local -i ahead=0 behind=0 staged=0 modified=0 untracked=0 conflicts=0 has_ab=0
    local -a words
    for line in $lines; do
        case $line in
            ('# branch.head '*)     branch=${line#\# branch.head } ;;
            ('# branch.upstream '*) upstream=${line#\# branch.upstream } ;;
            ('# branch.ab '*)
                words=(${=line})
                ahead=${words[3]#+} behind=${words[4]#-} has_ab=1
                ;;
            ([12]' '*)
                # XY: X = index (staged), Y = worktree (not staged); '.' = unchanged
                [[ ${line[3]} != . ]] && (( staged++ ))
                [[ ${line[4]} != . ]] && (( modified++ ))
                ;;
            ('u '*) (( conflicts++ )) ;;
            ('? '*) (( untracked++ )) ;;
        esac
    done

    # An operation in progress (git dir is .git, or read from a .git file)
    local git_dir=$1/.git operation=""
    [[ -f $git_dir ]] && git_dir=$(git -C $1 rev-parse --absolute-git-dir 2>/dev/null)
    if [[ -d $git_dir/rebase-merge || -d $git_dir/rebase-apply ]]; then operation=rebase
    elif [[ -f $git_dir/MERGE_HEAD ]]; then operation=merge
    elif [[ -f $git_dir/CHERRY_PICK_HEAD ]]; then operation=cherry-pick
    elif [[ -f $git_dir/REVERT_HEAD ]]; then operation=revert
    elif [[ -f $git_dir/BISECT_LOG ]]; then operation=bisect
    fi

    if [[ $branch == "(detached)" ]]; then
        REPLY=detached
    elif [[ -z $upstream ]]; then
        REPLY=no-upstream
    elif (( ! has_ab )); then
        # Upstream is configured but its remote branch no longer exists
        REPLY=gone
    elif (( ahead && behind )); then
        REPLY=diverged
    elif (( ahead )); then
        REPLY=ahead
    elif (( behind )); then
        REPLY=behind
    else
        REPLY=up-to-date
    fi
    reply=("$branch" "$upstream" $ahead $behind $staged $modified $untracked $conflicts "$operation")
    print -r -- $REPLY
}

# Get repository version from git (tag or short commit hash, plus commit date)
# Usage: get_git_version [dir]
# Example: get_git_version "$ZDOTDIR" -> v1.1.0-16-gcbf962c (2026-12-14)
# Output: "<ref> (<YYYY-MM-DD>)" (stdout); also sets REPLY and reply=(ref date)
# Returns: 0 success, 1 not a git repository or no commits, 2 invalid usage
get_git_version() {
    (( ARGC <= 1 )) || return 2
    local repo=${1:-.}
    REPLY="" reply=()
    [[ -d $repo ]] || return 1
    local ref date
    ref=$(git -C "$repo" describe --tags --always 2>/dev/null) || return 1
    date=$(git -C "$repo" log -1 --format=%cs 2>/dev/null) || return 1
    [[ -n $ref ]] || return 1
    reply=("$ref" "$date")
    REPLY=${date:+"$ref ($date)"}
    [[ -n $REPLY ]] || REPLY=$ref
    print -r -- "$REPLY"
}

## Updates

# Compare a repository with its upstream, to check for an update
# Without -f only the data of the last fetch is used, so it is instant; with
# -f the upstream's remote is fetched first (see _git_fetch)
# Usage: get_git_update [-f] <repo>
# Example: get_git_update -f "$ZDOTDIR" -> behind 3
# Output: the state (same as REPLY)
# Sets: REPLY to one of: current, behind <n>, ahead <n>, diverged <ahead> <behind>, unknown
# Sets: reply=(state ahead behind fetched reason); fetched is the time of the last
#       fetch, or of the clone before any fetch (epoch, empty if unknown); reason
#       says why the state is unknown:
#       not a git repository, no upstream branch, fetch failed
# Returns: 0 current, 1 any other state, 2 invalid usage
get_git_update() {
    local -i fetch=0
    if [[ ${1:-} == -f ]]; then
        fetch=1
        shift
    fi
    (( ARGC == 1 )) && [[ -n $1 ]] || return 2
    local repo=$1 state=unknown reason="" fetched="" git_dir
    local -i ahead=0 behind=0
    local -a counts
    if ! is_git_repo $repo; then
        reason="not a git repository"
    elif ! git -C $repo rev-parse -q --verify '@{upstream}' >/dev/null 2>&1; then
        reason="no upstream branch"
    elif (( fetch )) && ! _git_fetch $repo; then
        reason="fetch failed"
    else
        counts=(${=$(git -C $repo rev-list --left-right --count 'HEAD...@{upstream}' 2>/dev/null)})
        if (( ${#counts} == 2 )); then
            ahead=$counts[1] behind=$counts[2]
            if (( ahead && behind )); then
                state=diverged
            elif (( ahead )); then
                state=ahead
            elif (( behind )); then
                state=behind
            else
                state=current
            fi
        else
            reason="git failed"
        fi
    fi
    if is_git_repo $repo; then
        git_dir=$(git -C $repo rev-parse --absolute-git-dir 2>/dev/null)
        # A clone writes no FETCH_HEAD, but the upstream ref as it then was: a
        # loose ref, or packed-refs
        local upstream=$(git -C $repo rev-parse -q --symbolic-full-name '@{upstream}' 2>/dev/null)
        local file
        for file in FETCH_HEAD ${upstream:+$upstream} packed-refs; do
            [[ -n $git_dir && -f $git_dir/$file ]] || continue
            get_file_mtime $git_dir/$file >/dev/null && fetched=$REPLY
            break
        done
    fi
    reply=($state $ahead $behind "$fetched" "$reason")
    case $state in
        ahead)    REPLY="ahead $ahead" ;;
        behind)   REPLY="behind $behind" ;;
        diverged) REPLY="diverged $ahead $behind" ;;
        *)        REPLY=$state ;;
    esac
    print -r -- $REPLY
    [[ $state == current ]]
}

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
