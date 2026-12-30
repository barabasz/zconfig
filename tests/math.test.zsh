# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for lib/math.zsh

## min / max (numeric, not lexical)
assert_eq "$(min -2 -10 3)" -10 "min negative"
assert_eq "$(min 1.5 1.25)" 1.25 "min float"
assert_eq "$(max 2 10 3)" 10 "max"
assert_rc 2 min
assert_rc 2 min 1 abc

## sum / avg / median
assert_eq "$(sum 1 2 3)" 6 "sum"
assert_eq "$(median 3 1 2)" 2 "median odd"
assert_eq "$(median 4 1 2 3)" 2.5 "median even"
assert_out 1234567.5 median 1234567 1234568
assert_out -0.5 median -1 0
assert_out 4611686018427387903 median 4611686018427387903 4611686018427387903
assert_out 0.15 median 0.1 0.2

## mod is never negative
assert_eq "$(mod -7 3)" 2 "mod negative"
assert_rc 1 mod 1 0

## predicates validate input
assert_ok is_even 4
assert_fail is_even 3
assert_rc 2 is_even abc
assert_ok is_prime 97
assert_fail is_prime 91
assert_ok is_number -1.5
assert_fail is_number 1.2.3

## base conversions
assert_eq "$(dec2bin 5)" 0b101 "dec2bin"
assert_eq "$(dec2bin -5)" -0b101 "dec2bin negative"
assert_eq "$(hex2dec FF)" 255 "hex2dec uppercase"
assert_eq "$(bin2dec 1010)" 10 "bin2dec"
assert_eq "$(dec2oct 8)" 0o10 "dec2oct"
assert_eq "$(oct2dec 17)" 15 "oct2dec"

## rounding
assert_eq "$(round 2.5)" 3 "round half up"
assert_eq "$(round 3.14159 2)" 3.14 "round decimals"

## overflow and division guards
assert_rc 1 factorial 21
assert_rc 1 percent 1 0
assert_eq "$(lcm 0 0)" 0 "lcm zero"

## calc (renamed from zcalc so zsh's own zcalc is not shadowed)
assert_eq "$(calc '2 + 3 * 4')" 14 "calc"
assert_rc 1 calc '1 / 0'
assert_eq "${+functions[zcalc]}" 0 "zcalc not defined by lib"

## random stays within range and can exceed 15 bits
local -i i n big=0
for i in {1..50}; do
    n=$(random 1 100000)
    (( n >= 1 && n <= 100000 )) || assert_eq "$n" "in range" "random range"
    (( n > 32768 )) && big=1
done
assert_eq $big 1 "random above 32768"

# Ranges above 30 and 32 bits, and below zero; a range of 2^63 numbers is refused
local range
for range in "0 1073741824" "-5000000000 5000000000" "-3 -1" "7 7" "0 9223372036854775806"; do
    for i in {1..5}; do
        n=$(random ${=range})
        assert_ok eval "(( n >= ${range% *} && n <= ${range#* } ))"
    done
done
assert_rc 2 random 0 9223372036854775807

## format_bytes
assert_eq "$(format_bytes 1536)" "1.50 KiB" "format_bytes"

## averages, powers and signs
assert_out 3 avg 1 2 3 4 5
assert_out 2.50 avgf 1 2 3 4
assert_out 5 abs -5
assert_out 1.5 abs -1.5
assert_out 256 pow 2 8
assert_out 4611686018427387904 pow 2 62
assert_out 9223372036854775807 pow 9223372036854775807 1
assert_rc 1 pow 2 64
assert_rc 1 pow 10 19
assert_rc 1 pow -10 19
assert_out 4 sqrt 16
assert_out 1.414214 sqrt 2
assert_fail sqrt -1
assert_ok is_odd -3
assert_fail is_odd 4
assert_ok is_positive 0.1
assert_fail is_positive 0
assert_ok is_negative -1
assert_ok is_zero 0.0
assert_ok in_range 5 1 10
assert_ok in_range 10 1 10
assert_fail in_range 11 1 10
assert_out 6 gcd 48 18
assert_out 6 gcd -48 18
assert_out 10 clamp 15 0 10
assert_out 0 clamp -5 0 10
assert_out 7 clamp 7 0 10

## rounding down and up, also below zero
assert_out 4 ceil 3.1
assert_out -3 ceil -3.9
assert_out 3 floor 3.9
assert_out -4 floor -3.1

## conversions
assert_out 0xFF dec2hex 255
assert_out -0xFF dec2hex -255
assert_out 3.14159265 deg2rad 180
assert_out 180.00000000 rad2deg 3.14159265359
assert_out 0 fibonacci 0
assert_out 55 fibonacci 10
assert_out 7540113804746346429 fibonacci 92
assert_fail fibonacci 93

## units, also below zero
assert_out "1.50 k" format_metric 1500
assert_out "-1.50 k" format_metric -1500
assert_out "999.00" format_metric 999
assert_out "-1.46 KiB" format_bytes -1500
assert_out "1023 B" format_bytes 1023
assert_out "1.00 MiB" format_bytes 1048575
assert_out "1.00 M" format_metric 999999

## A decimal point in every locale: a comma would be an operator in arithmetic
local comma_locale=${${(M)${(f)"$(locale -a 2>/dev/null)"}:#(pl_PL|de_DE).(utf8|UTF-8)}[1]:-}
if [[ -n $comma_locale ]]; then
    local call
    for call in "avgf 1 2=1.50" "sqrt 2=1.414214" "format_bytes 1500=1.46 KiB" "format_metric 1500=1.50 k" "format_time 2.5=2.50 s"; do
        assert_eq "$(LC_ALL=$comma_locale; ${=call%%=*})" "${call#*=}" "${call%%=*} with LC_ALL=$comma_locale"
    done
    assert_eq "$(LC_ALL=$comma_locale; etime true >/dev/null; [[ $REPLY == <->.<-> ]] && print ok)" ok "etime sets a number"
fi
