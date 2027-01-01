#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start ${0:A}

##
# Zsh plugin management functions
# Plugins are git clones in $ZSH_PLUGINS_DATA_DIR/<name>/, outside the repository.
# Versioned files $ZSH_PLUGINS_DIR/<name>.zsh are wrappers, which load and
# configure a clone, or standalone plugins.
# Depends on: compile.zsh (compile_file, needs_compile), print.zsh (output),
#             git.zsh (get_git_update)
##

# Registry of loaded plugins (associative array: name → main file path)
typeset -gA ZPLUGINS_LOADED

## Internal helpers

# Validate a plugin name, so it can never point outside $ZSH_PLUGINS_DATA_DIR
# or $ZSH_PLUGINS_DIR (internal)
# Allowed: letters, digits, ".", "_", "-"; must start with a letter or digit.
# Usage: _plugin_name_ok <name>
# Returns: 0 valid, 2 invalid name or a plugin directory not set
_plugin_name_ok() {
    local var
    for var in ZSH_PLUGINS_DATA_DIR ZSH_PLUGINS_DIR; do
        if [[ -z ${(P)var:-} ]]; then
            printe "$var is not set."
            return 2
        fi
    done
    if [[ ! $1 =~ '^[[:alnum:]][[:alnum:]._-]*$' ]]; then
        printe "Invalid plugin name: '$1'"
        return 2
    fi
}

# Source a file with zfile tracking; tracking is closed also on failure (internal)
# With -t only a syntax error (126) is a failure: the code of a plugin may end
# with any status, e.g. that of "[[ -n $x ]] && y=1"
# Usage: _plugin_source [-t] <file>
# Returns: 0 success, 1 failure
_plugin_source() {
    local -a any_status
    zparseopts -D t=any_status
    local file=$1
    zfile_track_start $file
    source "$file"
    local -i rc=$status
    zfile_track_end $file
    (( ${#any_status} && rc != 126 )) && rc=0
    if (( rc )); then
        printe "Failed to source $file"
        return 1
    fi
}

# Run a function for every installed plugin (internal)
# Usage: _plugin_each <function>
# Returns: 0 all succeeded or no plugins, 1 at least one failed
_plugin_each() {
    local name
    local -a failed=()
    local -a dirs=($ZSH_PLUGINS_DATA_DIR/*(N/:t))
    if (( ! ${#dirs} )); then
        printi "No plugins installed."
        return 0
    fi
    for name in $dirs; do
        $1 "$name" || failed+=("$name")
    done
    (( ${#failed} )) || return 0
    str_plural ${#failed} plugin >/dev/null
    printw "$REPLY failed: ${(j:, :)failed}"
    return 1
}

# Build a git URL from GitHub shorthand or return a full URL unchanged (internal)
# Usage: _plugin_url <repo>
# Output: none; sets REPLY to the URL
_plugin_url() {
    if [[ $1 == (https://*|git@*|ssh://*|file://*) ]]; then
        REPLY=$1
    else
        REPLY="https://github.com/$1.git"
    fi
}

# Check if a plugin is pinned to a tag or a commit (internal)
# Such a clone is on no branch (detached HEAD), so there is nothing to follow
# Usage: _plugin_pinned <plugin_dir>
# Output: none; sets REPLY to the tag, or to the short commit
# Returns: 0 pinned, 1 on a branch or not a git repository
_plugin_pinned() {
    git -C "$1" symbolic-ref -q HEAD &>/dev/null
    # 1 is a detached HEAD, other codes are errors
    (( status == 1 )) || return 1
    REPLY=$(git -C "$1" describe --tags --exact-match HEAD 2>/dev/null) ||
        REPLY=$(git -C "$1" rev-parse --short HEAD 2>/dev/null)
}

## Compilation

# Compile all .zsh files in a plugin directory (recursively)
# Usage: compile_plugin <name>
# Returns: 0 success, 1 failure, 2 invalid usage
compile_plugin() {
    (( ARGC == 1 )) || { _lib_usage "compile_plugin <name>"; return }
    _plugin_name_ok "$1" || return
    local name=$1 file
    local target=$ZSH_PLUGINS_DATA_DIR/$name
    local -i compiled=0 failed=0

    [[ -d $target ]] || { printe "Plugin '$name' not found."; return 1 }

    for file in $target/**/*.zsh(N.); do
        needs_compile "$file" || continue
        if compile_file "$file"; then
            (( compiled++ ))
        else
            (( failed++ ))
        fi
    done

    (( compiled )) && str_plural $compiled file >/dev/null && printd "Compiled $REPLY for plugin '$name'"
    (( failed )) && str_plural $failed file >/dev/null && printw "$REPLY of plugin '$name' failed to compile."
    (( failed == 0 ))
}

# Compile all installed plugins
# Usage: compile_plugins
# Returns: 0 success, 1 at least one plugin failed, 2 invalid usage
compile_plugins() {
    (( ARGC == 0 )) || return 2
    _plugin_each compile_plugin
}

# Remove all .zwc files from a plugin directory
# Usage: clean_plugin <name>
# Returns: 0 success, 1 failure, 2 invalid usage
clean_plugin() {
    (( ARGC == 1 )) || { _lib_usage "clean_plugin <name>"; return }
    _plugin_name_ok "$1" || return
    local name=$1
    local target=$ZSH_PLUGINS_DATA_DIR/$name

    [[ -d $target ]] || { printe "Plugin '$name' not found."; return 1 }

    local -a zwc_files=($target/**/*.zwc(N.))
    (( ${#zwc_files} )) || return 0
    command rm -f -- $zwc_files || return 1
    str_plural ${#zwc_files} "compiled file" >/dev/null
    printd "Cleaned $REPLY from '$name'"
}

# Remove all .zwc files from all plugins
# Usage: clean_plugins
# Returns: 0 success, 1 at least one plugin failed, 2 invalid usage
clean_plugins() {
    (( ARGC == 0 )) || return 2
    _plugin_each clean_plugin
}

## Installation

# Install a plugin from a git repository
# Usage: install_plugin [-b|--branch <tag_or_branch>] <name> <repo>
# Repo can be "user/repo" (GitHub shorthand) or a full URL.
# Example: install_plugin -b v0.7.1 zsh-autosuggestions zsh-users/zsh-autosuggestions
# Returns: 0 success, 1 failure, 2 invalid usage, 127 git not found
install_plugin() {
    local -a branch_opt
    zparseopts -D b:=branch_opt -branch:=branch_opt
    (( ARGC == 2 )) || { _lib_usage "install_plugin [-b <tag>] <name> <repo>"; return }
    _plugin_name_ok "$1" || return
    (( ${+commands[git]} )) || { printe "git is not installed."; return 127 }
    local name=$1 repo=$2
    local target=$ZSH_PLUGINS_DATA_DIR/$name

    if [[ -e $target ]]; then
        printe "Plugin '$name' is already installed at $target"
        return 1
    fi

    _plugin_url "$repo"
    local url=$REPLY
    local -a clone_args=(--depth 1)
    (( ${#branch_opt} )) && clone_args+=(--branch "${branch_opt[-1]}")

    printi "Installing plugin '$name' from $url..."
    [[ -d $ZSH_PLUGINS_DATA_DIR ]] || mkdir -p -- "$ZSH_PLUGINS_DATA_DIR" || return 1
    if ! git clone -q $clone_args -- "$url" "$target"; then
        printe "Failed to clone $url"
        return 1
    fi

    # Compile immediately for faster first load
    compile_plugin "$name"
    prints "Plugin '$name' installed."
}

# Reinstall a plugin (clone again from its origin URL and replace the old clone)
# The old clone is replaced only by a complete new one, so a failure changes nothing.
# A tag or branch selected with install_plugin --branch is kept.
# Usage: reinstall_plugin <name>
# Returns: 0 success, 1 failure, 2 invalid usage
reinstall_plugin() {
    (( ARGC == 1 )) || { _lib_usage "reinstall_plugin <name>"; return }
    _plugin_name_ok "$1" || return
    local name=$1
    local target=$ZSH_PLUGINS_DATA_DIR/$name
    local url
    url=$(git -C "$target" remote get-url origin 2>/dev/null)
    if [[ -z $url ]]; then
        printe "Plugin '$name' not found or has no git origin."
        return 1
    fi
    # Pinned selection: a branch other than the remote default when HEAD is
    # attached; an exact tag only when HEAD is detached (a branch tip may also
    # carry a tag, and pinning it would stop update_plugin from following the branch)
    local ref default_ref
    if ref=$(git -C "$target" symbolic-ref -q --short HEAD 2>/dev/null); then
        default_ref=$(git -C "$target" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null)
        [[ $ref == ${default_ref#origin/} ]] && ref=""
    else
        ref=$(git -C "$target" describe --tags --exact-match HEAD 2>/dev/null)
    fi
    local -a ref_opt=()
    [[ -n $ref ]] && ref_opt=(--branch "$ref")
    # A hidden directory in the same place: skipped by *(/), and a move is a rename
    local staging
    staging=$(mktemp -d "$ZSH_PLUGINS_DATA_DIR/.reinstall.XXXXXX") || return 1
    {
        ( ZSH_PLUGINS_DATA_DIR=$staging; install_plugin $ref_opt "$name" "$url" ) || return 1
        command mv -- "$target" "$staging/.old" || return 1
        if ! command mv -- "$staging/$name" "$target"; then
            command mv -- "$staging/.old" "$target"
            printe "Failed to replace plugin '$name'."
            return 1
        fi
        unset "ZPLUGINS_LOADED[$name]"
    } always {
        # The old clone stays if it could not be moved back
        [[ -d $target ]] && command rm -rf -- "$staging"
    }
}

## Updating

# Update a plugin (git pull, then recompile)
# A plugin pinned to a tag (install_plugin --branch <tag>) stays as it is
# Usage: update_plugin <name>
# Returns: 0 success, 1 failure, 2 invalid usage
update_plugin() {
    (( ARGC == 1 )) || { _lib_usage "update_plugin <name>"; return }
    _plugin_name_ok "$1" || return
    local name=$1
    local target=$ZSH_PLUGINS_DATA_DIR/$name

    if [[ ! -d $target/.git ]]; then
        printe "Plugin '$name' not found or not a git repo."
        return 1
    fi

    if _plugin_pinned "$target"; then
        printi "Plugin '$name' is pinned to $REPLY, not updated."
        return 0
    fi
    printi "Checking plugin '$name'..."
    local old_head=$(git -C "$target" rev-parse HEAD 2>/dev/null)
    if ! git -C "$target" pull -q --ff-only; then
        printe "Failed to update $name"
        return 1
    fi
    [[ $old_head == "$(git -C "$target" rev-parse HEAD 2>/dev/null)" ]] || prints "Plugin '$name' updated."
    clean_plugin "$name"
    compile_plugin "$name"
}

# Update all installed plugins
# Usage: update_plugins
# Returns: 0 success, 1 at least one plugin failed, 2 invalid usage
update_plugins() {
    (( ARGC == 0 )) || return 2
    _plugin_each update_plugin
}

# List plugins that have updates available, or could not be checked
# Each plugin is fetched (no changes to its files), see get_git_update;
# one pinned to a tag has no updates
# Usage: outdated_plugins
# Output: "<name>: <state>" for each such plugin (stdout)
# Sets: reply to "name|state" of each such plugin; state is behind <n>,
#       diverged <ahead> <behind>, or unknown (<reason>)
# Returns: 0 at least one plugin listed, 1 all up to date, 2 invalid usage
outdated_plugins() {
    (( ARGC == 0 )) || return 2
    local dir name state
    local -a found=()
    for dir in $ZSH_PLUGINS_DATA_DIR/*/.git(N:h); do
        name=${dir:t}
        _plugin_pinned $dir && continue
        get_git_update -f $dir >/dev/null
        case ${reply[1]} in
            current|ahead) continue ;;
            unknown)       state="unknown (${reply[5]})" ;;
            *)             state=$REPLY ;;
        esac
        found+=("$name|$state")
        print -r -- "$name: $state"
    done
    reply=($found)
    (( ${#reply} ))
}

## Removal

# Remove a plugin (deletes its directory)
# Usage: remove_plugin <name>
# Returns: 0 success, 1 failure, 2 invalid usage
remove_plugin() {
    (( ARGC == 1 )) || { _lib_usage "remove_plugin <name>"; return }
    _plugin_name_ok "$1" || return
    local name=$1
    local target=$ZSH_PLUGINS_DATA_DIR/$name

    if [[ ! -d $target ]]; then
        printe "Plugin '$name' not found."
        return 1
    fi

    printi "Removing plugin '$name'..."
    if ! command rm -rf -- "$target"; then
        printe "Failed to remove $name"
        return 1
    fi
    unset "ZPLUGINS_LOADED[$name]"
    prints "Plugin '$name' removed."
}

## Loading

# Find the main plugin file
# Usage: find_plugin_file <plugin_dir>
# Output: none; sets REPLY to the main file path (empty if not found)
# Returns: 0 found, 1 not found, 2 invalid usage
find_plugin_file() {
    (( ARGC == 1 )) || return 2
    local dir=$1 name=${1:t}
    # Priority order for main file detection
    local -a candidates=(
        $dir/*.plugin.zsh(N[1])
        $dir/init.zsh(N)
        $dir/$name.zsh(N)
        $dir/${name:l}.zsh(N)
    )
    REPLY=${candidates[1]:-}
    [[ -n $REPLY ]]
}

# Ensure a plugin is installed, auto-installing when allowed (internal)
# Usage: _plugin_ensure <name> [repo]
# Returns: 0 installed, 1 not installed
_plugin_ensure() {
    [[ -d $ZSH_PLUGINS_DATA_DIR/$1 ]] && return 0
    if [[ -n $2 && ${ZSH_PLUGINS_AUTOINSTALL:-0} == 1 ]]; then
        install_plugin "$1" "$2"
        return
    fi
    printe "Plugin '$1' not installed."
    [[ -n $2 ]] && printi "Run: install_plugin $1 $2"
    return 1
}

# Load a plugin by name (used by wrapper files)
# Compiles the plugin only when its main file has no up-to-date .zwc,
# so a normal shell start costs one file test per plugin.
# Usage: load_plugin <name> [repo]
# Returns: 0 success, 1 failure, 2 invalid usage
load_plugin() {
    (( ARGC >= 1 && ARGC <= 2 )) || { _lib_usage "load_plugin <name> [repo]"; return }
    _plugin_name_ok "$1" || return
    local name=$1 repo=$2

    (( ${+ZPLUGINS_LOADED[$name]} )) && return 0
    _plugin_ensure "$name" "$repo" || return 1

    if ! find_plugin_file "$ZSH_PLUGINS_DATA_DIR/$name"; then
        printe "Cannot find main file for plugin '$name'."
        return 1
    fi
    local main_file=$REPLY

    needs_compile "$main_file" && compile_plugin "$name"
    _plugin_source -t "$main_file" || return 1
    ZPLUGINS_LOADED[$name]=$main_file
}

# Load a plugin by name directly (without a wrapper file)
# Usage: load_plugin_directly <name> <repo>
# Returns: 0 success, 1 failure, 2 invalid usage
load_plugin_directly() {
    (( ARGC == 2 )) || { _lib_usage "load_plugin_directly <name> <repo>"; return }
    load_plugin "$1" "$2"
}

# Load a plugin wrapper file ($ZSH_PLUGINS_DIR/<name>.zsh)
# Usage: load_plugin_wrapper <name>
# Returns: 0 success, 1 failure, 2 invalid usage
load_plugin_wrapper() {
    (( ARGC == 1 )) || { _lib_usage "load_plugin_wrapper <name>"; return }
    _plugin_name_ok "$1" || return
    local wrapper_file=$ZSH_PLUGINS_DIR/$1.zsh
    if [[ ! -f $wrapper_file ]]; then
        printe "Wrapper file '$wrapper_file' not found."
        return 1
    fi
    _plugin_source "$wrapper_file"
}

# Source a standalone plugin file ($ZSH_PLUGINS_DIR/<name>.zsh) and register it
# Usage: source_plugin <name>
# Returns: 0 success, 1 failure, 2 invalid usage
source_plugin() {
    (( ARGC == 1 )) || { _lib_usage "source_plugin <name>"; return }
    _plugin_name_ok "$1" || return
    local file=$ZSH_PLUGINS_DIR/$1.zsh
    if [[ ! -f $file ]]; then
        printe "Plugin file '$file' not found."
        return 1
    fi
    _plugin_source "$file" || return 1
    register_plugin "$1" "$file"
}

## Status

# Register a standalone plugin (single file, no repo)
# Without a path, the file that called register_plugin is recorded.
# Usage: register_plugin <name> [file]
# Returns: 0 success, 2 invalid usage
register_plugin() {
    (( ARGC >= 1 && ARGC <= 2 )) || { _lib_usage "register_plugin <name> [file]"; return }
    ZPLUGINS_LOADED[$1]=${2:-${funcfiletrace[1]%:*}}
}

# Check if a plugin is loaded
# Usage: is_plugin_loaded <name>
# Returns: 0 true, 1 false, 2 invalid usage
is_plugin_loaded() {
    (( ARGC == 1 )) || return 2
    (( ${+ZPLUGINS_LOADED[$1]} ))
}

# Check if a plugin is installed (its directory exists)
# Usage: is_plugin_installed <name>
# Returns: 0 true, 1 false, 2 invalid usage
is_plugin_installed() {
    (( ARGC == 1 )) || return 2
    _plugin_name_ok "$1" 2>/dev/null || return 1
    [[ -d $ZSH_PLUGINS_DATA_DIR/$1 ]]
}

# List all plugins (installed repositories and loaded standalone files)
# Usage: list_plugins
# Output: table of plugins (stdout)
# Returns: 0 success, 2 invalid usage
list_plugins() {
    (( ARGC == 0 )) || return 2
    local name kind state
    local -A plugin_kinds

    for name in $ZSH_PLUGINS_DATA_DIR/*(N/:t); do
        plugin_kinds[$name]=repo
    done
    # Standalone plugins are known only from the registry
    for name in ${(k)ZPLUGINS_LOADED}; do
        [[ -d $ZSH_PLUGINS_DATA_DIR/$name ]] || plugin_kinds[$name]=file
    done

    if (( ! ${#plugin_kinds} )); then
        printi "No plugins found."
        return 0
    fi

    print "Plugins:"
    for name in ${(ko)plugin_kinds}; do
        kind=$plugin_kinds[$name]
        if is_plugin_loaded "$name"; then
            state=loaded
        else
            state="not loaded"
        fi
        printf '  %-20s [%s] (%s)\n' "$name" "$kind" "$state"
    done
}

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
