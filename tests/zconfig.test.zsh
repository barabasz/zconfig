# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for functions/zconfig and lib/user.zsh (the user's configuration)
# Runs with a throw-away HOME; the editor only records which file it was given

setopt extendedglob

local sandbox=$(mktemp -d)
fpath=($REPO_DIR/functions $fpath)
autoload -Uz zconfig
ZDOTDIR=$REPO_DIR ZSH_FUNCS_DIR=$REPO_DIR/functions ZSH_LIB_DIR=${functions_source[printe]:h}
typeset -gA ZFILES ZFILES_TIME ZFILES_START
print -r -- '#!/bin/sh
printf "%s\n" "$1" >> "$EDLOG"' > $sandbox/ed
chmod +x $sandbox/ed
export EDITOR=$sandbox/ed EDLOG=$sandbox/ed.log

# Usage: _zc_reset [<ZCONFDIR>]
# A new empty HOME, and $ZCONFDIR in it unless another one is given
_zc_reset() {
    rm -rf $sandbox/home
    mkdir -p $sandbox/home/.config
    HOME=$sandbox/home ZCONFDIR=${1:-$sandbox/home/.config/zconfig}
    : > $EDLOG
}

# Usage: _zc <args>
# Runs zconfig and prints its output without colors, then its status
_zc() {
    local out
    out=$(zconfig "$@" 2>&1)
    local -i rc=$status
    print -r -- "${out//$'\e'\[[0-9;]#m/}"
    print -r -- "rc=$rc"
}

# Usage: _has <text> <substring>...
# Succeeds when the text contains every substring, taken literally
_has() {
    local text=$1 part
    shift
    for part; do
        [[ $text == *"$part"* ]] || return 1
    done
}

# Usage: _zc_row <status output> <label>
# Prints the row of a file or directory, with runs of spaces squeezed to one
_zc_row() {
    local line
    for line in "${(@f)1}"; do
        [[ $line == "  $2 "* ]] || continue
        print -r -- "${line//  ##/ }"
        return 0
    done
    return 1
}

# zconfig asks before it creates a file with a name the user typed, and only on
# a terminal: _zc_tty runs it in a pseudo-terminal, which gives the answer
zmodload zsh/zpty
print -r -- "source ${(q)REPO_DIR}/tests/run.zsh --lib-only
fpath=(${(q)REPO_DIR}/functions \$fpath)
autoload -Uz zconfig
zconfig \"\$@\"
print -r -- \"rc=\$status\"" > $sandbox/run-zconfig

# Usage: _zc_tty <answer> <args>
# Runs zconfig on a terminal, answers its question if it asks one, and prints
# its output without colors or carriage returns, then its status
_zc_tty() {
    local answer=$1 out="" chunk
    shift
    local -i i asked=0
    zpty zc "HOME=${(q)HOME} ZCONFDIR=${(q)ZCONFDIR} zsh -f ${(q)sandbox}/run-zconfig ${(j: :)${(q)@}}"
    for (( i = 0; i < 200; i++ )); do
        while zpty -rt zc chunk 2>/dev/null; do
            out+=$chunk
        done
        if (( ! asked )) && [[ $out == *"[y/N]"* ]]; then
            zpty -w -n zc $answer
            asked=1
        fi
        [[ $out == *rc=<->* ]] && break
        zselect -t 5
    done
    zpty -d zc
    out=${out//$'\r'/}
    print -r -- "${out//$'\e'\[[0-9;]#m/}"
}

local out
local -a lines

## status without a configuration points to init
_zc_reset
out=$(_zc)
assert_eq "${out[-4,-1]}" "rc=0" "status without ZCONFDIR succeeds"
assert_eq "${${(f)out}[1]}" "User configuration ~/.config/zconfig" "status header without ZCONFDIR"
assert_ok _has "$out" "does not exist" "zconfig init"
assert_fail test -e $ZCONFDIR

## init creates the five settings files and three empty directories, nothing else
out=$(_zc init)
assert_eq "${out##*$'\n'}" "rc=0" "init succeeds"
lines=($ZCONFDIR/**/*(DN:t))
assert_eq "${(oj: :)lines}" "apps functions lib zconfig.zsh zlogin.zsh zlogout.zsh zshenv.zsh zshrc.zsh" "init creates only the settings files and directories"
assert_eq "$(cat $ZCONFDIR/zshrc.zsh)" "$(cat $REPO_DIR/templates/user/zshrc.zsh)" "settings file is its template"
assert_ok _has "$(cat $ZCONFDIR/zconfig.zsh)" "XDG_*, ZDOTDIR and" "cannot be changed"
assert_eq "$(cat $EDLOG)" "" "init opens no editor"
print -r -- mine >| $ZCONFDIR/zshrc.zsh
out=$(_zc init)
assert_ok _has "$out" "nothing to create"
assert_eq "$(cat $ZCONFDIR/zshrc.zsh)" "mine" "init never overwrites a file"

## Every settings command and its alias edits its file
local cmd file
for cmd file in config zconfig zconfig zconfig env zshenv zshenv zshenv rc zshrc zshrc zshrc \
                login zlogin zlogin zlogin logout zlogout zlogout zlogout; do
    _zc_reset
    out=$(_zc $cmd)
    assert_eq "${out##*$'\n'}" "rc=0" "zconfig $cmd succeeds"
    assert_eq "$(cat $EDLOG)" "$ZCONFDIR/$file.zsh" "zconfig $cmd opens $file.zsh"
    assert_eq "$(cat $ZCONFDIR/$file.zsh)" "$(cat $REPO_DIR/templates/user/$file.zsh)" "zconfig $cmd creates $file.zsh from its template"
done

## An existing file is opened as it is
_zc_reset
mkdir -p $ZCONFDIR
print -r -- mine > $ZCONFDIR/zshrc.zsh
out=$(_zc rc)
assert_eq "$(cat $ZCONFDIR/zshrc.zsh)" "mine" "edit never overwrites a file"
assert_eq "$(cat $EDLOG)" "$ZCONFDIR/zshrc.zsh" "edit opens the existing file"
assert_fail _has "$out" "Created"

## Hints: how to apply each kind of change
_zc_reset
assert_ok _has "$(_zc rc)" "Run reload to apply"
assert_ok _has "$(_zc env)" "new terminal"
assert_ok _has "$(_zc_tty y lib x)" "reload_zconfig"
assert_ok _has "$(_zc_tty y function y)" "reload_zconfig"
assert_ok _has "$(_zc_tty y app z)" "Run reload to apply"
assert_ok _has "$(_zc logout)" "login shell exits"

## function, app and lib create files from their templates, which are valid zsh
_zc_reset
out=$(_zc_tty y function hello)
assert_ok _has "$out" "rc=0"
file=$ZCONFDIR/functions/hello
assert_eq "$(cat $EDLOG)" "$file" "function opens the new file"
assert_fail _has "$(cat $file)" "@NAME@"
assert_fail _has "$(cat $file)" "@DATE@"
local today=${(%):-%D{%Y-%m-%d}}
assert_ok _has "$(cat $file)" "[created]=\"$today\"" "# hello: one-line"
assert_ok zsh -n $file
assert_eq "$(fpath=($ZCONFDIR/functions $fpath); autoload -Uz hello; hello)" "Hello from hello" "function template runs"
assert_eq "$(fpath=($ZCONFDIR/functions $fpath); autoload -Uz hello; hello --help 2>&1 | head -1)" "hello - One-line description" "function template has --help"
_zc_tty y app fzf.zsh >/dev/null
assert_ok test -f $ZCONFDIR/apps/fzf.zsh
assert_ok _has "$(cat $ZCONFDIR/apps/fzf.zsh)" $'\nis_installed fzf || return' "apps/fzf.zsh"
assert_ok zsh -n $ZCONFDIR/apps/fzf.zsh
_zc_tty y lib mylib >/dev/null
assert_ok test -f $ZCONFDIR/lib/mylib.zsh
assert_ok _has "$(cat $ZCONFDIR/lib/mylib.zsh)" "typeset -g"
assert_ok zsh -n $ZCONFDIR/lib/mylib.zsh
for file in $REPO_DIR/templates/user/*.zsh; do
    assert_ok zsh -n $file
done

## Without a name: a list of the files of that kind
out=$(_zc function)
assert_eq "$out" $'hello\nrc=0' "function without a name lists the commands"
out=$(_zc app)
assert_eq "$out" $'fzf.zsh\nrc=0' "app without a name lists the files"
rm -rf $ZCONFDIR/lib
out=$(_zc lib)
assert_ok _has "$out" "No files in ~/.config/zconfig/lib" "zconfig lib <name>"

## A name the user typed is created only after a question
_zc_reset
out=$(_zc_tty y function abc)
assert_ok _has "$out" "Function 'abc' does not exist in ~/.config/zconfig/functions. Create it? [y/N]"
assert_ok _has "$out" "rc=0"
assert_ok test -f $ZCONFDIR/functions/abc
assert_eq "$(cat $EDLOG)" "$ZCONFDIR/functions/abc" "y: the new file is opened"
: > $EDLOG
out=$(_zc_tty n app abc)
assert_ok _has "$out" "App 'abc' does not exist in ~/.config/zconfig/apps. Create it?" "rc=1"
assert_fail test -e $ZCONFDIR/apps/abc.zsh
assert_eq "$(cat $EDLOG)" "" "n: no editor"
out=$(_zc_tty x lib abc)
assert_ok _has "$out" "Library 'abc' does not exist in ~/.config/zconfig/lib." "rc=1"
assert_fail test -e $ZCONFDIR/lib
out=$(_zc lib abc)
assert_ok _has "$out" "Library 'abc' does not exist in ~/.config/zconfig/lib."$'\n'"rc=1"
out=$(_zc function abd)
assert_ok _has "$out" "Function 'abd' does not exist" "rc=1"
assert_fail _has "$out" "[y/N]"
assert_fail test -e $ZCONFDIR/functions/abd
assert_eq "$(cat $EDLOG)" "" "without a terminal: no editor"
# An existing file opens at once, on a terminal or not
out=$(_zc function abc)
assert_ok _has "$out" "rc=0"
out=$(_zc_tty n function abc)
assert_ok _has "$out" "rc=0"
assert_fail _has "$out" "[y/N]"
assert_eq "$(cat $EDLOG)" "$ZCONFDIR/functions/abc"$'\n'"$ZCONFDIR/functions/abc" "an existing file opens without a question"
# Fixed names and init create files without a question
out=$(_zc_tty n rc)
assert_fail _has "$out" "[y/N]"
assert_ok test -f $ZCONFDIR/zshrc.zsh
out=$(_zc_tty n init)
assert_fail _has "$out" "[y/N]"
assert_ok test -d $ZCONFDIR/lib

## Names cannot point outside $ZCONFDIR
_zc_reset
local bad
for bad in ../x a/b _x .x -x 'a b' ''; do
    [[ -z $bad ]] && continue
    out=$(_zc function "$bad")
    assert_fail _has "$out" "rc=0"
    out=$(_zc app "$bad")
    assert_fail _has "$out" "rc=0"
done
assert_eq "$(cat $EDLOG)" "" "a refused name opens no editor"
assert_fail test -e $sandbox/home/.config/x.zsh
assert_fail test -e $sandbox/home/.config/zconfig/functions
out=$(_zc function foo.zsh)
assert_eq "${out##*$'\n'}" "rc=1" "a command name with .zsh is refused"
assert_ok _has "$out" "no extension" "use 'foo'"
out=$(_zc_tty y lib tools.zsh)
assert_ok test -f $ZCONFDIR/lib/tools.zsh
assert_fail test -e $ZCONFDIR/lib/tools.zsh.zsh

## A name zconfig uses is a warning only
_zc_reset
out=$(_zc_tty y function zupdate)
assert_ok _has "$out" "rc=0"
assert_ok _has "$out" "command 'zupdate'" "will not be used"
# The warning comes before the question
assert_ok _has "${out%%"Create it?"*}" "will not be used"
assert_ok test -f $ZCONFDIR/functions/zupdate
out=$(_zc_tty y function get_tilde_path)
assert_ok _has "$out" "lib/ has a function 'get_tilde_path'"
get_user_conflicts >/dev/null
assert_eq "${(oj: :)reply}" "get_tilde_path|lib zupdate|command" "get_user_conflicts lists both"
assert_fail get_user_conflicts hello

## $ZCONFDIR as a symlink: files go to its target, the link stays
_zc_reset $sandbox/home/.config/zconfig
mkdir -p $sandbox/dotfiles/zconfig
ln -s $sandbox/dotfiles/zconfig $ZCONFDIR
_zc_tty y app bat >/dev/null
_zc init >/dev/null
assert_ok test -L $ZCONFDIR
assert_ok test -f $sandbox/dotfiles/zconfig/apps/bat.zsh
assert_ok test -f $sandbox/dotfiles/zconfig/zshrc.zsh
out=$(_zc)
assert_ok _has "$out" "User configuration ~/.config/zconfig → ${sandbox:A}/dotfiles/zconfig"

## Broken symlinks are errors, and stay as they are
rm $ZCONFDIR/zlogin.zsh
ln -s $sandbox/nowhere $ZCONFDIR/zlogin.zsh
out=$(_zc login)
assert_eq "${out##*$'\n'}" "rc=1" "a broken symlink is not edited"
assert_ok _has "$out" "Broken symlink"
assert_ok test -L $ZCONFDIR/zlogin.zsh
_zc_reset $sandbox/home/.config/zconfig
ln -s $sandbox/nowhere $ZCONFDIR
out=$(_zc init)
assert_eq "${out##*$'\n'}" "rc=1" "init fails on a broken ZCONFDIR symlink"
assert_ok test -L $ZCONFDIR

## Wrong commands and arguments
_zc_reset
out=$(_zc foo)
assert_ok _has "$out" "Unknown command: foo"
assert_fail _has "$out" "rc=0"
out=$(_zc rc extra)
assert_eq "${out##*$'\n'}" "rc=1" "a settings command takes no name"
out=$(_zc init extra)
assert_eq "${out##*$'\n'}" "rc=1" "init takes no name"
assert_fail test -e $ZCONFDIR

## status: state of each file, from the tracking of this shell
_zc_reset
_zc init >/dev/null
create_user_file function zupdate >/dev/null
create_user_file lib tools >/dev/null
create_user_file app bat >/dev/null
rm $ZCONFDIR/zlogin.zsh
ZFILES=($ZCONFDIR/zconfig.zsh 1 $ZCONFDIR/zshenv.zsh 0 $ZCONFDIR/lib/tools.zsh 1)
ZFILES_TIME=($ZCONFDIR/zconfig.zsh 1.5 $ZCONFDIR/lib/tools.zsh 0.25)
ZFILES_START=($ZDOTDIR/.zshenv $(( EPOCHREALTIME - 1000 )))
out=$(LC_ALL=C _zc status)
lines=(${(f)out})
assert_eq "${lines[1]}" "User configuration ~/.config/zconfig" "status header"
assert_eq "$(_zc_row "$out" zconfig.zsh)" " zconfig.zsh loaded 1.50 ms" "status: a loaded file and its time"
assert_eq "$(_zc_row "$out" zshenv.zsh)" " zshenv.zsh not loaded (did not finish loading)" "status: a file that failed"
assert_eq "$(_zc_row "$out" zshrc.zsh)" " zshrc.zsh not loaded (created after this shell started)" "status: a file newer than the shell"
assert_eq "$(_zc_row "$out" zlogin.zsh)" " zlogin.zsh missing" "status: a missing file"
assert_eq "$(_zc_row "$out" zlogout.zsh)" " zlogout.zsh exists (loads on logout)" "status: zlogout loads on logout"
assert_eq "$(_zc_row "$out" lib/)" " lib/ 1 library 1 loaded 0.25 ms" "status: lib/ count and time"
assert_eq "$(_zc_row "$out" functions/)" " functions/ 1 function 1 hidden by zconfig: zupdate" "status: hidden commands"
assert_eq "$(_zc_row "$out" apps/)" " apps/ 1 app config 0 loaded (created after this shell started)" "status: apps/ not loaded yet"

# Usage: _zc_columns <status output> <column>
# Prints the distinct offsets at which a column starts, in rows that have it;
# columns are separated by two or more spaces, and the first starts after "  "
_zc_columns() {
    local line
    local -a parts offsets
    for line in "${(@f)1}"; do
        [[ $line == "  "* ]] || continue
        parts=(${(ps:\t:)${line//  ##/$'\t'}})
        (( ${#parts} >= $2 )) || continue
        offsets+=(${line[(i)${(b)parts[$2]}*]})
    done
    print -r -- ${(u)offsets}
}
lines=(${(f)out})
assert_eq "${#${(M)lines:#* }}" 0 "status: no spaces at the end of a line"
local -a offsets
offsets=($(_zc_columns "$out" 2))
assert_eq "${#offsets}" 1 "status: the state column is aligned"
offsets=($(_zc_columns "$out" 3))
assert_eq "${#offsets}" 1 "status: times and reasons start in one column"
offsets=($(_zc_columns "$out" 4))
assert_eq "${#offsets}" 1 "status: directory times are aligned"

# Plural forms, and none for an empty directory
create_user_file lib more >/dev/null
create_user_file function other >/dev/null
create_user_file app other >/dev/null
out=$(LC_ALL=C _zc)
assert_eq "$(_zc_row "$out" lib/)" " lib/ 2 libraries 1 loaded 0.25 ms (created after this shell started)" "status: libraries"
assert_eq "$(_zc_row "$out" functions/)" " functions/ 2 functions 1 hidden by zconfig: zupdate" "status: functions"
assert_eq "$(_zc_row "$out" apps/)" " apps/ 2 app configs 0 loaded (created after this shell started)" "status: app configs"
# Details of different lengths ("10 loaded", "0 loaded") still align the times
for name in l{1..9}; do
    create_user_file lib $name >/dev/null
    ZFILES[$ZCONFDIR/lib/$name.zsh]=1
done
ZFILES[$ZCONFDIR/lib/more.zsh]=1
out=$(LC_ALL=C _zc)
assert_eq "$(_zc_row "$out" lib/)" " lib/ 11 libraries 11 loaded 0.25 ms" "status: many libraries"
offsets=($(_zc_columns "$out" 4))
assert_eq "${#offsets}" 1 "status: times align after details of different lengths"
rm -f $ZCONFDIR/functions/*
out=$(LC_ALL=C _zc)
assert_eq "$(_zc_row "$out" functions/)" " functions/ none" "status: an empty directory is none"
lines=(${(f)out})
assert_eq "${#${(M)lines:#* }}" 0 "status: no spaces at the end of a line with none"
out=$(ZSH_LOAD_APPS=0 LC_ALL=C _zc)
assert_eq "$(_zc_row "$out" apps/)" " apps/ 2 app configs 0 loaded (ZSH_LOAD_APPS=0)" "status: a flag that turns apps/ off"
rm -rf $ZCONFDIR/apps
out=$(LC_ALL=C _zc)
assert_eq "$(_zc_row "$out" apps/)" " apps/ missing" "status: a missing directory"

## get_user_file maps kinds to paths
_zc_reset
assert_eq "$(get_user_file env)" "$ZCONFDIR/zshenv.zsh" "get_user_file env"
assert_eq "$(get_user_file app fzf.zsh)" "$ZCONFDIR/apps/fzf.zsh" "get_user_file app with .zsh"
assert_eq "$(get_user_file function hi)" "$ZCONFDIR/functions/hi" "get_user_file function"
assert_rc 2 get_user_file function
assert_rc 2 get_user_file rc extra
assert_rc 2 get_user_file nothing

## get_tilde_path never uses named directories
assert_eq "$(HOME=/h get_tilde_path /h/.config/zconfig)" "~/.config/zconfig" "get_tilde_path under HOME"
assert_eq "$(HOME=/h get_tilde_path /hx/a)" "/hx/a" "get_tilde_path outside HOME"
assert_eq "$(HOME=/h get_tilde_path /h)" "~" "get_tilde_path of HOME"

rm -rf $sandbox
