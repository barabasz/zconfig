#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start ${0:A}

##
# Collatz-Weyl Generator (CWG)
# A fast and simple pseudo-random number generator (PRNG) based on the
# Collatz conjecture and Weyl sequences: CWG64 by Tomasz R. Działa
# (https://arxiv.org/abs/2312.17043). Not cryptographically secure.
# Depends on: zsh/datetime (EPOCHREALTIME) and zsh/system (sysparams), for seeding
##

## State

# Module version (plain global, so re-sourcing the file does not fail)
typeset -g _CWG_VERSION="2.0.0"

# Generator state (global integers); keep the current state when re-sourced
(( ${+_cwg_x} )) || typeset -gi _cwg_x=0  # Collatz state (seed)
(( ${+_cwg_a} )) || typeset -gi _cwg_a=0  # Sum of the Collatz states
(( ${+_cwg_w} )) || typeset -gi _cwg_w=0  # Weyl state

# Process that the automatic seed was made for: 0 none yet, -1 a seed given by the user
(( ${+_cwg_pid} )) || typeset -gi _cwg_pid=0

# Magic constant (golden ratio for 64-bit): 0x9E3779B97F4A7C15
typeset -gi _cwg_inc=-7046029254386353131

## Functions

# Advance the generator by one step (internal)
# zsh shifts are arithmetic, so the masks clear the copies of the sign bit
# Usage: _cwg_step
_cwg_step() {
    _cwg_a=$(( _cwg_a + _cwg_x ))
    _cwg_w=$(( _cwg_w + _cwg_inc ))
    _cwg_x=$(( (((_cwg_x >> 1) & 0x7FFFFFFFFFFFFFFF) * (_cwg_a | 1)) ^ _cwg_w ))
}

# Initialize the generator with a seed
# The same seed always gives the same numbers, also in subshells. Without a seed
# the numbers differ in every shell and subshell.
# Usage: cwg_seed [seed]   (default: from the clock and the process id)
# Returns: 0 success, 2 invalid usage
cwg_seed() {
    (( ARGC <= 1 )) || return 2
    if (( ARGC )); then
        [[ $1 == (-|)<-> ]] || return 2
        _cwg_x=$1
        _cwg_pid=-1
    else
        # Microseconds take 51 bits, so the process id goes above most of them
        _cwg_pid=${sysparams[pid]:-$$}
        _cwg_x=$(( ${EPOCHREALTIME/.*/} * 1000000 + 10#${${EPOCHREALTIME#*.}[1,6]} ))
        _cwg_x=$(( _cwg_x ^ (_cwg_pid << 40) ))
    fi
    _cwg_a=0
    _cwg_w=0
    # Close seeds give unrelated numbers only after some steps
    repeat 48 _cwg_step
}

# Get the next raw pseudo-random number
# Optimized for speed: no output and no subshell needed.
# Usage: cwg_next
# Output: none; sets REPLY to a non-negative 63-bit integer
# Returns: 0 success, 2 invalid usage
cwg_next() {
    (( ARGC == 0 )) || return 2
    # A subshell inherits the state and would repeat the numbers of its parent
    (( _cwg_pid == -1 || _cwg_pid == ${sysparams[pid]:-$$} )) || cwg_seed
    _cwg_step
    # Mask to a positive 64-bit integer
    # (an assignment inside (( )) would create REPLY as an integer)
    REPLY=$(( (((_cwg_a >> 48) & 0xFFFF) ^ _cwg_x) & 0x7FFFFFFFFFFFFFFF ))
    return 0
}

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
