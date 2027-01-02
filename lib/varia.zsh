#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start ${0:A}

##
# Miscellaneous helper functions and metaprogramming utilities
# Depends on: print.zsh (printe, printi, prints, yesno), inc/colors.zsh,
#             zsh/datetime, zsh/system, zsh/zselect (race_first, run_timeout)
##

## Debugging and loading

# Check if debug mode is enabled (ZSH_DEBUG=1)
# Usage: is_debug
# Returns: 0 true, 1 false, 2 invalid usage
is_debug() {
    (( ARGC == 0 )) || return 2
    (( ${ZSH_DEBUG:-0} == 1 ))
}

# Source all .zsh files in a directory (alphabetical order)
# A missing directory is not an error. With -t, each file is tracked by
# zfile_track_start/end, for files without their own tracking calls ($ZCONFDIR),
# and fails only with a syntax error (126): these files may end with any status,
# e.g. that of "[[ -f x ]] && source x".
# Usage: source_zsh_dir [-t] <dir>
# Returns: 0 success, 1 any file failed to source, 2 invalid usage
source_zsh_dir() {
    local -a track_opt
    zparseopts -D t=track_opt
    (( ARGC == 1 )) || return 2
    local f
    local -i failed=0 track=${#track_opt} rc
    # -. : regular files, following symlinks (symlinked configs are sourced too)
    for f in $1/*.zsh(N-.); do
        (( track )) && zfile_track_start $f
        source "$f"
        rc=$status
        if (( track )); then
            zfile_track_end $f $rc
            (( rc == 126 )) || rc=0
        fi
        (( rc == 0 )) || (( failed++ ))
    done
    (( failed == 0 ))
}

# Autoload the functions of a directory: every file not starting with _ or .
# The directory goes first in fpath, or with -a right after another directory,
# so that a function of the same name there wins. A missing directory is skipped.
# Usage: autoload_dir [-a <dir_before>] <dir>
# Returns: 0 success, 2 invalid usage
autoload_dir() {
    local -a after_opt
    zparseopts -D a:=after_opt
    (( ARGC == 1 )) || return 2
    local dir=$1 name
    local -i i
    [[ -d $dir ]] || return 0
    fpath=(${fpath:#$dir})
    if (( ${#after_opt} )) && (( i = ${fpath[(Ie)${after_opt[-1]}]} )); then
        fpath[i+1,i]=($dir)
    else
        fpath=($dir $fpath)
    fi
    for name in $dir/[^_.]*(N-.:t); do
        [[ $name == *.zwc ]] || autoload -Uz $name
    done
}

# Concatenate all .zsh files in a directory into a single file
# Full-line comments and empty lines are removed, except inside here-documents
# Usage: concatenate_zsh_dir <dir> <output_file>
# Sets: REPLY to number of files concatenated
# Returns: 0 success, 1 failure, 2 invalid usage
concatenate_zsh_dir() {
    (( ARGC == 2 )) || { _lib_usage "concatenate_zsh_dir <directory> <output_file>"; return }

    local dir="${1:A}"
    local output_file="${2:A}"
    local output_dir="${output_file:h}"

    [[ -d "$dir" ]] || { printe "Directory ${c}${dir}${x} does not exist."; return 1 }
    [[ -w "$output_dir" ]] || { printe "Cannot write to ${c}${output_dir}${x}."; return 1 }

    # .zsh files, excluding _prefixed ones
    local -a files=("$dir"/[^_]*.zsh(N-.))
    if (( ${#files} == 0 )); then
        printw "No .zsh files found in ${c}${dir}${x}."
        return 1
    fi

    setopt localoptions extendedglob
    local -a out=('#!/bin/zsh' '')
    local -i count=0
    local f line heredoc_end=""
    for f in $files; do
        out+=('#' "# File: ${f:t}" '#' '')
        for line in "${(@f)$(<$f)}"; do
            if [[ -n $heredoc_end ]]; then
                # Inside a here-document: keep everything verbatim
                out+=("$line")
                [[ ${line##[[:space:]]#} == $heredoc_end ]] && heredoc_end=""
                continue
            fi
            # Skip empty lines and full-line comments
            [[ $line == [[:space:]]# || $line == [[:space:]]#\#* ]] && continue
            out+=("$line")
            # Detect start of a here-document (<<WORD, <<-WORD, <<'WORD', <<"WORD"),
            # but not a here-string (<<<)
            if [[ $line =~ '(^|[^<])<<-?[[:space:]]*["'\'']?([A-Za-z_][A-Za-z0-9_]*)' ]]; then
                heredoc_end=$match[2]
            fi
        done
        out+=('')
        (( count++ ))
    done
    # Quoted, so empty lines (kept inside here-documents) are not dropped
    print -rl -- "${out[@]}" >| "$output_file" || return 1

    REPLY=$count
    printi "Concatenated ${y}${count}${x} files into ${c}${output_file}${x}."
}

## Timing

# Measure execution time of a command (command output is discarded)
# Usage: etime [-v|--verbose] <command> [args...]
# Output: time in ms (stdout); also sets REPLY to the number of ms
# Returns: exit code of the command, 2 invalid usage
etime() {
    local -a verbose
    # No -E: parsing stops at the command, so its own options are kept
    zparseopts -D v=verbose -verbose=verbose
    (( ARGC >= 1 )) || { _lib_usage "etime [-v] <command> [args...]"; return }

    local -F start=$EPOCHREALTIME
    "$@" >/dev/null 2>&1
    local -i exit_code=$status

    LC_ALL=C printf -v REPLY "%.2f" $(( (EPOCHREALTIME - start) * 1000 ))
    if (( ${#verbose} )); then
        printi "Command $y'$c$*$y'$x executed in $y$REPLY$x ms."
    else
        print -r -- "$REPLY ms"
    fi
    return $exit_code
}

# Run a command N times and report average, minimum and maximum time
# Usage: bench <count> <command> [args...]
# Output: summary line (stdout); also sets reply=(avg min max) in ms
# Returns: 0 success, 1 command failed at least once, 2 invalid usage
bench() {
    (( ARGC >= 2 )) && [[ $1 == <1-> ]] || { _lib_usage "bench <count> <command> [args...]"; return }
    local -i count=$1 i failed=0
    shift
    local -F start elapsed total=0 min=-1 max=0

    for (( i = 1; i <= count; i++ )); do
        start=$EPOCHREALTIME
        "$@" >/dev/null 2>&1 || (( failed++ ))
        (( elapsed = (EPOCHREALTIME - start) * 1000 ))
        (( total += elapsed ))
        (( min < 0 || elapsed < min )) && min=$elapsed
        (( elapsed > max )) && max=$elapsed
    done

    local avg_s min_s max_s
    LC_ALL=C printf -v avg_s "%.2f" $(( total / count ))
    LC_ALL=C printf -v min_s "%.2f" $min
    LC_ALL=C printf -v max_s "%.2f" $max
    reply=($avg_s $min_s $max_s)
    print -r -- "${count} runs: avg ${avg_s} ms, min ${min_s} ms, max ${max_s} ms"
    (( failed == 0 ))
}

# Retry a command until it succeeds
# Usage: retry <attempts> [delay_seconds] -- <command> [args...]
#        retry <attempts> <command> [args...]
# Returns: exit code of the last attempt, 2 invalid usage
retry() {
    (( ARGC >= 2 )) && [[ $1 == <1-> ]] || { _lib_usage "retry <attempts> [delay] -- <command> [args...]"; return }
    local -i attempts=$1 i
    local delay=1
    shift
    if [[ $1 == (<->|<->.<->) && $2 == -- ]]; then
        delay=$1
        shift 2
    elif [[ $1 == -- ]]; then
        shift
    fi
    (( ARGC >= 1 )) || return 2

    local -i rc=0
    for (( i = 1; i <= attempts; i++ )); do
        "$@" && return 0
        rc=$status
        (( i < attempts )) && sleep $delay
    done
    return $rc
}

# Run a command with a time limit, killing it when the limit is reached
# It gets TERM first, and KILL if it is still running half a second later.
# Pure zsh, because timeout(1) is missing on older macOS: the command runs in
# the background and the shell polls it with zselect. Its output goes wherever
# the caller redirects it. Use an external command: for a shell function the
# background job is a subshell, and only that subshell is killed.
# Usage: run_timeout <seconds> <command> [args...]
# Example: out=$(run_timeout 5 openssl s_client -connect example.com:443 </dev/null)
# Returns: exit code of the command, 124 timed out (as timeout(1)), 2 invalid usage
run_timeout() {
    setopt localoptions nomonitor nonotify
    (( ARGC >= 2 )) || { _lib_usage "run_timeout <seconds> <command> [args...]"; return }
    local limit=$1
    [[ $limit == (<->|<->.<->|.<->) ]] && (( limit > 0 )) || return 2
    shift
    "$@" &
    local -i pid=$!
    local -F deadline=$(( EPOCHREALTIME + limit ))
    while kill -0 $pid 2>/dev/null; do
        if (( EPOCHREALTIME >= deadline )); then
            kill $pid 2>/dev/null
            (( deadline = EPOCHREALTIME + 0.5 ))
            while kill -0 $pid 2>/dev/null && (( EPOCHREALTIME < deadline )); do
                zselect -t 5
            done
            kill -KILL $pid 2>/dev/null
            wait $pid 2>/dev/null
            return 124
        fi
        zselect -t 5
    done
    wait $pid
}

## Parallel execution

# Run commands in parallel and return the first accepted output line
# Each command runs in its own process substitution, which prints its PID and
# then execs the command, so the PID is the command itself and can be killed
# directly; zselect waits on all outputs at once. The remaining commands are
# killed as soon as one line is accepted, so the total time is that of the
# fastest command, bounded by the timeout. Commands are split with (z), not
# eval, so they must be external commands, not functions or shell code.
# The filter function gets each line, returns 0 to accept it and sets REPLY
# to the value to return; without a filter every non-empty line is accepted.
# Usage: race_first [-t seconds] [-f filter] <label|command> [label|command...]
# Example: race_first -t 2 "a|curl -fsS https://a.example" "b|dig +short b.example"
# Output: accepted value (stdout); also sets REPLY, and reply=(value label)
# Returns: 0 success, 1 nothing accepted within the timeout, 2 invalid usage
race_first() {
    local -A o
    zparseopts -D -A o t: f: || return 2
    (( ARGC >= 1 )) || { _lib_usage "race_first [-t seconds] [-f filter] <label|command>..."; return }
    local timeout=${o[-t]:-${ZSH_NET_TIMEOUT:-2}} filter=${o[-f]:-}
    [[ $timeout == (<->|<->.<->|.<->) ]] && (( timeout > 0 )) || return 2
    [[ -z $filter ]] || (( ${+functions[$filter]} )) || return 2

    local -A pids labels
    local entry fd line value=""
    for entry; do
        exec {fd}< <(print -r -- $sysparams[pid]; exec ${(Q)${(z)entry#*|}} 2>/dev/null)
        read -r -u $fd line
        pids[$fd]=$line
        labels[$fd]=${entry%%|*}
    done

    local -F deadline=$(( EPOCHREALTIME + timeout )) left
    local -A ready
    local -i eof
    local winner=""
    while (( ${#pids} )) && [[ -z $winner ]]; do
        (( left = deadline - EPOCHREALTIME ))
        (( left > 0.01 )) || break
        ready=()
        zselect -t $(( int(left * 100) )) -A ready -r ${(k)pids} || break
        for fd in ${(k)ready}; do
            # read fails at EOF, but a last line without a newline is still set
            line=""
            read -r -t $left -u $fd line && eof=0 || eof=1
            if [[ -n $line ]]; then
                if [[ -z $filter ]]; then
                    value=$line
                    winner=$labels[$fd]
                elif $filter "$line"; then
                    value=$REPLY
                    winner=$labels[$fd]
                fi
            fi
            if (( eof )); then
                exec {fd}<&-
                unset "pids[$fd]"
            fi
            [[ -n $winner ]] && break
        done
    done

    # Cancel everything still running, including a winner that has not exited
    for fd in ${(k)pids}; do
        kill $pids[$fd] 2>/dev/null
        exec {fd}<&-
    done

    REPLY=$value
    reply=()
    [[ -n $winner ]] || return 1
    reply=($value $winner)
    print -r -- $value
}

## Command detection

# Check if command(s) are installed/available
# Usage: is_installed <command> [command...]
# Returns: 0 all commands exist, 1 otherwise, 2 invalid usage
is_installed() {
    (( ARGC >= 1 )) || return 2
    # Fast path for single argument
    if (( ARGC == 1 )); then
        (( ${+commands[$1]} ))
        return
    fi
    local cmd
    for cmd in $argv; do
        (( ${+commands[$cmd]} )) || return 1
    done
    return 0
}

# Fast command type detector (no subshell, uses zsh/parameter hashes)
# Usage: utype <command>
# Output: file | alias | function | builtin | keyword | notfound (stdout); also sets REPLY
# Returns: 0 found, 1 not found, 2 invalid usage
utype() {
    (( ARGC == 1 )) || return 2
    # Same precedence as command lookup: alias, keyword, function, builtin, file
    if (( ${+aliases[$1]} || ${+galiases[$1]} )); then
        REPLY=alias
    elif (( ${reswords[(Ie)$1]} )); then
        REPLY=keyword
    elif (( ${+functions[$1]} )); then
        REPLY=function
    elif (( ${+builtins[$1]} )); then
        REPLY=builtin
    elif (( ${+commands[$1]} )) || [[ $1 == */* && -x $1 && ! -d $1 ]]; then
        REPLY=file
    else
        REPLY=notfound
        print -r -- "$REPLY"
        return 1
    fi
    print -r -- "$REPLY"
}

## Files and prompts

# Create a backup of a file with timestamp (file.ext -> file.ext.YYYYmmdd_HHMMSS)
# Usage: backup_file <file>
# Sets: REPLY to the backup path
# Returns: 0 success, 1 failure, 2 invalid usage, 127 file not found
backup_file() {
    (( ARGC == 1 )) || return 2
    [[ -f "$1" ]] || { printe "File not found: '$1'"; return 127 }
    local ts
    strftime -s ts "%Y%m%d_%H%M%S" $EPOCHSECONDS

    if cp -a -- "$1" "${1}.${ts}"; then
        REPLY="${1}.${ts}"
        prints "Backup created: $REPLY"
        return 0
    fi
    printe "Failed to create backup of '$1'"
    return 1
}

# Ask for confirmation (y/N, default No)
# Usage: confirm [question]   (default question: "Are you sure?")
# Example: confirm "Delete file?" && rm file
# Returns: 0 yes, 1 no, 2 invalid usage
confirm() {
    (( ARGC <= 1 )) || return 2
    yesno "${1:-Are you sure?}"
}

# Show arguments info (for debugging/learning)
# Usage: argsinfo <arg> [arg...]
# Returns: 0 success, 2 no arguments
argsinfo() {
    (( ARGC >= 1 )) || { printe "No arguments provided."; return 2 }

    printc "Number of arguments: ${y}${ARGC}${x}"
    print "List of arguments:"

    local -i i=0
    local arg
    for arg in "$@"; do
        printc -r -- "${y}#$(( ++i ))${x}: $arg"
    done
}

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
