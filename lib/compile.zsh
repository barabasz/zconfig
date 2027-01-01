#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start ${0:A}

##
# Zsh file compilation functions
# Compiles .zsh files to .zwc bytecode for faster loading.
# zsh always loads the newest of file and file.zwc, so a stale .zwc is never used.
# Depends on: print.zsh (output), strings.zsh (str_plural), zsh/stat (zstat)
##

## Low-level functions

# Check if a file needs (re)compilation
# Usage: needs_compile <file>
# Returns: 0 needs compile, 1 up to date, 2 invalid usage
needs_compile() {
    (( ARGC == 1 )) || return 2
    # zsh's -nt is false when the second file is missing, so test existence first
    [[ ! -f $1.zwc || $1 -nt $1.zwc ]]
}

# Compile a single zsh file
# Usage: compile_file <file>
# Returns: 0 success, 1 failure, 2 invalid usage
compile_file() {
    (( ARGC == 1 )) || return 2
    [[ -f $1 ]] || return 1

    # Disable aliases for this scope (global alias G='| grep' breaks files containing 'G')
    # LC_ALL=C prevents locale-related parsing issues
    setopt localoptions noaliases
    if (( ZSH_DEBUG )); then
        LC_ALL=C zcompile "$1"
    else
        LC_ALL=C zcompile "$1" 2>/dev/null
    fi
}

## Directory-level functions

# Compile all .zsh files in a directory
# Usage: compile_dir <dir> [quiet]   (quiet: 1 suppresses output)
# Sets: REPLY to the number of files compiled
# Returns: 0 success, 1 at least one file failed or directory missing, 2 invalid usage
compile_dir() {
    (( ARGC >= 1 && ARGC <= 2 )) || { _lib_usage "compile_dir <dir> [quiet]"; return }
    local dir=$1 file
    local -i quiet=${2:-0} compiled=0 failed=0
    local -a failed_files=()
    REPLY=0

    if [[ ! -d $dir ]]; then
        (( ZSH_DEBUG )) && printe "compile_dir: directory not found: ${c}$dir${x}"
        return 1
    fi

    for file in $dir/*.zsh(N.); do
        needs_compile "$file" || continue
        if compile_file "$file"; then
            (( compiled++ ))
            (( ZSH_DEBUG && ! quiet )) && printd "Compiled: ${file:t}"
        else
            (( failed++ ))
            failed_files+=("${file:t}")
            (( ZSH_DEBUG )) && printe "Failed to compile: ${c}${file:t}${x}"
        fi
    done

    if (( ! quiet )); then
        (( compiled )) && str_plural $compiled file >/dev/null && printd "Compiled $REPLY in ${dir:t}"
        (( failed )) && str_plural $failed file >/dev/null &&
            printw "$REPLY failed to compile in ${dir:t}: ${failed_files[*]}"
    elif (( failed && ZSH_DEBUG )); then
        # Even in quiet mode, show failures when debugging
        str_plural $failed file >/dev/null
        printw "$REPLY failed in ${c}${dir:t}${x}: ${failed_files[*]}"
    fi
    REPLY=$compiled
    (( failed == 0 ))
}

# Compile all autoload functions of a directory into one digest file (<dir>.zwc)
# zsh uses <dir>.zwc automatically for functions autoloaded from <dir>,
# unless a function file is newer than the digest. A removed function would still
# be loaded from it, so a change of the directory itself rebuilds it too.
# Usage: compile_functions_dir <dir> [quiet]   (quiet: 1 suppresses output)
# Sets: REPLY to 1 when the digest was compiled, 0 otherwise
# Returns: 0 success or up to date, 1 failure, 2 invalid usage
compile_functions_dir() {
    (( ARGC >= 1 && ARGC <= 2 )) || { _lib_usage "compile_functions_dir <dir> [quiet]"; return }
    local dir=${1%/} file
    local -i quiet=${2:-0}
    REPLY=0
    [[ -d $dir ]] || return 1
    # Same selection as the autoload in .zshrc: not hidden, not private (_*)
    local -a files=($dir/[^_.]*(N.))
    files=(${files:#*.zwc})
    (( ${#files} )) || return 0
    local digest=$dir.zwc
    local -i stale=0
    # A directory changes when a file in it is added or removed
    if [[ ! -f $digest || $dir -nt $digest ]]; then
        stale=1
    else
        for file in $files; do
            [[ $file -nt $digest ]] && { stale=1; break }
        done
    fi
    (( stale )) || return 0
    setopt localoptions noaliases
    # -U: no alias expansion, -z: zsh-style autoload
    LC_ALL=C zcompile -Uz "$digest" $files 2>/dev/null || {
        (( ZSH_DEBUG )) && printe "Failed to compile functions digest: ${c}$digest${x}"
        return 1
    }
    (( ZSH_DEBUG && ! quiet )) && str_plural ${#files} function >/dev/null && printd "Compiled $REPLY into ${digest:t}"
    REPLY=1
    return 0
}

# Remove all .zwc files from a directory
# Usage: clean_dir <dir>
# Returns: 0 success (also when nothing to remove), 1 failure, 2 invalid usage
clean_dir() {
    (( ARGC == 1 )) || { _lib_usage "clean_dir <dir>"; return }
    local dir=$1
    if [[ ! -d $dir ]]; then
        printe "clean_dir: directory not found: $dir"
        return 1
    fi
    # D: include hidden files such as .zshrc.zwc
    local -a zwc_files=($dir/*.zwc(N.D))
    (( ${#zwc_files} )) || return 0
    command rm -f -- $zwc_files || return 1
    str_plural ${#zwc_files} "compiled file" >/dev/null
    printd "Cleaned $REPLY from ${dir:t}"
}

## Config-level functions

# Compile all of zconfig: lib/, inc/, apps/, startup files and
# the functions/ digest
# Usage: compile_zsh_config [-q|--quiet]   (quiet is meant for shell startup)
# Returns: 0 success, 1 at least one part failed
compile_zsh_config() {
    local -a quiet_opt
    zparseopts -D q=quiet_opt -quiet=quiet_opt
    local -i quiet=${#quiet_opt} compiled=0
    local -a failed_parts=()
    local dir file REPLY

    (( quiet )) || printi "Compiling zconfig..."

    for dir in $ZSH_LIB_DIR $ZSH_INC_DIR $ZSH_APPS_DIR; do
        compile_dir "$dir" $quiet || failed_parts+=(${dir:t})
        (( compiled += REPLY ))
    done

    # Startup files (zsh loads e.g. .zshrc.zwc automatically when it is newer)
    for file in $ZDOTDIR/.z(shenv|profile|shrc|login|logout)(N.); do
        needs_compile "$file" || continue
        compile_file "$file" && (( ++compiled )) || failed_parts+=(${file:t})
    done

    compile_functions_dir "$ZSH_FUNCS_DIR" $quiet || failed_parts+=(functions)
    (( compiled += REPLY ))

    if (( ! ${#failed_parts} )); then
        (( quiet )) && return 0
        if (( compiled )); then
            str_plural $compiled file >/dev/null
            prints "zconfig compiled: $REPLY."
        else
            prints "zconfig is already compiled."
        fi
        return 0
    fi
    printw "Failed to compile: ${failed_parts[*]}"
    return 1
}

# Remove the compiled files of zconfig (.zwc)
# Usage: clean_zsh_config
# Returns: 0 success, 1 at least one part failed, 2 invalid usage
clean_zsh_config() {
    (( ARGC == 0 )) || return 2
    local -i failed=0
    local dir
    printi "Removing the compiled files of zconfig..."
    for dir in $ZSH_LIB_DIR $ZSH_INC_DIR $ZSH_APPS_DIR $ZDOTDIR; do
        clean_dir "$dir" || (( failed++ ))
    done
    command rm -f -- $ZSH_FUNCS_DIR.zwc(N) || (( failed++ ))
    if (( failed )); then
        printw "Some compiled files could not be removed."
        return 1
    fi
    prints "Compiled files removed."
}

## Cached init scripts

# Generate, compile, and source a cached shell init script (e.g. fzf, oh-my-posh, zoxide)
# Rebuilds when missing, when a resolved dependency path changes (e.g. Homebrew upgrade
# swapping a symlink to an older-built binary), or when any dependency file is newer.
# If a rebuild fails and a previous cache exists, the previous cache is still sourced.
# Usage: source_cached_init <cache_file> <dep_file>... -- <command> [args...]
# Example: source_cached_init "$ZSH_CACHE_DIR/zoxide_init.zsh" "${commands[zoxide]}" -- zoxide init zsh
# Returns: 0 success (including fallback to previous cache), 1 failed with no cache, 2 invalid usage
source_cached_init() {
    (( ARGC >= 4 )) || { _lib_usage "source_cached_init <cache_file> <dep>... -- <cmd> [args...]"; return }
    local _sci_cache=$1
    shift
    local -a _sci_deps=()
    while (( ARGC )) && [[ $1 != -- ]]; do
        _sci_deps+=("$1")
        shift
    done
    (( ARGC >= 2 )) && [[ $1 == -- ]] || { _lib_usage "source_cached_init <cache_file> <dep>... -- <cmd> [args...]"; return }
    shift

    local _sci_dir=${_sci_cache:h}
    [[ -d $_sci_dir ]] || mkdir -p "$_sci_dir" || return 1

    # Fingerprint resolved paths so symlink swaps (e.g. Homebrew Cellar versions) invalidate the cache
    local -a _sci_resolved=(${_sci_deps:A})
    local _sci_header="# zconfig-cache: ${(j:|:)_sci_resolved}"

    local -i _sci_rebuild=0
    local _sci_dep _sci_first=""
    if [[ ! -s $_sci_cache ]]; then
        _sci_rebuild=1
    else
        IFS= read -r _sci_first < "$_sci_cache"
        if [[ $_sci_first != $_sci_header ]]; then
            _sci_rebuild=1
        else
            for _sci_dep in $_sci_deps; do
                if [[ -f $_sci_dep && $_sci_dep -nt $_sci_cache ]]; then
                    _sci_rebuild=1
                    break
                fi
            done
        fi
    fi

    if (( _sci_rebuild )); then
        local _sci_out
        if _sci_out=$("$@") && [[ -n $_sci_out ]]; then
            local _sci_tmp="${_sci_cache}.tmp.$$"
            if print -r -- "$_sci_header" >| "$_sci_tmp" && print -r -- "$_sci_out" >> "$_sci_tmp"; then
                if command mv -f -- "$_sci_tmp" "$_sci_cache"; then
                    compile_file "$_sci_cache"
                else
                    command rm -f -- "$_sci_tmp"
                fi
            else
                command rm -f -- "$_sci_tmp"
            fi
        fi
        [[ -s $_sci_cache ]] || return 1
    elif needs_compile "$_sci_cache"; then
        compile_file "$_sci_cache"
    fi

    source "$_sci_cache"
}

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
