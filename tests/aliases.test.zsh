# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for inc/aliases.zsh, lib/aliases.zsh and functions/ds

setopt extendedglob
zmodload zsh/zpty

local sandbox=$(mktemp -d)
local stubs=$sandbox/bin name out chunk
mkdir -p $stubs $sandbox/dir

## alias_if

alias_if zsh al_test='zsh -f' 'al_two=a b'
assert_eq "$status|${aliases[al_test]}|${aliases[al_two]}" "0|zsh -f|a b" "alias_if defines all aliases"
assert_rc 1 alias_if no_such_command_x al_none=x
assert_eq "${+aliases[al_none]}" 0 "alias_if: no alias without the command"
assert_rc 2 alias_if zsh
unalias al_test al_two

## ls and cat on a terminal and in a pipe

for name in ls cat eza bat; do
    print -r -- "#!/bin/sh
printf '%s' '$name:'; printf ' <%s>' \"\$@\"; echo" > $stubs/$name
done
chmod +x $stubs/*
print -r -- "source ${(q)REPO_DIR}/tests/run.zsh --lib-only
path=(${(q)stubs} \$path); rehash
source ${(q)REPO_DIR}/inc/aliases.zsh
cd ${(q)sandbox}
eval \"\$1\"
print -r -- '[end]'" > $sandbox/run

# Usage: _al_tty <code>   Runs the code with the aliases on a terminal; sets out
_al_tty() {
    out=""
    zpty al "zsh -f ${(q)sandbox}/run ${(q)1}"
    while zpty -r al chunk 2>/dev/null; do
        out+=$chunk
        [[ $chunk == *'[end]'* ]] && break
    done
    zpty -d al
    out=${${out//$'\r'}%$'\n[end]'*}
}
# Usage: _al_check <code> <expected>
_al_check() { _al_tty $1; assert_eq "$out" "$2" "terminal: $1" }

_al_check 'cat f g' 'bat: <-pp> <f> <g>'
_al_check 'cat -n f' 'cat: <-n> <f>'
_al_check 'cat <<< x' 'cat: <>'
_al_check 'cat f | command -p cat' 'cat: <f>'
_al_check 'bat f' 'bat: <-n> <f>'
_al_check 'ls' 'eza: <--icons> <--group-directories-first> <-->'
_al_check 'ls -la d' 'eza: <--icons> <--all> <--long> <--group-directories-first> <--> <d>'
_al_check 'ls -lt' 'eza: <--icons> <--long> <--sort=modified> <--reverse> <-->'
_al_check 'ls d -ltr' 'eza: <--icons> <--long> <--sort=modified> <--> <d>'
_al_check 'ls -S' 'eza: <--icons> <--sort=size> <--reverse> <-->'
_al_check 'ls -r' 'eza: <--icons> <--group-directories-first> <--reverse> <-->'
_al_check 'ls -- -l' 'eza: <--icons> <--group-directories-first> <--> <-l>'
_al_check 'ls -lZ d' 'ls: <-lZ> <d>'
_al_check 'ls --level 2 d' 'eza: <--icons> <--group-directories-first> <--level> <2> <d>'
_al_check 'ls -la | command -p cat' 'ls: <-la>'
_al_check 'lt d' 'eza: <--icons> <--long> <--sort=modified> <--> <d>'
_al_check 'la' 'eza: <--icons> <--all> <--long> <--group-directories-first> <-->'

## Without eza and bat, the plain commands

rm $stubs/{eza,bat}
print -r -- "path=(${(q)stubs}); rehash
source ${(q)REPO_DIR}/inc/aliases.zsh
print -r -- \"\${aliases[ls]-none} \${aliases[cat]-none} \${aliases[ll]} \${aliases[gst]-none}\"" > $sandbox/bare
out=$(zsh -fc "source ${(q)REPO_DIR}/tests/run.zsh --lib-only; source ${(q)sandbox}/bare" 2>&1)
assert_eq "$out" "none none ls -lh none" "no aliases of missing programs"

## The path alias does not get in the way of the array

out=$(zsh -fc "source ${(q)REPO_DIR}/tests/run.zsh --lib-only; source ${(q)REPO_DIR}/inc/aliases.zsh
eval 'path+=(/al_test); print -r -- \$path[-1]; path=(/a /b); path'" 2>&1)
assert_eq "$out" $'/al_test\n/a\n/b' "path alias and path array"

## Directory aliases

out=$(zsh -fc "source ${(q)REPO_DIR}/tests/run.zsh --lib-only; source ${(q)REPO_DIR}/inc/aliases.zsh
cd ${(q)sandbox}/bin; eval '...'; print -r -- \$PWD" 2>&1)
assert_eq "$out" "${sandbox:h}" "... goes two levels up"

## System-specific aliases

# Usage: _al_os <macos|linux>   Prints the aliases o and flushdns of that system
_al_os() {
    zsh -fc "source ${(q)REPO_DIR}/tests/run.zsh --lib-only
is_macos() { [[ $1 == macos ]] }
is_linux() { [[ $1 == linux ]] }
path=(${(q)stubs} \$path); rehash
source ${(q)REPO_DIR}/inc/aliases.zsh
print -r -- \"\${aliases[o]-none}|\${aliases[flushdns]-none}\"" 2>&1
}
print -r -- '#!/bin/sh' > $stubs/resolvectl
chmod +x $stubs/resolvectl
assert_eq "$(_al_os macos)" "open|sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder" "macOS aliases"
assert_eq "$(_al_os linux)" "none|sudo resolvectl flush-caches" "Linux aliases"

## cal: three months only without arguments

print -r -- '#!/bin/sh
printf "cal:%s\n" "$*"' > $stubs/cal
chmod +x $stubs/cal
out=$(path=($stubs $path); cal_months; cal_months 2026)
assert_eq "$out" $'cal:-3\ncal:2026' "cal_months"

## history: all entries, or the last ones

out=$(zsh -fc "source ${(q)REPO_DIR}/tests/run.zsh --lib-only
fc() { print -r -- \"fc \$*\" }
history_list; history_list 20; history_list -E 5" 2>&1)
assert_eq "$out" $'fc -l 0\nfc -l -20\nfc -l -E 5' "history_list"

## ds: hidden directories too, the largest first

autoload -Uz $REPO_DIR/functions/ds
mkdir -p $sandbox/sizes/{small,.big,'with space'}
ln -s $sandbox $sandbox/sizes/link
head -c 300000 /dev/urandom > $sandbox/sizes/.big/f
head -c 100000 /dev/urandom > "$sandbox/sizes/with space/f"
local -a lines
lines=("${(@f)$(ds $sandbox/sizes 2>&1)}")
lines=(${(@)lines##[[:space:]]#[0-9.]##[[:space:]][A-Za-z]##[[:space:]]##})
assert_eq "${(j:|:)lines}" ".big|with space|small" "ds: names and order"
assert_eq "$(cd $sandbox/sizes/small && ds 2>&1)" "$(printi 'No subdirectories.' 2>&1)" "ds: nothing to show"
assert_rc 0 ds $sandbox/sizes/small
assert_rc 1 ds $sandbox/missing

rm -rf $sandbox
