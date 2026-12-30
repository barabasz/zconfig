# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for functions/zalias and get_alias_defs (lib/aliases.zsh)

setopt extendedglob
local sandbox=$(mktemp -d)
local out

## get_alias_defs reads definitions without loading the file

print -r -- "## First
alias a1='x y' # One
alias_if git g1='git' g2=\"git log\"
# alias no='comment'
unalias a1
alias -g GG='| grep'
alias -s txt=cat
## Second
(( 1 )) || alias_if npx t1='npx tsx' # With a # inside
helper() { builtin alias -- \"\$@\" }" > $sandbox/defs.zsh
get_alias_defs $sandbox/defs.zsh $sandbox/missing.zsh >/dev/null
assert_eq "$status" 0 "get_alias_defs succeeds"
assert_eq "${(j:|:)reply[2,7]}" "2|First||a1|x y|One" "alias with a description"
assert_eq "${(j:|:)reply[9,14]}" "3|First|git|g1|git|" "alias_if: the program it needs"
assert_eq "${(j:|:)reply[16,21]}" "3|First|git|g2|git log|" "second alias of a line"
assert_eq "${(j:|:)reply[23,28]}" "6|First||GG|| grep|" "global alias"
assert_eq "${(j:|:)reply[30,35]}" "9|Second|npx|t1|npx tsx|With a # inside" "alias_if after a condition"
assert_eq "${#reply}" 35 "nothing else is found"
assert_rc 2 get_alias_defs

## zalias in a small copy of zconfig

mkdir -p $sandbox/z/{inc,apps} $sandbox/user/apps
print -r -- "## Files
alias aa='one' # Active
alias_if no_such_x bb='no_such_x' # Missing
alias cc='three' # Third
alias dd='mac' # First system
alias dd='linux' # Second system
alias ee='five' # Fifth
alias long='${(l:60::z:)}' # Long" > $sandbox/z/inc/aliases.zsh
print -r -- "    alias zz='z -' # In an app" > $sandbox/z/apps/tool.zsh
print -r -- "alias mine='echo me' # My own
alias_if no_such_y gone='no_such_y'
alias cc='changed'" > $sandbox/user/zshrc.zsh
print -r -- "source ${(q)REPO_DIR}/tests/run.zsh --lib-only
ZDOTDIR=${(q)sandbox}/z ZCONFDIR=${(q)sandbox}/user ZSH_LOAD_LIB=1 ZSH_LOAD_ALIASES=1
autoload -Uz ${(q)REPO_DIR}/functions/zalias
unalias -m '*'
alias aa=one cc=changed dd=linux ee=other long=${(l:60::z:)} zz='z -' mine='echo me' other=x
zalias \"\$@\"; print rc=\$status" > $sandbox/run
# Usage: _za [zalias arguments]   Prints the output with single spaces
_za() {
    local text=$(zsh -f $sandbox/run "$@" 2>&1)
    print -r -- "${text//[ ]##/ }"
}
# Usage: _za_line <text> <line>   Succeeds when the text has the line
_za_line() { (( ${${(@f)1}[(Ie)$2]} )) }

out=$(_za)
assert_ok _za_line "$out" "Files"
assert_ok _za_line "$out" " aa one Active"
assert_ok _za_line "$out" " bb no_such_x Missing (needs no_such_x)"
assert_ok _za_line "$out" " cc changed Third (changed by you)"
assert_ok _za_line "$out" " dd linux Second system"
assert_fail _za_line "$out" " dd mac First system"
assert_ok _za_line "$out" " ee other Fifth (changed)"
assert_ok _za_line "$out" "tool"
assert_ok _za_line "$out" " zz z - In an app"
assert_ok _za_line "$out" "Yours"
assert_ok _za_line "$out" " mine echo me My own"
assert_ok _za_line "$out" " gone no_such_y (needs no_such_y)"
assert_ok _za_line "$out" "Other sources"
assert_ok _za_line "$out" " other x"
assert_ok _za_line "$out" "Total: 10 aliases, 2 not active"
assert_ok _za_line "$out" " long ${(l:31::z:)}… Long"

## get_alias_source: as zalias -l, for one alias in use
() {
    local ZDOTDIR=$sandbox/z ZCONFDIR=$sandbox/user
    alias aa=one cc=changed dd=linux ee=other zz='z -' other=x
    assert_out $ZDOTDIR/inc/aliases.zsh:2 get_alias_source aa
    assert_out $ZCONFDIR/zshrc.zsh:3 get_alias_source cc
    assert_out $ZDOTDIR/inc/aliases.zsh:6 get_alias_source dd
    assert_out $ZDOTDIR/apps/tool.zsh:1 get_alias_source zz
    assert_rc 1 get_alias_source ee
    assert_rc 1 get_alias_source other
    assert_rc 1 get_alias_source bb
    assert_rc 2 get_alias_source
    unalias aa cc dd ee zz other
}

## Filter and locations

out=$(_za ACTIVE)
assert_eq "$out" $'Files\n aa one Active\n\nTotal: 1 alias\nrc=0' "filter ignores case"
assert_ok _za_line "$(_za yours)" " mine echo me My own"
assert_ok _za_line "$(_za nothing_like_this)" "rc=1"
out=$(HOME=$sandbox _za -l)
assert_ok _za_line "$out" " aa one Active ~/z/inc/aliases.zsh:2"
assert_ok _za_line "$out" " cc changed Third (changed by you) ~/user/zshrc.zsh:3"
assert_ok _za_line "$out" " long ${(l:60::z:)} Long ~/z/inc/aliases.zsh:8"
assert_ok _za_line "$out" " other x"

rm -rf $sandbox
