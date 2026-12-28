# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for functions/zconfig and lib/user.zsh (the user's configuration)
# Runs with a throw-away HOME; the editor only records which file it was given

setopt extendedglob

local sandbox=$(mktemp -d)
fpath=($REPO_DIR/functions $fpath)
autoload -Uz zconfig sysinfo logininfo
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
autoload -Uz zconfig sysinfo logininfo
typeset -gA ZFILES ZFILES_TIME ZFILES_START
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
assert_eq "$(_zc_row "$out" zlogin.zsh)" " zlogin.zsh not created" "status: a file not created, which is normal"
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

# Plural forms, and empty for an empty directory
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
assert_eq "$(_zc_row "$out" functions/)" " functions/ empty" "status: an empty directory is empty"
lines=(${(f)out})
assert_eq "${#${(M)lines:#* }}" 0 "status: no spaces at the end of a line with empty"
out=$(ZSH_LOAD_APPS=0 LC_ALL=C _zc)
assert_eq "$(_zc_row "$out" apps/)" " apps/ 2 app configs 0 loaded (ZSH_LOAD_APPS=0)" "status: a flag that turns apps/ off"
rm -rf $ZCONFDIR/apps
out=$(LC_ALL=C _zc)
assert_eq "$(_zc_row "$out" apps/)" " apps/ not created" "status: a directory not created"

## Every setting in the table of README.md has its default read from inc/zconfig.zsh
local row def
local -a cols readme_rows=(${(M)${(f)"$(cat $REPO_DIR/README.md)"}:#\| \`ZSH_*})
local -A defaults=()
get_zconfig_settings >/dev/null
for row in $reply; do
    defaults[${row%%|*}]=${row#*|}
done
assert_eq "${#reply}" "${#readme_rows}" "get_zconfig_settings reads as many settings as README.md lists"
for row in $readme_rows; do
    cols=("${(@s:|:)row}")
    name=${${${cols[2]## #}%% #}//\`/}
    def=${${${cols[3]## #}%% #}//\`/}
    assert_eq "${defaults[$name]-none}" "$def" "default of $name read from inc/zconfig.zsh"
done
assert_rc 2 get_zconfig_settings extra

## info: only the data of zconfig, as plain text when not on a terminal
_zc_reset
mkdir -p $ZCONFDIR/lib
print -r -- "# mine" > $ZCONFDIR/zshrc.zsh
out=$(SECRET_TOKEN=s3cr3t ZSH_LOAD_KEYS=1 ZSH_LOAD_ALIASES=0 ICO_INFO=$'\e[0;36mi\e[0m' \
      r=$'\e[0;31m' g=$'\e[0;32m' y=$'\e[0;33m' c=$'\e[0;36m' x=$'\e[0m' zconfig info --raw 2>&1)
assert_eq "$status" 0 "info --raw succeeds"
lines=(${(M)${(f)out}:#\[*\]})
assert_eq "${(j: :)lines}" "[zconfig] [system] [locale] [dirs] [environment] [settings] [user] [plugins] [options] [modules]" "info --raw sections"
assert_fail _has "$out" $'\e'
assert_fail _has "$out" SECRET_TOKEN
assert_fail _has "$out" s3cr3t
assert_fail _has "$out" "Logged in as" "This is "
assert_ok _has "$out" $'\nversion: ' $'\nupdate: ' $'\nzsh: ' $'\nLANG: ' "ZCONFDIR: ~/.config/zconfig"$'\n'
assert_ok _has "$out" $'\nZSH_LOAD_KEYS: 1\n' $'\nZSH_LOAD_ALIASES: 0 (default: 1)\n'
assert_ok _has "$out" $'\nzshrc.zsh: ' $'\nlib/: empty\n' $'\nfunctions/: not created\n'
lines=(${(f)${${out#*\[settings\]$'\n'}%%$'\n\n'*}})
get_zconfig_settings >/dev/null
assert_eq "${(j: :)${lines%%:*}}" "${(j: :)${reply%%|*}}" "info --raw lists every setting"
# Numbers are formatted with LC_NUMERIC=C, but the locale section shows the user's value
out=$(LANG=en_US.UTF-8 LC_NUMERIC=pl_PL.UTF-8 zconfig info --raw 2>&1)
assert_ok _has "$out" $'\nLC_NUMERIC: pl_PL.UTF-8\n'
out=$(LANG=en_US.UTF-8 LC_NUMERIC= zconfig info --raw 2>&1)
assert_fail _has "$out" $'\nLC_NUMERIC: '
out=$(LANG=en_US.UTF-8 LC_ALL=de_DE.UTF-8 zconfig info --raw 2>&1)
assert_ok _has "$out" $'\nLC_ALL: de_DE.UTF-8\n'
# ZSH_LOCALE is a setting, shown in that section only
lines=(${(M)${(f)${${out#*\[locale\]$'\n'}%%$'\n\n'*}}:#ZSH_LOCALE*})
assert_eq "${#lines}" "0" "ZSH_LOCALE is not in the locale section"
assert_ok _has "${${out#*\[settings\]}%%$'\n\n'*}" $'\nZSH_LOCALE: '
# On a terminal, LC_* with one value take a line, with the others as exceptions;
# --raw keeps one line each
local -a lc_env=(LANG=en_US.UTF-8 LC_ALL= LC_CTYPE=pl_PL.UTF-8 LC_NUMERIC=pl_PL.UTF-8 LC_TIME=pl_PL.UTF-8
                 LC_COLLATE=C LC_MONETARY= LC_MESSAGES= LC_PAPER= LC_NAME= LC_ADDRESS=
                 LC_TELEPHONE= LC_MEASUREMENT= LC_IDENTIFICATION=)
out=$(export $lc_env; zconfig info 2>&1)
lines=(${${(M)${(f)out}:#  LC_*}:#  LC_ALL *})
assert_eq "${(j:|:)${(@)lines//  ##/ }}" " LC_* pl_PL.UTF-8 (except LC_COLLATE, LC_MONETARY, LC_MESSAGES, LC_PAPER, LC_NAME, LC_ADDRESS, LC_TELEPHONE, LC_MEASUREMENT, LC_IDENTIFICATION)| LC_COLLATE C" "info: shared LC_* values on one line"
out=$(export $lc_env; zconfig info --raw 2>&1)
lines=(${(M)${(f)out}:#LC_*})
assert_eq "${(j:|:)lines}" "LC_ALL: unset|LC_CTYPE: pl_PL.UTF-8|LC_NUMERIC: pl_PL.UTF-8|LC_TIME: pl_PL.UTF-8|LC_COLLATE: C" "info --raw: one line per LC_*"
# --raw names no user, host or IP address, wherever they could come from
local real_host=${HOST%%.*}
local -a ips=(${(f)"$(get_local_ip 2>/dev/null)"})
mkdir -p $sandbox/zcuserq/.config
out=$(HOME=$sandbox/zcuserq USER=zcuserq LOGNAME=zcuserq HOST=zchostq.example.org \
      SSH_CONNECTION="203.0.113.7 51234 198.51.100.9 22" path=($sandbox/zcuserq/bin $path) \
      ZCONFDIR=$sandbox/zcuserq/.config/zconfig zconfig info --raw 2>&1)
assert_ok _has "$out" $'\n[environment]\n' $'\npath:\n  ~/bin (missing)\n'
assert_fail _has "$out" zcuserq
assert_fail _has "$out" zchostq
(( ${#real_host} >= 6 )) && assert_fail _has "$out" $real_host
for line in $ips; do
    [[ -n $line ]] && assert_fail _has "$out" $line
done
lines=(${(M)${(f)out}:#*[0-9]##.[0-9]##.[0-9]##.[0-9]##*})
assert_eq "${(j:|:)lines}" "" "info --raw: no IPv4 address"
out=$(unset ZSH_SYS_INFO; zconfig info --raw 2>&1)
assert_ok _has "$out" $'\nZSH_SYS_INFO: unset (default: 0)\n'
# environment: path and fpath one per line, with marks; ssh only as yes or no
mkdir -p $HOME/bin
out=$(path=($path $HOME/bin $HOME/nowhere /bin $HOME/bin) fpath=($fpath $HOME/bin)
      SSH_CONNECTION="203.0.113.7 51234 198.51.100.9 22" SSH_CLIENT="203.0.113.7 51234 22" \
      HOMEBREW_PREFIX= TMPDIR=$HOME/tmp zconfig info --raw 2>&1)
assert_ok _has "$out" $'\n[environment]\npath:\n  ' $'\n  ~/bin\n' $'\n  ~/bin (duplicate)\n' \
    $'\n  /bin (duplicate)\n' $'\nfpath:\n  ' $'\nssh: yes\n' $'\ntmux: ' $'\nSHLVL: ' \
    $'\nTMPDIR: ~/tmp\n' $'\numask: ' $'\nHOMEBREW_PREFIX: unset\n'
lines=(${(M)${(f)out}:#  *nowhere*})
assert_eq "$lines" "  ~/nowhere (missing)" "a missing directory in path is marked"
# TMPDIR does not exist here: the options are read all the same
assert_ok _has "$out" $'\noptions: ' "extendedglob"
assert_fail _has "$out" mktemp
assert_fail _has "$out" 203.0.113.7
assert_fail _has "$out" 198.51.100.9
assert_fail _has "$out" 51234
assert_fail _has "$out" "$HOME"
assert_fail _has "$out" "${HOME:A}"
out=$(HOMEBREW_PREFIX=/opt/brew zconfig info --raw 2>&1)
lines=(${(M)${(f)out}:#HOMEBREW_PREFIX: *})
assert_eq "$lines" "HOMEBREW_PREFIX: /opt/brew" "HOMEBREW_PREFIX only once, in system"
# A run of three or more directories in one parent takes one line on a terminal;
# --raw, and marked or other directories, keep their own lines
mkdir -p $HOME/fn/{a,b,c,d} $HOME/two/{x,y}
local -a fn_dirs=($HOME/fn/a $HOME/fn/b $HOME/fn/c $HOME/fn/d $HOME/two/x $HOME/two/y
                  $HOME/fn/vendor $HOME/fn/a)
# (zconfig itself must stay loadable: functions/ comes first)
out=$(fpath=($REPO_DIR/functions $fn_dirs); zconfig info 2>&1)
# The indent follows the longest key of the section, which differs by system
lines=(${${(f)out}##[[:space:]]##})
for line in "~/fn/* (4 dirs)" "~/two/x" "~/two/y" "~/fn/vendor (missing)" "~/fn/a (duplicate)"; do
    assert_eq "$(( ${lines[(Ie)$line]} > 0 ))" "1" "fpath on a terminal: $line"
done
# Debian: a tree with subdirectories takes one line, from the first of them
# (vendor-completions, a neighbor in the parent above, stays apart)
local deb=$HOME/usr/share/zsh
local -a deb_sub=(Calendar Chpwd Completion/Base Completion/Unix Completion/Zsh Misc
                  VCS_Info VCS_Info/Backends Zftp Zle)
mkdir -p $deb/vendor-completions $deb/functions/$^deb_sub
out=$(fpath=($REPO_DIR/functions $deb/vendor-functions $deb/vendor-completions $deb/functions/$^deb_sub)
      zconfig info 2>&1)
lines=(${${(f)out}##[[:space:]]##})
for line in "~/usr/share/zsh/vendor-functions (missing)" "~/usr/share/zsh/vendor-completions" \
            "~/usr/share/zsh/functions/** (10 dirs)"; do
    assert_eq "$(( ${lines[(Ie)$line]} > 0 ))" "1" "fpath on Debian: $line"
done
local -a tree=(${(M)lines:#*/functions/*})
assert_eq "${(j:|:)tree}" "~/usr/share/zsh/functions/** (10 dirs)" "fpath on Debian: the tree takes one line"
# path is never folded: its order matters most
out=$(path=($path $HOME/fn/a $HOME/fn/b $HOME/fn/c); zconfig info 2>&1)
lines=(${${(f)out}##[[:space:]]##})
assert_eq "$(( ${lines[(Ie)~/fn/a]} && ${lines[(Ie)~/fn/c]} ))" "1" "path keeps every directory"
out=$(fpath=($REPO_DIR/functions $fn_dirs); zconfig info --raw 2>&1)
assert_ok _has "$out" $'/functions\n  ~/fn/a\n  ~/fn/b\n  ~/fn/c\n  ~/fn/d\n  ~/two/x\n'
assert_fail _has "$out" "dirs)"
# arch: the same name as sysinfo
get_cpu_arch >/dev/null
assert_ok _has "$(zconfig info --raw 2>&1)" $'\narch: '"$REPLY"$'\n'

# No full home path in any mode, e.g. for a value with a path in the middle
out=$(path=($HOME/bin $path) zconfig info 2>&1; path=($HOME/bin $path) zconfig info --raw 2>&1)
assert_fail _has "$out" "$HOME"
assert_fail _has "$out" "${HOME:A}"
assert_ok _has "$out" "~/bin"

# options: those of the calling shell, never the local ones of a function
out=$(setopt globdots; zconfig info --raw 2>&1)
assert_ok _has "$out" $'\noptions: ' $'\nmodules: ' " globdots" "extendedglob" " zsh/parameter"
lines=(${=${${(M)${(f)out}:#options: *}#options: }})
assert_eq "${lines}" "${(o)lines}" "options are sorted"
lines=(${=${${(M)${(f)out}:#modules: *}#modules: }})
assert_eq "${lines}" "${(o)lines}" "modules are sorted"
out=$(zconfig info --raw 2>&1; print -r -- "loaded: ${(j: :)${(@o)${(@k)modules[(R)loaded]}}}")
lines=(${(M)${(f)out}:#(modules|loaded): *})
assert_eq "${lines[1]#*: }" "${lines[2]#*: }" "modules: the loaded ones only"
_zc_localopt() { setopt localoptions globstarshort; }
out=$(_zc_localopt; zconfig info --raw 2>&1)
assert_fail _has "$out" "globstarshort"
_zc_localopt() { setopt localoptions globstarshort; zconfig info --raw }
out=$(_zc_localopt 2>&1)
assert_ok _has "$out" " globstarshort"
unfunction _zc_localopt
# A local option set in zconfig itself, after _fn_init, is not listed
mkdir -p $sandbox/localopt
lines=("${(@f)$(cat $REPO_DIR/functions/zconfig)}")
integer at=${lines[(i)_fn_init *]}
assert_eq "${lines[at]%% *}" "_fn_init" "test copy: _fn_init found"
lines[at]+=$'\nsetopt localoptions globstarshort'
print -rl -- $lines > $sandbox/localopt/zconfig
out=$(unfunction zconfig; fpath=($sandbox/localopt $fpath); autoload -Uz zconfig; zconfig info --raw 2>&1)
assert_ok _has "$out" $'\noptions: ' " extendedglob"
assert_fail _has "$out" "globstarshort"
# Without --raw, but redirected: no colors, and no icon of printi either
out=$(ICO_INFO=$'\e[0;36mi\e[0m' r=$'\e[0;31m' g=$'\e[0;32m' y=$'\e[0;33m' c=$'\e[0;36m' x=$'\e[0m' zconfig info 2>&1)
assert_eq "$status" 0 "info succeeds"
assert_fail _has "$out" $'\e'
assert_ok _has "$out" $'\nSystem\n' $'\nUser configuration\n' "  version  " "run zupdate -c."
assert_fail _has "$out" "Logged in as" "This is "
# On a terminal, it starts with the summary of sysinfo and logininfo
out=$(_zc_tty n info)
assert_ok _has "$out" "This is " "Logged in as " $'\n\nzconfig\n' "rc=0"
assert_eq "${${(f)out}[1]%% *}" "This" "info starts with sysinfo"
# A linked $ZCONFDIR shows its target
mkdir -p $sandbox/home/real
mv $ZCONFDIR/zshrc.zsh $sandbox/home/real/
rm -rf $ZCONFDIR
ln -s $sandbox/home/real $ZCONFDIR
out=$(zconfig info --raw 2>&1)
assert_ok _has "$out" $'\nZCONFDIR: ~/.config/zconfig -> ~/real\n'
rm -f $ZCONFDIR
out=$(zconfig info --raw 2>&1)
assert_ok _has "$out" $'\nZCONFDIR: ~/.config/zconfig (not created)\n' "not created (zconfig init creates it)"
out=$(_zc info extra)
assert_eq "${out##*$'\n'}" "rc=1" "info takes no name"
out=$(_zc status --raw)
assert_eq "${out##*$'\n'}" "rc=2" "--raw works only with info"
assert_ok _has "$out" "--raw works only with info."

## link: $ZCONFDIR becomes a link to a folder, and nothing is removed
local dots=$sandbox/home/dots
# Usage: _zc_dots
# A new HOME with folders to link: one with a settings file, one with functions/, one empty
_zc_dots() {
    _zc_reset
    mkdir -p $dots/zconfig $dots/other/functions $dots/empty
    print -r -- dots > $dots/zconfig/zshrc.zsh
}
_zc_dots
out=$(_zc link)
assert_eq "${out##*$'\n'}" "rc=2" "link needs a folder"
out=$(_zc link $dots/nowhere)
assert_eq "${out##*$'\n'}" "rc=1" "link to a missing folder fails"
assert_ok _has "$out" "does not exist"
print x > $dots/file
out=$(_zc link $dots/file)
assert_eq "${out##*$'\n'}" "rc=1" "link to a file fails"
assert_fail test -L $ZCONFDIR
# No $ZCONFDIR, and no parent directory: created without a question
ZCONFDIR=$sandbox/home/.config/deep/zconfig
out=$(_zc link $dots/zconfig)
assert_eq "${out##*$'\n'}" "rc=0" "link without ZCONFDIR"
assert_eq "${ZCONFDIR:A}" "${dots:A}/zconfig" "link points to the folder"
assert_eq "$(readlink $ZCONFDIR)" "${dots:A}/zconfig" "link target is absolute"
assert_ok _has "$out" "Linked ~/.config/deep/zconfig → ~/dots/zconfig" "Run reload"
# The same link: nothing to do
out=$(_zc link $dots/zconfig/)
assert_eq "${out##*$'\n'}" "rc=0" "link to the same folder"
assert_ok _has "$out" "already links to ~/dots/zconfig"
# Another link: replaced only after yes, and its target stays
out=$(_zc link $dots/other)
assert_eq "${out##*$'\n'}" "rc=1" "replacing a link needs a terminal"
assert_eq "${ZCONFDIR:A}" "${dots:A}/zconfig" "a link is not replaced without a terminal"
out=$(_zc_tty n link $dots/other)
assert_eq "${out##*rc=}" 1 "a link is kept after no"
assert_eq "${ZCONFDIR:A}" "${dots:A}/zconfig" "a link is kept after no (target)"
out=$(_zc_tty y link $dots/other)
assert_eq "${out##*rc=}" 0 "a link is replaced after yes"
assert_ok _has "$out" "is a link to ~/dots/zconfig." "[y/N]"
assert_eq "${ZCONFDIR:A}" "${dots:A}/other" "a link is replaced after yes (target)"
assert_eq "$(cat $dots/zconfig/zshrc.zsh)" dots "the old target stays"
# A folder: moved to a backup after yes, then linked
_zc_dots
mkdir -p $ZCONFDIR
print -r -- mine > $ZCONFDIR/zshrc.zsh
out=$(_zc link $dots/zconfig)
assert_eq "${out##*$'\n'}" "rc=1" "moving a folder needs a terminal"
assert_eq "$(cat $ZCONFDIR/zshrc.zsh)" mine "a folder stays without a terminal"
assert_fail test -L $ZCONFDIR
out=$(_zc_tty n link $dots/zconfig)
assert_eq "${out##*rc=}" 1 "a folder stays after no"
assert_fail test -L $ZCONFDIR
out=$(_zc_tty y link $dots/zconfig)
assert_eq "${out##*rc=}" 0 "a folder is moved after yes"
strftime -s day "%Y-%m-%d" $EPOCHSECONDS
assert_eq "$(cat $ZCONFDIR.bak-$day/zshrc.zsh)" mine "the folder is in the backup"
assert_eq "${ZCONFDIR:A}" "${dots:A}/zconfig" "the folder is replaced by the link"
assert_ok _has "$out" "Your previous configuration is in ~/.config/zconfig.bak-$day."
# A second folder on the same day gets the next backup name
rm $ZCONFDIR
mkdir $ZCONFDIR
print -r -- second > $ZCONFDIR/zshrc.zsh
out=$(_zc_tty y link $dots/zconfig)
assert_eq "$(cat $ZCONFDIR.bak-$day-2/zshrc.zsh)" second "the second backup"
assert_eq "$(cat $ZCONFDIR.bak-$day/zshrc.zsh)" mine "the first backup stays"
# A folder inside $ZCONFDIR would move away with it
_zc_dots
mkdir -p $ZCONFDIR/sub/functions
out=$(_zc_tty y link $ZCONFDIR/sub)
assert_eq "${out##*rc=}" 1 "link to a folder inside ZCONFDIR fails"
assert_fail test -L $ZCONFDIR
# A folder without any file of a user configuration: probably a wrong path
_zc_dots
out=$(_zc link $dots/empty)
assert_eq "${out##*$'\n'}" "rc=1" "a folder without user files needs a terminal"
assert_ok _has "$out" "probably a wrong path"
assert_fail test -e $ZCONFDIR
out=$(_zc_tty n link $dots/empty)
assert_eq "${out##*rc=}" 1 "a folder without user files: no"
assert_fail test -e $ZCONFDIR
out=$(_zc_tty y link $dots/empty)
assert_eq "${out##*rc=}" 0 "a folder without user files: yes"
assert_eq "${ZCONFDIR:A}" "${dots:A}/empty" "a folder without user files is linked after yes"
# A plain file in place of $ZCONFDIR is left alone
_zc_dots
print x > $ZCONFDIR
out=$(_zc link $dots/zconfig)
assert_eq "${out##*$'\n'}" "rc=1" "a file in place of ZCONFDIR"
assert_eq "$(cat $ZCONFDIR)" x "the file stays"

## is_user_config_dir
assert_ok is_user_config_dir $dots/zconfig
assert_ok is_user_config_dir $dots/other
assert_fail is_user_config_dir $dots/empty
assert_fail is_user_config_dir $dots/nowhere
assert_rc 2 is_user_config_dir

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
ln -s $sandbox $sandbox-link
assert_eq "$(HOME=$sandbox-link get_tilde_path ${sandbox:A}/x)" "~/x" "get_tilde_path of a resolved path when HOME is a link"
rm $sandbox-link

## get_tilde_text: every whole home path in a text
assert_eq "$(HOME=/h get_tilde_text '/h/a -> /h/b')" "~/a -> ~/b" "get_tilde_text: several paths"
assert_eq "$(HOME=/h get_tilde_text 'in /h, and (/h)')" "in ~, and (~)" "get_tilde_text: home itself"
assert_eq "$(HOME=/h get_tilde_text '/hx/a /h.bak /h-old')" "/hx/a /h.bak /h-old" "get_tilde_text: other paths stay"
assert_eq "$(HOME=/h get_tilde_text $'/h/a\n/h/b')" $'~/a\n~/b' "get_tilde_text: lines"
assert_eq "$(HOME=/ get_tilde_text '/a')" "/a" "get_tilde_text: HOME=/ changes nothing"
assert_rc 2 get_tilde_text
assert_rc 2 get_tilde_text a b

rm -rf $sandbox
