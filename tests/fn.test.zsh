# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for lib/fn.zsh

## fn types: "url" accepts URLs with "s" after ://
assert_ok _fn_validate_type https://test.com url
assert_ok _fn_validate_type https://example.com/s url
assert_fail _fn_validate_type "http://a b" url
assert_ok _fn_validate_type https://x.org "url[https]"
assert_fail _fn_validate_type http://x.org "url[https]"

## fn types: integer and float accept signs, ".5" and exponents
assert_ok _fn_validate_type +5 integer
assert_ok _fn_validate_type .5 float
assert_ok _fn_validate_type -1.25e3 float
assert_fail _fn_validate_type 1.2.3 float
assert_ok _fn_validate_type 5 "integer[1;10]"
assert_fail _fn_validate_type 11 "integer[1;10]"

## _fn_init accepts negative floats such as -.5 as positional values
fnneg() {
    local -A _fn=([info]="test")
    local -a _fn_args=("value|A number|r|float") _fn_opts=() _fn_commands=() _fn_examples=()
    local -A opts=() args=()
    _fn_init "$@" || return $REPLY
    print -r -- "${args[value]}"
}
assert_eq "$(fnneg -.5 2>&1)" -.5 "-.5 is a value"
assert_eq "$(fnneg -1.5 2>&1)" -1.5 "-1.5 is a value"

## fn.zsh -v and -h include zconfig git version when available
fnver() {
    local -A _fn=([info]="test" [version]="1.2.3")
    local -a _fn_args=() _fn_opts=() _fn_commands=() _fn_examples=()
    local -A opts=() args=()
    _fn_init "$@" || return $REPLY
}
get_git_version "$REPO_DIR" >/dev/null
local fn_ref=${reply[1]} fn_date=${reply[2]}
assert_eq "$(ZDOTDIR=$REPO_DIR fnver -v)" "fnver 1.2.3 (zconfig $fn_ref, $fn_date)" "fn -v includes zconfig version"
assert_eq "${#${(@M)${(@f)$(ZDOTDIR=$REPO_DIR fnver -h)}:#"Part of zconfig $fn_ref ($fn_date)"*}}" 1 "fn -h includes zconfig version"
local fn_nogit=$(mktemp -d)
assert_eq "$(ZDOTDIR=$fn_nogit fnver -v)" "fnver 1.2.3" "fn -v falls back when ZDOTDIR is not a git repo"
assert_eq "${#${(@M)${(@f)$(ZDOTDIR=$fn_nogit fnver -h)}:#Part of zconfig*}}" 0 "fn -h omits zconfig line outside git repo"
rm -rf $fn_nogit
unfunction fnver

local content

## fn.zsh: definitions of one command never reach another one
fndecl() {
    local -A _fn=([info]="outer" [version]="1.0.0")
    local -a _fn_args=("action|Action|r") _fn_opts=("test|t|Test") _fn_commands=("go|Go") _fn_examples=("fndecl go|Outer example")
    local -A opts=() args=()
    _fn_init "$@" || return $REPLY
    fnbare "${@:2}"
}
fnbare() {
    local -A _fn=([info]="inner" [version]="1.0.0")
    local -A opts=() args=()
    _fn_init "$@" || return $REPLY
}
unset _fn_args _fn_opts _fn_commands _fn_examples
fnbare
assert_eq "${+_fn_args}${+_fn_opts}${+_fn_commands}${+_fn_examples}" 0000 "_fn_init leaves no globals"
assert_rc 0 fnbare -h
assert_rc 2 fnbare -t
assert_ok eval '[[ $(fnbare x 2>&1) == *"fnbare takes no arguments."* ]]'
assert_rc 0 fndecl go
typeset -ga _fn_opts=("test|t|Stray global")
assert_rc 2 fnbare -t
unset _fn_opts
# An option of the outer command is unknown to the inner one, also in its help
fnouter() { local -a _fn_opts=("test|t|Test") _fn_examples=("fnouter|Outer example"); fnbare "$@" }
assert_rc 2 fnouter -t
assert_eq "${(M)$(fnouter -h):#*(Test|Outer example)*}" "" "help shows no outer definitions"
# Help printed by the command itself, after _fn_init has returned
fnlate() {
    local -A _fn=([info]="late" [version]="1.0.0" [desc]="Mentions _fn_commands and _fn_examples")
    local -A opts=() args=()
    _fn_init || return $REPLY
    $1
}
fnouter() {
    local -a _fn_args=("secret|Leak|r") _fn_opts=("secret|s|Leak") _fn_commands=("secret|Leak") _fn_examples=("secret|Leak")
    fnlate $1
}
local late_out
for content in _fn_usage _fn_usage_short; do
    late_out=$(fnouter $content)
    assert_eq "${${(M)late_out:#*(secret|Leak)*}:+leak}" "" "$content shows no outer definitions"
    assert_eq "${${(M)late_out:#*--help*}:+ok}" ok "$content still knows --help"
done
unfunction fndecl fnbare fnouter fnlate

## fn.zsh: everything after the first -- is positional, as it is
fnsep() {
    local -A _fn=([info]="test" [version]="1.0.0")
    local -a _fn_args=("a|A|o" "b|B|o" "c|C|o") _fn_opts=("num|n|Number|n|integer" "flag|f|Flag")
    local -a _fn_commands=() _fn_examples=()
    local -A opts=() args=()
    _fn_init "$@" || return $REPLY
    print -r -- "${#args}|${args[a]-}|${args[b]-}|${args[c]-}|${opts[num]-}|${+opts[flag]}"
}
assert_out "1|--help||||0" fnsep -- --help
assert_out "3|-h|-xyz|--version||0" fnsep -- -h -xyz --version
assert_out "3|x|--|-f|5|1" fnsep -n 5 x -f -- -- -f
assert_out "3|| a  b |||0" fnsep -- "" " a  b " ""
assert_out "2||x|||0" fnsep "" -- x
assert_out "0|||||0" fnsep --
assert_rc 2 fnsep -n -- 5
assert_rc 2 fnsep --num -- 5
assert_rc 2 fnsep --unknown -- x
assert_rc 2 fnsep -- a b c d

## fn.zsh: a usage error comes before a missing command, and nothing leaks
fnreq() {
    local -A _fn=([info]="test" [version]="1.0.0" [required]="no-such-command-zz")
    local -a _fn_args=("num|Number|r|integer") _fn_opts=() _fn_commands=() _fn_examples=()
    local -A opts=() args=()
    _fn_init "$@" || return $REPLY
}
assert_rc 2 fnreq --no-such-option
assert_rc 2 fnreq
assert_rc 2 fnreq x
assert_rc 1 fnreq 5
assert_rc 0 fnreq --help
assert_rc 0 fnreq --version
typeset -g arg_spec=mine
fnsep x >/dev/null
assert_eq "$arg_spec" mine "_fn_init keeps arg_spec of the shell"
unset arg_spec
unfunction fnsep fnreq

## The years in the footer: a range only forwards, and every date is optional
fndates() {
    local -A _fn=([version]=1.0.0 [author]=Me)
    [[ -n $1 ]] && _fn[created]=$1
    [[ -n $2 ]] && _fn[modified]=$2
    local -A opts=() args=()
    _fn_init --help || return $REPLY
}
local dates
for dates in "2025 2027-01-02:2025-2027" "2025-03-01 2025-04-01:2025" "2025 2021-03-01:2025" "2025:2025"; do
    assert_eq "${"$(fndates ${=dates%:*} | grep ©)"#*© }" "${dates#*:} Me" "footer years: ${dates%:*}"
done
assert_eq "${"$(fndates "" 2026-01-01 | grep ©)"#*© }" "2026 Me" "footer years: only modified"
assert_eq "${"$(fndates | grep ©)"#*© }" "Me" "footer years: no dates"
unfunction fndates

## fntest: its own examples work
fpath=($REPO_DIR/functions $fpath)
autoload -Uz fntest
local -a fn_examples=(${(M)${(f)"$(fntest --help)"}:#  fntest *.(txt|csv)*})
assert_eq "${#fn_examples}" 3 "fntest: examples found"
local fn_example
for fn_example in $fn_examples; do
    assert_rc 0 ${=${fn_example%% - *}}
done
unfunction fntest
