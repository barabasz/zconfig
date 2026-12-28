# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for lib/cwg.zsh, the pseudo-random number generator, and for getrandom

# Usage: _numbers <seed>   The first five numbers
_numbers() {
    local -a numbers=()
    cwg_seed $1
    repeat 5; do
        cwg_next
        numbers+=($REPLY)
    done
    print -r -- $numbers
}
assert_eq "$(_numbers 42)" "$(_numbers 42)" "the same seed gives the same numbers"
assert_fail test "$(_numbers 42)" = "$(_numbers 43)"
local -a numbers=(${=$(_numbers 7)})
assert_eq "${#numbers}" 5 "five numbers"
numbers=(${numbers:#<->})
assert_eq "$numbers" "" "numbers are not negative"
assert_ok cwg_seed
assert_rc 2 cwg_seed x
# REPLY stays a scalar, or a later text in it would become 0
assert_eq "$(unset REPLY; cwg_next; REPLY=text; print -r -- $REPLY)" text "cwg_next keeps REPLY a scalar"

## getrandom stays within its range, with both ends
fpath=($REPO_DIR/functions $fpath)
autoload -Uz getrandom
local -A seen=()
repeat 60; do
    getrandom 3 5 > /dev/null
    seen[$(getrandom 3 5)]=1
    cwg_next
done
assert_eq "${(ok)seen}" "3 4 5" "getrandom <min> <max>"
assert_ok eval '(( $(getrandom 10) <= 10 ))'
assert_fail getrandom 5 3
assert_ok eval '[[ $(getrandom) == <-> ]]'
unfunction _numbers
