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

## fn.zsh: syntax of options (docs/FN.md#option-syntax)
fnopt() {
    local -A _fn=([info]="test" [version]="1.0.0")
    local -a _fn_args=("a|A|o" "b|B|o")
    local -a _fn_opts=("num|n|Number|n|integer" "text|t|Text|txt" "textual|x|Longer name|txt" "flag|f|Flag" "six|6|Digit")
    local -A opts=() args=()
    _fn_init "$@" || return $REPLY
    local key out=""
    for key in ${(ok)opts}; do out+="$key=${opts[$key]} "; done
    print -r -- "$out| ${args[a]-} ${args[b]-}"
}
# The value is the whole next word, or what follows the letter or "="
assert_out "text=-fn |  " fnopt --text -fn
assert_out "text=-fn |  " fnopt -t -fn
assert_out "text=-fn |  " fnopt --text=-fn
assert_out "text=--foo=bar |  " fnopt --text --foo=bar
assert_out "text=--foo=bar |  " fnopt --text=--foo=bar
assert_out "text=--help |  " fnopt --text=--help
assert_out "text= |  " fnopt --text=
assert_out "text= |  " fnopt --text ""
assert_out "num=5 |  " fnopt -n5
assert_out "num=5 |  " fnopt -n=5
assert_out "num=-5 |  " fnopt -n -5
assert_out "flag= num=5 six= |  " fnopt -f6n5
assert_out "flag= | a b" fnopt a -f b
assert_out "| -5 -.5" fnopt -5 -.5
assert_out "six= |  " fnopt -6
assert_out 'text=a\nb | c\td ' fnopt --text 'a\nb' 'c\td'
# A flag takes no value
assert_rc 2 fnopt --flag=false
assert_rc 2 fnopt --flag=
assert_rc 2 fnopt -f=1
assert_rc 2 fnopt --help=bad
assert_ok eval '[[ $(fnopt --flag=no 2>&1) == *"Option --flag takes no value."* ]]'
# Names are never shortened or extended
assert_rc 2 fnopt --num5
assert_rc 2 fnopt --number 5
assert_rc 2 fnopt --fla
assert_out "textual=y |  " fnopt --textual y
assert_ok eval '[[ $(fnopt --number 5 2>&1) == *"Unknown option: --number"* ]]'
# A missing value
assert_rc 2 fnopt --num
assert_rc 2 fnopt -fn
assert_ok eval '[[ $(fnopt -n 2>&1) == *"Option -n requires a value."* ]]'
# A single dash is an argument, and options after it still work
assert_out "flag= num=5 | - " fnopt - -f --num 5
# The last one wins, in both forms
assert_out "num=7 |  " fnopt -n 2 --num 7
assert_out "num=2 |  " fnopt --num 7 -n 2
assert_out "num=3 |  " fnopt -n 2 -n 3
# Help and version come first, also in the place of a value and in a group
assert_eq "$(ZDOTDIR= fnopt --text -v)" "fnopt 1.0.0" "-v in the place of a value"
assert_ok eval '[[ $(fnopt -n -h) == *Options:* ]]'
assert_ok eval '[[ $(fnopt -fh) == *Options:* ]]'
# Errors go to stderr, help to stdout
assert_eq "$(fnopt --nope 2>/dev/null)" "" "nothing on stdout on an error"
assert_eq "$(fnopt --help 2>&1 >/dev/null)" "" "nothing on stderr with help"

## fn.zsh: options of the user's shell do not change the parser
local opt_name
for opt_name in sh_word_split glob_subst err_return no_unset ksh_arrays; do
    assert_eq "$(setopt $opt_name; fnopt -n 5 'a  b' >/dev/null 2>&1; print -r -- $status)" 0 "fn with $opt_name"
done
assert_eq "$(match=(mine) reply=(mine); fnopt -n 5 >/dev/null; print -r -- $match $reply)" "mine mine" "_fn_init keeps match and reply"
unfunction fnopt

## fn.zsh: letters of help and version give way to those of the command
fnletters() {
    local -A _fn=([info]="test" [version]="1.0.0")
    local -a _fn_opts=("$@")
    local -A opts=() args=()
    _fn_init || return $REPLY
    local -a added=(${(M)_fn_opts:#(help|version)\|*})
    print -r -- ${added%\|*}
}
assert_out "help|h version|v" fnletters "xx|x|X"
assert_out "help|h version|V" fnletters "verbose|v|V"
assert_out "help|H version|" fnletters "verbose|v|V" "view|V|V" "host|h|H"
unfunction fnletters

## fn.zsh: wrong definitions return 3, also with --help
fndef() {
    local -A _fn=([info]="test")
    local -a _fn_args=(${(P)1}) _fn_opts=(${(P)2}) _fn_commands=(${(P)3})
    local -A opts=() args=()
    shift 3
    _fn_init "$@" || return $REPLY
}
local -a none=() def
local spec
for spec in "a|A|o a2|B" "a|A|o a2|B|r" "a|A a|B" "a|A|x" "a|A|r|nosuch" "1a|A" "a|A|r|string|x" \
            "a|A|r|date[;]" "a|A|r|integer[.;]"; do
    def=(${=spec})
    assert_rc 3 fndef def none none x
    assert_rc 3 fndef def none none --help
done
for spec in "a|a|A b|a|B" "a|a|A a|b|B" "a|ab|A" "a|a|A||integer" "a_b|a|A" "a|a|A|n|nosuch"; do
    def=(${=spec})
    assert_rc 3 fndef none def none --help
done
for spec in "go|A go|B" "|A" "-go|A" "g=o|A" "go|A|B"; do
    def=(${=spec})
    assert_rc 3 fndef none none def --help
done
def=("push-force|A" "" "pull|B")
assert_rc 0 fndef none none def
# An empty specification does not count as an argument
def=("a|A|o" "")
assert_rc 2 fndef def none none x y
unfunction fndef

# Without its own _fn, a command must not use that of its caller
fnouter() {
    local -A _fn=([info]="outer") opts=() args=()
    _fn_init || return $REPLY
    fninner
}
fninner() { local -A opts=() args=(); _fn_init || return $REPLY }
assert_rc 3 fnouter
fnnone() { local -A _fn=([info]="test"); _fn_init || return $REPLY }
assert_rc 3 fnnone
assert_eq "${+opts}${+args}" 00 "_fn_init creates no global opts and args"
# A definition mentioned in a description is not a definition
fnouter() { local -a _fn_opts=("secret|s|Leak"); fninner "$@" }
fninner() {
    local -A _fn=([info]="inner" [desc]="Use _fn_opts=(...) and
        _fn_args=(...)") opts=() args=()
    _fn_init "$@" || return $REPLY
    _fn_usage
}
assert_rc 2 fnouter -s
assert_eq "${(M)$(fnouter):#*(secret|Leak)*}" "" "a description does not declare an array"
unfunction fnouter fninner fnnone

## fn.zsh: a missing bound is no bound, and a range must contain a value
assert_ok _fn_validate_type -5 "integer(;10]"
assert_ok _fn_validate_type 10 "integer(;10]"
assert_fail _fn_validate_type 11 "integer(;10]"
assert_fail _fn_validate_type 0 "integer(0;10]"
assert_ok _fn_validate_type 1 "integer(0;10]"
assert_fail _fn_validate_type 99999999999999999999 "integer[1;10]"
assert_eq "$(_fn_validate_type 99999999999999999999 'integer[1;10]' 2>&1)" "" "a long number gives no warning"
assert_fail _fn_validate_type "" "string(0;100]"
_fn_type_error_msg n 11 "integer(;10]"
assert_eq "$REPLY" "Invalid value for argument <n>: '11' is not an integer ≤ 10." "message without a lower bound"
for spec in "integer[3;3]" "integer(;10]" "float(0;]" "float(0;1)" "float[-.5;1.]" "string[1;)" "string[0;0]" \
            "url[http,https]" url ipv4 ""; do
    assert_ok _fn_validate_type_name "$spec"
done
for spec in "integer[.;]" "integer[-;]" "integer[1.5;3]" "integer(3;3)" "integer(3;4)" "integer[5;1]" "float(1;1]" \
            "string[1.2;1.4]" "string[-1;2]" "string(;0)" "date[;]" "ipv4[1;2]" "url[" "url[a;b]" "integer[1,10]"; do
    assert_fail _fn_validate_type_name "$spec"
    assert_eq "$(_fn_validate_type_name "$spec" 2>&1)" "" "no shell error for $spec"
done
# A custom type can begin with "url"
_FN_TYPES[urlpath]='^/.*$'
assert_ok _fn_validate_type_name urlpath
assert_ok _fn_validate_type /x urlpath
assert_fail _fn_validate_type x urlpath
unset "_FN_TYPES[urlpath]"

## Definitions and examples of all commands are accepted by fn.zsh
# Only the part up to _fn_init runs, so an example is checked and not executed;
# those with pipes, redirections or substitutions are skipped
local fn_cmd fn_line fn_head
local -a fn_words wrong_defs=() wrong_examples=()
local -i fn_checked=0
local -a fn_cmds=($REPO_DIR/functions/*(N.:t))
for fn_cmd in ${fn_cmds:#*.zwc}; do
    fn_head=${"$(cat $REPO_DIR/functions/$fn_cmd)"%%_fn_init *}
    functions[_fn_examples_of]="$fn_head print -rl -- \$_fn_examples"
    # Without the required commands, which need not be installed here
    functions[$fn_cmd]="$fn_head _fn[required]=''; _fn_init \"\$@\" || return \$REPLY"
    # An empty ZDOTDIR: help without git
    ZDOTDIR= $fn_cmd --help >/dev/null 2>&1 || wrong_defs+=($fn_cmd)
    for fn_line in ${(f)"$(_fn_examples_of)"}; do
        fn_line=${fn_line%\|*}
        [[ $fn_line == $fn_cmd(| *) && $fn_line != *[\|\>\<\&\;\$\`]* ]] || continue
        fn_words=("${(@Q)${(z)fn_line}}")
        (( fn_checked++ ))
        # 1 is only a file that does not exist here
        ZDOTDIR= $fn_words >/dev/null 2>&1 || (( status == 1 )) || wrong_examples+=("$fn_line")
    done
    unfunction $fn_cmd
done
unfunction _fn_examples_of
assert_eq "${wrong_defs[*]}" "" "commands with wrong definitions"
assert_eq "${(F)wrong_examples}" "" "examples with wrong syntax"
assert_eq "$(( fn_checked > 60 ))" 1 "examples checked ($fn_checked)"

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

## fn.zsh: colors only on a terminal and without NO_COLOR
fncolor() {
    local -A _fn=([info]="Colored ${c}info${x}" [desc]="Colored ${c}text${x}" [version]="1.0.0")
    local -A opts=() args=()
    _fn_init "$@" || return $REPLY
}
typeset -g r=$'\e[0;31m' g=$'\e[0;32m' y=$'\e[0;33m' c=$'\e[0;36m' p=$'\e[0;35m' x=$'\e[0m'
typeset -g ICO_ERROR="${r}!${x}"
local color_arg color_out
for color_arg in --help --version --unknown extra; do
    color_out=$(fncolor $color_arg 2>&1)
    assert_ok test -n "$color_out"
    assert_eq "${color_out//[^$'\e']/}" "" "no color codes outside a terminal: $color_arg"
done
zmodload zsh/zpty
_fn_has() { [[ $1 == *"$2"* ]] }
# Usage: _fn_on_tty <command>   Prints what it writes to a terminal
_fn_on_tty() {
    local tty_out tty_part
    zpty fntty "$1"
    while zpty -r fntty tty_part; do tty_out+=$tty_part; done
    zpty -d fntty
    print -r -- "$tty_out"
}
# NO_COLOR is set or emptied in each, because the tests can run with it
assert_ok _fn_has "$(_fn_on_tty 'NO_COLOR= fncolor --unknown')" $'\e[0;31m!'
assert_fail _fn_has "$(_fn_on_tty 'NO_COLOR=1 fncolor --help')" $'\e['
assert_ok _fn_has "$(_fn_on_tty 'NO_COLOR= fncolor --help')" $'\e[0;36mtext'
# The stream that is printed to decides
assert_fail _fn_has "$(_fn_on_tty 'NO_COLOR= fncolor --help | cat')" $'\e['
assert_fail _fn_has "$(_fn_on_tty 'NO_COLOR= fncolor --unknown 2>&1 | cat')" $'\e['
assert_fail _fn_has "$(_fn_on_tty 'NO_COLOR=1 fncolor --unknown')" $'\e['
unfunction fncolor _fn_on_tty
unset r g y c p x ICO_ERROR

## fn.zsh: options that exclude each other
fnconflict() {
    local -A _fn=([info]="x" [version]="1.0.0")
    local -a _fn_args=("file|File|r")
    local -a _fn_opts=("json|j" "yaml|y" "csv" "out|o|Output|file" "quiet|q")
    local -a _fn_conflicts=("json|yaml|csv" "quiet|out")
    local -A opts=() args=()
    _fn_init "$@" || return $REPLY
    print -r -- ${(ok)opts}
}
assert_out "json quiet" fnconflict -jq x
assert_out "json" fnconflict -j --json x
assert_out "csv out" fnconflict --csv -o "" x
assert_ok _fn_has "$(fnconflict --csv -j x 2>&1)" "Use only one of: --json, --csv"
assert_rc 2 fnconflict -yj x
assert_rc 2 fnconflict --out=f -q x
# Before the number of arguments, and help wins
assert_ok _fn_has "$(fnconflict -yj 2>&1)" "--json, --yaml"
assert_rc 0 fnconflict -yj --help
assert_ok _fn_has "$(fnconflict --help)" "Use only one of: --quiet, --out"
local conflict_spec
for conflict_spec in "json" "json|nope" "json|json" "json|" "-j|json"; do
    functions[fnconflict_bad]=${functions[fnconflict]/json|yaml|csv/$conflict_spec}
    assert_eq "$(fnconflict_bad --help >/dev/null 2>&1; print $status)" 3 "conflicts: $conflict_spec"
done
# The groups of a calling command do not count
fnconflict_child() {
    local -A _fn=([info]="x") opts=() args=()
    local -a _fn_opts=("json|j" "yaml|y")
    _fn_init "$@" || return $REPLY
}
fnconflict_parent() { local -a _fn_conflicts=("json|yaml"); fnconflict_child -j -y }
assert_rc 0 fnconflict_parent
unfunction fnconflict fnconflict_bad fnconflict_child fnconflict_parent

## fn.zsh: the type command
fncommand() {
    local -A _fn=([info]="x" [required]="no-such-program")
    local -a _fn_args=("name|Name|r" "action|Action|o|command")
    local -a _fn_commands=("start|Start" "push-force")
    local -A opts=() args=()
    _fn_init "$@" || return $REPLY
}
assert_rc 1 fncommand x
assert_rc 1 fncommand x push-force
assert_rc 2 fncommand x push
assert_rc 2 fncommand x ""
assert_eq "${${(f)"$(fncommand x bogus 2>&1)"}[1]##* Unknown}" " command: bogus. Use one of: start, push-force." "an unknown command lists the names"
fncommand_bad() {
    local -A _fn=([info]="x") opts=() args=()
    local -a _fn_args=("action|Action|o|command")
    _fn_init "$@" || return $REPLY
}
assert_eq "$(fncommand_bad --help >/dev/null 2>&1; print $status)" 3 "type command without commands"
fncommand_bad() {
    local -A _fn=([info]="x") opts=() args=()
    local -a _fn_opts=("do||Do|what|command") _fn_commands=("start|Start")
    _fn_init "$@" || return $REPLY
}
assert_eq "$(fncommand_bad --help >/dev/null 2>&1; print $status)" 3 "type command is for arguments"
unfunction fncommand fncommand_bad

## fn types: the day of a date has to exist
local date_value
for date_value in 2024-02-29 2000-02-29 2026-02-28 2026-04-30 2026-12-31 0800-08-09; do
    assert_ok _fn_validate_type $date_value date
    assert_ok _fn_validate_type ${date_value}T23:59:59 datetime
done
for date_value in 2026-02-29 1900-02-29 2026-02-31 2026-04-31 2026-13-01 2026-00-10 2026-01-00; do
    assert_fail _fn_validate_type $date_value date
    assert_fail _fn_validate_type ${date_value}T12:00:00 datetime
done

## fn types: enum, and files that have to exist
assert_ok _fn_validate_type json "enum[json,yaml]"
assert_fail _fn_validate_type JSON "enum[json,yaml]"
assert_fail _fn_validate_type json,yaml "enum[json,yaml]"
assert_fail _fn_validate_type "" "enum[json,yaml]"
assert_fail _fn_validate_type "*" "enum[json,yaml]"
assert_ok _fn_validate_type_name "enum[one]"
local enum_type
for enum_type in "enum" "enum[]" "enum[a,,b]" "enum[a,a]" "enum[a b]" "enum[a,b" "enum[a,]" "enum(a,b)"; do
    assert_fail _fn_validate_type_name "$enum_type"
done
local disk=$(mktemp -d)
: > $disk/file
mkdir $disk/dir
ln -s file $disk/link
ln -s none $disk/broken
# Usage: _fn_disk <type>   Which of the names in $disk are valid
_fn_disk() {
    local disk_name
    for disk_name in file dir link broken none; do
        ! _fn_validate_type $disk/$disk_name $1 || print -rn -- "$disk_name "
    done
}
assert_out "file link " _fn_disk file
assert_out "dir " _fn_disk directory
assert_out "file dir link " _fn_disk path
assert_out "link broken " _fn_disk symlink

## fn.zsh: defaults, repeated options and any number of arguments
fnmany() {
    local -A _fn=([info]="x" [version]="1.0.0")
    local -a _fn_args=("mode|Mode|o|command" "files...|Files|o|path")
    local -a _fn_commands=("go|Go" "stop|Stop")
    local -a _fn_opts=("port|p|Port|port|integer[1;99]" "text|t|Text|text..." "num|n|Number|n...|integer" "dir|d||dir|directory" "flag|f|Flag")
    local -A _fn_defaults=([port]=44 [mode]=go [dir]=$disk/dir)
    local -A opts=() args=()
    _fn_init "$@" || return $REPLY
    local key
    for key in mode files port text num; do
        ! _fn_given $key || print -rn -- "given "
        [[ ! -v opts[$key] ]] || print -rn -- "$key=${(j:+:)${(@0)opts[$key]}} "
        [[ ! -v args[$key] ]] || print -rn -- "$key=${(j:+:)${(@)${(@0)args[$key]}:t}} "
    done
}
assert_out "mode=go port=44 " fnmany
assert_out "given mode=stop given port=5 " fnmany -p 5 stop
assert_out "given mode=go given files=dir port=44 " fnmany go $disk/dir
assert_out "mode=go given port=7 " fnmany -p 5 --port=7
assert_out "mode=go port=44 given text=a b++c given num=1+-2 " fnmany -t "a b" --text= -n1 --num -2 -t c
assert_eq "$(fnmany go $disk/dir $disk/file)" "given mode=go given files=dir+file port=44 " "several arguments"
assert_rc 2 fnmany nope
assert_rc 2 fnmany -n 1 -n x
# A missing file is no wrong call: 1, and no usage; together with one it is 2
assert_rc 1 fnmany go $disk/file $disk/none
assert_rc 1 fnmany -d $disk/file
assert_fail _fn_has "$(fnmany go $disk/none 2>&1)" "Usage:"
assert_rc 2 fnmany -p 100 go $disk/none
assert_rc 2 fnmany go ""
# In the help
local many_help=$(fnmany --help)
assert_ok _fn_has "$many_help" "fnmany [options] [mode] [files]..."
assert_ok _fn_has "$many_help" "--text <text>..."
assert_ok _fn_has "$many_help" "Port (default: 44) [integer[1;99]]"
assert_ok _fn_has "$many_help" "Mode (default: go) [command]"
# A default that stands for nothing, or that is wrong, and wrong uses of "..."
fnmany_bad() {
    local -A _fn=([info]="x") opts=() args=()
    local -a _fn_args=("${bad_args[@]}") _fn_opts=("port|p|Port|${bad_value}|integer" "flag")
    local -A _fn_defaults=("${(@kv)bad_defaults}")
    _fn_init "$@" || return $REPLY
}
local -a bad_args=("one|One|r" "two|Two|o|date")
local -A bad_defaults=()
local bad_value=port
# Usage: _fn_bad   Status of the help with these declarations
_fn_bad() { fnmany_bad --help >/dev/null 2>&1; print -r -- $status }
assert_out 0 _fn_bad
bad_defaults=(port x);          assert_out 3 _fn_bad
bad_defaults=(port "");         assert_out 3 _fn_bad
bad_defaults=(flag 1);          assert_out 3 _fn_bad
bad_defaults=(one x);           assert_out 3 _fn_bad
bad_defaults=(none x);          assert_out 3 _fn_bad
bad_defaults=(two 2026-02-30);  assert_out 3 _fn_bad
bad_defaults=(two 2026-02-28 port 1); assert_out 0 _fn_bad
bad_defaults=()
bad_args=("one...|One|r" "two|Two|r"); assert_out 3 _fn_bad
bad_args=("one|One|r" "one...|Two|r"); assert_out 3 _fn_bad
bad_args=("...|One|r");           assert_out 3 _fn_bad
bad_args=("one...|One|r");        assert_out 0 _fn_bad
assert_rc 2 fnmany_bad
assert_rc 0 fnmany_bad a b c d
bad_args=("one|One|r" "two...|Two|r")
assert_ok _fn_has "$(fnmany_bad a 2>&1)" "Expected at least 2 arguments, got 1."
bad_value=...;                    assert_out 3 _fn_bad
# The same name for an argument and an option
bad_args=("port|Port|r");         bad_value=port; assert_out 3 _fn_bad
bad_args=("flag...|Flag|r");      assert_out 3 _fn_bad
bad_args=("num|Number|r");        bad_value=num; assert_out 0 _fn_bad
# Defaults of a calling command do not count
fndefault_child() {
    local -A _fn=([info]="x") opts=() args=()
    local -a _fn_opts=("port|p|Port|port")
    _fn_init "$@" || return $REPLY
    print -r -- "${opts[port]-none}"
}
fndefault_parent() { local -A _fn_defaults=([port]=1); fndefault_child }
assert_out none fndefault_parent
rm -rf $disk
unfunction _fn_disk _fn_bad _fn_has fnmany fnmany_bad fndefault_child fndefault_parent

## fn.zsh: a default gives way to an option of the user that excludes it
fnexclude() {
    local -A _fn=([info]="x") opts=() args=()
    local -a _fn_opts=("json|j|J|file" "yaml|y|Y|file" "raw|r|R" "out|o|O|file")
    local -a _fn_conflicts=("json|yaml" "raw|json|out")
    local -A _fn_defaults=([json]=a.json)
    _fn_init "$@" || return $REPLY
    local key
    for key in ${(ok)opts}; do
        print -rn -- "$key=${opts[$key]} "
        ! _fn_given $key || print -rn -- "given "
    done
}
assert_out "json=a.json " fnexclude
assert_out "json=a.json given " fnexclude -j a.json
assert_out "yaml=b given " fnexclude --yaml b
assert_out "raw= given " fnexclude -r
assert_out "raw= given yaml=b given " fnexclude -r -y b
assert_rc 2 fnexclude -j a -y b
functions[fnexclude]=${functions[fnexclude]/a.json/a.json \[yaml\]=b}
assert_eq "$(fnexclude --help >/dev/null 2>&1; print $status)" 3 "two defaults that exclude each other"
unfunction fnexclude

## fn.zsh: a command without its own opts and args does not touch those of its caller
# Usage: fnresults <command>
fnresults() {
    local -A _fn=([info]="x") opts=() args=()
    local -a _fn_args=("item|Item|r") _fn_opts=("quiet|q|Quiet")
    _fn_init -q hello || return $REPLY
    "$1" 2>/dev/null
    print -r -- "$status ${(kv)args} ${(k)opts}"
}
fnnone() { local -A _fn=([info]="opts=() args=()"); _fn_init || return $REPLY }
fnnoargs() { local -A _fn=([info]="x") opts=(); _fn_init || return $REPLY }
fnnoopts() { local -A _fn=([info]="x") args=(); _fn_init || return $REPLY }
fnboth() { local -A _fn=([info]="x") opts args; _fn_init || return $REPLY }
assert_out "3 item hello quiet" fnresults fnnone
assert_out "3 item hello quiet" fnresults fnnoargs
assert_out "3 item hello quiet" fnresults fnnoopts
assert_out "0 item hello quiet" fnresults fnboth
assert_rc 0 fnboth
# Nor global ones
typeset -gA opts=(keep 1) args=(keep 1)
assert_rc 3 fnnone
assert_eq "${opts[keep]}${args[keep]}" 11 "global results stay"
unset opts args
unfunction fnresults fnnone fnnoargs fnnoopts fnboth

## fn types: integers of any length
local big=100000000000000000
local big_value
for big_value in $big +$big 0$big 1 99999999999999999; do
    assert_ok _fn_validate_type $big_value "integer[1;$big]"
done
for big_value in 100000000000000001 +100000000000000001 0100000000000000001 0 -$big; do
    assert_fail _fn_validate_type $big_value "integer[1;$big]"
done
assert_ok _fn_validate_type -0$big "integer[-$big;-1]"
assert_fail _fn_validate_type -100000000000000001 "integer[-$big;-1]"
assert_fail _fn_validate_type -0100000000000000001 "integer[-$big;-1]"
assert_fail _fn_validate_type -$big "integer(-$big;-1]"
assert_fail _fn_validate_type $big "integer[1;$big)"
assert_ok _fn_validate_type -0 "integer[0;0]"
assert_ok _fn_validate_type -00 "integer[0;5]"
assert_fail _fn_validate_type -0 "integer(0;5]"
assert_ok _fn_validate_type 007 "integer[7;7]"
assert_ok _fn_validate_type 99999999999999999999999999 "integer[1;]"
assert_eq "$(_fn_validate_type 0100000000000000001 "integer[1;$big]" 2>&1)" "" "no warning about a long number"
# A range has to contain a number
for big_value in "[$big;$big]" "($big;100000000000000002)" "(-1;1)" "(99999999999999999998;100000000000000000000)" "(-100000000000000000001;-99999999999999999999)" "[-0;0]"; do
    assert_ok _fn_validate_type_name "integer$big_value"
done
for big_value in "[100000000000000001;$big]" "($big;100000000000000001)" "(99999999999999999999;100000000000000000000)" "(-100000000000000000000;-99999999999999999999)" "(-1;0)" "(0;1)" "(-10;-9)" "[-1;-2]" "($big;$big]"; do
    assert_fail _fn_validate_type_name "integer$big_value"
done

## fntest: empty values, defaults and flags
fpath=($REPO_DIR/functions $fpath)
autoload -Uz fntest
# Usage: _fn_shows <text> <part...>
_fn_shows() {
    local part
    for part in "${@[2,-1]}"; do [[ $1 == *"$part"* ]] || return 1; done
}
local test_out=$(fntest input.txt 3)
assert_ok _fn_shows "$test_out" "used options: 0" "cycles => '1' (default)"
test_out=$(fntest -l '' -f input.txt 3)
assert_ok _fn_shows "$test_out" "used options: 2" "label => ''" "force (flag)"
test_out=$(fntest -l A -l '' -l B input.txt 3 a '' b)
assert_ok _fn_shows "$test_out" "label => 'A', '', 'B'" "output => 'a', '', 'b'"
unfunction fntest _fn_shows
