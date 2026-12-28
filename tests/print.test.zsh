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
