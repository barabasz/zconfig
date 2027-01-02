# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for lib/print.zsh; colors are empty here (tests/run.zsh)

## printc interprets escapes like print (zgit/zhelp pass "\n..."); lib refactor made it print -r
assert_eq "$(printc 'a\nb')" $'a\nb' "printc: \\n is a newline"
assert_eq "$(printkv 'k' 'a\tb')" $'k: a\tb' "printkv interprets escapes"
ICO_UL='\u2022'
assert_eq "$(printul 'a\u2022')" " • a•" "printul interprets escapes (item and bullet)"
assert_eq "${$(printh 'a\u2022')%%$'\n'*}" "a•" "printh interprets escapes"
assert_eq "${${(f)$(printt 'a\u2022')}[2]}" "│ a• │" "printt interprets escapes"

## Test runner

# Exported colors from inc/colors.zsh must not leak into tests
assert_eq "$r$g$y$b$p$c$w$x" "" "color variables are empty in tests"

## Messages: errors, warnings and debug go to stderr, the rest to stdout
local kind
for kind in printe printw; do
    assert_out "" $kind text
    assert_ok eval '[[ $($kind text 2>&1) == *text ]]'
done
for kind in printi prints printb; do
    assert_ok eval '[[ $($kind text 2>/dev/null) == *text ]]'
done
assert_eq "$(printd text 2>&1)" "" "printd is quiet"
assert_ok eval '[[ $(ZSH_DEBUG=1; printd text 2>&1) == *text ]]'
assert_rc 2 printe

## Data
local -a list=(one "two words")
local -A map=(b 2 a 1)
assert_out $'1: one\n2: two words' printa list
assert_out $'a: 1\nb: 2' printa map
local scalar=x
assert_fail printa scalar
assert_out "a" printcol a

## Lines as wide as the terminal, and 80 without one
assert_eq "$(COLUMNS=20; printl "" = 50%)" "==========" "printl in percent"
assert_out "=====" printl "" = 5
assert_eq "${#$(COLUMNS=0; printl "" =)}" 80 "printl without a terminal"
assert_rc 2 printl "" = wide
assert_eq "$(COLUMNS=20; printr abc OK)" "abc ......... [ OK ]" "printr"
assert_out $'\r[█████-----]  50%' printp 5 10 10
assert_ok eval '[[ $(printp 10 10 4) == *"100%" ]]'
assert_rc 2 printp 1 0
assert_ok printdemo

## Questions without an answer: the default
assert_eq "$(printq Name me </dev/null 2>/dev/null)" me "printq: the default"
assert_eq "$(print you | printq Name me 2>/dev/null)" you "printq: an answer"
assert_eq "$(yesno "Sure?" </dev/null &>/dev/null; print $status)" 1 "yesno without an answer is no"

## execs: the output and the status of the command
local out
out=$(execs Working sh -c 'echo done; exit 3' 2>&1)
assert_eq "$status" 3 "execs returns the status"
assert_ok eval '[[ $out == *done* ]]'
assert_rc 127 execs Working no_such_command

## Colors only on a terminal and without NO_COLOR
r=$'\e[0;31m' g=$'\e[0;32m' y=$'\e[0;33m' b=$'\e[0;34m' x=$'\e[0m'
# An icon may hold its color as an escape sequence for print
ICO_ERROR='\033[0;31m!\033[0m'
ZSH_DEBUG=1
local -a color_calls=(
    "printe 'a ${g}b$x'" "printw 'a ${g}b$x'" "printi 'a ${g}b$x' \$r" "prints 'a ${g}b$x'"
    "printd 'a ${g}b$x'" "printb 'a ${g}b$x'" "printkv a b" "printa map" "printul 'a ${g}b$x'"
    "printc a \$r" "printr a OK \$g" "printp 5 10" "printl \$r = 5" "printh a \$y \$r"
    "printt a \$y \$r" "printdemo" "execs a sleep 0.1" "printq 'a ${g}b$x' c" "yesno 'a ${g}b$x'"
)
_has_codes() { [[ $1 == *$'\e['* ]] }
local color_call
for color_call in $color_calls; do
    assert_eq "${$(eval $color_call 2>&1 </dev/null)//[^$'\e']/}" "" "no codes in a pipe: $color_call"
    # The prompts of read are not shown without input from a terminal
    [[ $color_call == (printq|yesno)* ]] && continue
    assert_ok _has_codes "$(on_tty "NO_COLOR= $color_call")"
    [[ $color_call == execs* ]] && continue
    assert_fail _has_codes "$(on_tty "NO_COLOR=1; $color_call")"
done
# The stream that is printed to decides
assert_ok _has_codes "$(on_tty 'NO_COLOR=; printe a | cat')"
assert_fail _has_codes "$(on_tty 'NO_COLOR=; printe a 2>&1 | cat')"
assert_ok _has_codes "$(on_tty 'NO_COLOR=; printi a 2>/dev/null')"
# The text stays as it was: escapes of print, backslashes in raw lines, REPLY
assert_eq "$(printe "${r}a\tb\nc${x}" 2>&1)" $'!  a\tb\nc' "printe without codes interprets escapes"
assert_eq "$(COLUMNS=20; printr 'a\tb' OK $g)" 'a\tb ........ [ OK ]' "printr without codes stays raw"
REPLY=kept
printi a >/dev/null
yesno a </dev/null &>/dev/null
assert_eq "$REPLY" kept "messages and questions keep REPLY"
assert_fail is_color_output
# FORCE_COLOR turns colors on also in a pipe, NO_COLOR wins
assert_eq "$(FORCE_COLOR=1; printc a $g)" "${g}a$x" "FORCE_COLOR: codes in a pipe"
assert_eq "$(FORCE_COLOR=1 NO_COLOR=1; printc a $g)" a "NO_COLOR goes before FORCE_COLOR"

## printc: the options of print, and a format like printf
assert_eq "$(printc -n "${g}a$x"; printc -r -- 'b\tc')" $'ab\\tc' "printc -n and -r"
assert_eq "$(printc -f "$g%-4s$x|%d\n" a 1 b 2)" $'a   |1\nb   |2' "printc -f"
assert_eq "$(printc -u2 a 2>/dev/null)" "" "printc -u2"
assert_eq "$(printc -- -n)" "-n" "printc --"
assert_rc 2 printc
assert_rc 2 printc -f

## printwait: a line on the terminal only, never in the output
assert_eq "$(printwait "Fetching..." 2>&1; printwait 2>&1)" "" "printwait without a terminal"
assert_ok _has_codes "$(on_tty 'NO_COLOR=; printwait Fetching >/dev/null; printwait')"
assert_eq "${$(on_tty 'NO_COLOR=1 COLUMNS=20; printwait "${(l:50::x:)}"')##*⏳ }" "xxxxxxxxxxxxxx…" "printwait cuts a long text"
assert_rc 2 is_color_output out
