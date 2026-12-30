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
# Every seed gives different numbers, also 0, and none is half of the one before
local seed
local -i i halves=0
for seed in 0 1 42 -5; do
    numbers=(${=$(_numbers $seed)})
    assert_eq "${#${(@u)numbers}}" 5 "different numbers with the seed $seed"
    for (( i = 2; i <= 5; i++ )); do
        (( numbers[i] == numbers[i-1] / 2 )) && (( halves++ ))
    done
done
assert_eq "$halves" 0 "no number is half of the one before"
# Without a seed, neither a new shell nor a subshell repeats the numbers; a given
# seed is kept in subshells
_first() { zsh -fc "source ${(q)REPO_DIR}/tests/run.zsh --lib-only; cwg_next; print \$REPLY" }
assert_fail test "$(_first)" = "$(_first)"
cwg_seed
assert_fail test "$(cwg_next; print $REPLY)" = "$(cwg_next; print $REPLY)"
cwg_seed 42
assert_eq "$(cwg_next; print $REPLY)" "$(cwg_next; print $REPLY)" "a given seed in subshells"
cwg_seed
unfunction _first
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
