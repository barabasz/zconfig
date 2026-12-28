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
