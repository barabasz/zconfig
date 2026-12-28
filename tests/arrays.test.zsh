# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for lib/arrays.zsh

local -a arr=(b a c a)

## queries
assert_ok array_contains arr a
assert_fail array_contains arr z
assert_eq "$(array_count arr a)" 2 "array_count"
assert_eq "$(array_length arr)" 4 "array_length"
assert_eq "$(array_first arr)" b "array_first"
assert_eq "$(array_last arr)" a "array_last"

## numeric sort and min/max
local -a nums=(10 9 100 -3) sorted
array_sort -n nums sorted
assert_eq "${sorted[*]}" "-3 9 10 100" "array_sort -n"
array_sort nums sorted
assert_eq "${sorted[*]}" "-3 10 100 9" "array_sort lexicographic"
assert_eq "$(array_min nums)" -3 "array_min"
assert_eq "$(array_max nums)" 100 "array_max"

## modification without eval; caller arrays named like internals are safe
local -a src=(1 2 3)
array_push src 4
assert_eq "${src[*]}" "1 2 3 4" "array_push on 'src'"
array_unshift src 0
assert_eq "${src[*]}" "0 1 2 3 4" "array_unshift"
array_pop src >/dev/null
assert_eq "$REPLY" 4 "array_pop REPLY"
array_insert_at src 2 x
assert_eq "${src[*]}" "0 x 1 2 3" "array_insert_at"
array_remove_at src 2
assert_eq "${src[*]}" "0 1 2 3" "array_remove_at"

## invalid usage returns 2; bad names are rejected
assert_rc 2 array_unshift
assert_rc 2 array_push 'x;rm -rf /' 1
assert_rc 2 array_push '1abc' 1

## set operations
local -a a1=(1 2 3) a2=(2 3 4) res
array_intersect a1 a2 res
assert_eq "${res[*]}" "2 3" "intersect"
array_diff a1 a2 res
assert_eq "${res[*]}" "1" "diff"
array_zip a1 a2 res
assert_eq "${res[*]}" "1 2 2 3 3 4" "zip"

## elements are literal: empty, with spaces, and with pattern characters
src=(b "" 'x y' b '*' 'a[1]')
assert_out 1 array_count src '*'
assert_out 1 array_count src 'a[1]'
assert_out 3 array_index_of src 'x y'
assert_out 5 array_index_of src '*'
assert_out -1 array_index_of src zz
assert_fail array_index_of src zz
array_remove src '*'
array_remove src 'a[1]'
assert_eq "${(j:|:)src}" "b||x y|b" "array_remove with pattern characters"
array_remove src b
assert_eq "${(j:|:)src}" "|x y" "array_remove removes every occurrence"
array_shift src
assert_eq "[$REPLY] ${(j:|:)src}" "[] x y" "array_shift of an empty element"
src=()
assert_fail array_shift src

## new arrays from old ones keep empty elements
local -a out=() more=("" z)
src=(b "" 'x y' b)
array_unique src out
assert_eq "${(j:|:)out}" "b||x y" "array_unique"
array_reverse src out
assert_eq "${(j:|:)out}" "b|x y||b" "array_reverse"
array_concat src more out
assert_eq "${(j:|:)out}" "b||x y|b||z" "array_concat"
src=(10 9 -2 100)
array_sort_reverse -n src out
assert_eq "$out" "100 10 9 -2" "array_sort_reverse -n"
array_sort_reverse src out
assert_eq "$out" "9 100 10 -2" "array_sort_reverse"
src=(1 2 3 4 5)
array_slice src 2 3 out
assert_eq "$out" "2 3 4" "array_slice"
array_slice src 4 out
assert_eq "$out" "4 5" "array_slice to the end"
array_slice src 2 0 out
assert_eq "${#out}" 0 "array_slice of length 0"
src=(a.zsh b.txt "c d.zsh")
array_filter src "*.zsh" out
assert_eq "${(j:|:)out}" "a.zsh|c d.zsh" "array_filter"
_test_upper() { REPLY=${1:u} }
array_map src _test_upper out
assert_eq "${(j:|:)out}" "A.ZSH|B.TXT|C D.ZSH" "array_map"
assert_rc 127 array_map src no_such_function out
src=("a b" c)
array_flatten src out
assert_eq "${(j:|:)out}" "a|b|c" "array_flatten"

## tests and output
_test_has_z() { [[ $1 == *z* ]] }
assert_ok array_some more _test_has_z
assert_fail array_every more _test_has_z
src=(z zz)
assert_ok array_every src _test_has_z
assert_out "z, zz" array_join src ", "
assert_out "z:zz" array_join src ":"
assert_out $'z\nzz' array_print src
assert_fail array_is_empty src
src=()
assert_ok array_is_empty src
assert_ok is_array_initialized src
assert_fail is_array_initialized no_such_array
unfunction _test_upper _test_has_z
