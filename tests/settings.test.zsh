# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for lib/settings.zsh: ZSH_TIMEZONE and ZSH_LOCALE in the system
# The system is a directory ($root), and sudo and its commands are stand-ins, so
# nothing here can change the machine, on Debian and Ubuntu too

local sandbox=$(mktemp -d)
sandbox=${sandbox:A}
export HOME=$sandbox/home
export ZDOTDIR=$REPO_DIR ZCONFDIR=$sandbox/home/.config/zconfig DOTSDIR=$sandbox/home/.dotfiles
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
zmodload zsh/zpty
fpath=($REPO_DIR/functions $fpath)
autoload -Uz zconfig zdotfiles zupdate zsync zcheck

local root=$sandbox/root stubs=$sandbox/stubs
export LOG=$sandbox/log ROOT=$root
_SYSTEM_ROOT=$root
is_debian_based() { return 0 }

## Stand-ins: every call of sudo is one line in $LOG
mkdir -p $stubs
print -r -- '#!/bin/sh
printf "%s\n" "sudo $*" >> "$LOG"
test "$1" = -n && { test -n "$NOPASS" && { printf "sudo: a password is required\n" >&2; exit 1; }; shift; }
exec "$@"' > $stubs/sudo
print -r -- '#!/bin/sh
test -n "$TDFAIL" && { printf "Failed to connect to bus\n" >&2; exit 1; }
ln -sf "$ROOT/usr/share/zoneinfo/$2" "$ROOT/etc/localtime"' > $stubs/timedatectl
print -r -- '#!/bin/sh
cat "$ROOT/locales"' > $stubs/locale
print -r -- '#!/bin/sh
sed -n "s/^ *\([a-z]*_[A-Z]*\)\.UTF-8 UTF-8.*/\1.utf8/p" "$ROOT/etc/locale.gen" > "$ROOT/locales"' > $stubs/locale-gen
print -r -- '#!/bin/sh
test -e "$ROOT/nolocales" || printf "install ok installed"' > $stubs/dpkg-query
print -r -- '#!/bin/sh
mv "$ROOT/nolocales" "$ROOT/installed"; mv "$ROOT/SUPPORTED" "$ROOT/usr/share/i18n/"' > $stubs/apt-get
chmod +x $stubs/*
path=($stubs $path)
rehash

# Usage: _ss_reset [<line of zconfig.zsh>...]
# A system with UTC and en_US only, and the user's file with these lines
_ss_reset() {
    rm -rf "${sandbox:?}"/root "${sandbox:?}"/home
    mkdir -p $root/etc $root/run/systemd/system $root/usr/share/i18n $root/usr/share/zoneinfo/{Etc,Europe,Asia} $ZCONFDIR
    print -n 'TZif utc' > $root/usr/share/zoneinfo/Etc/UTC
    cp $root/usr/share/zoneinfo/Etc/UTC $root/usr/share/zoneinfo/UTC
    print -n 'TZif waw' > $root/usr/share/zoneinfo/Europe/Warsaw
    print -n 'TZif tyo' > $root/usr/share/zoneinfo/Asia/Tokyo
    print 'no zone' > $root/usr/share/zoneinfo/tzdata
    ln -s $root/usr/share/zoneinfo/Etc/UTC $root/etc/localtime
    print -l 'en_US.UTF-8 UTF-8' 'pl_PL.UTF-8 UTF-8' 'pl_PL ISO-8859-2' > $root/usr/share/i18n/SUPPORTED
    print -l '# pl_PL.UTF-8 UTF-8' 'en_US.UTF-8 UTF-8' > $root/etc/locale.gen
    print -l C C.utf8 POSIX en_US.utf8 > $root/locales
    (( ARGC )) && print -rl -- "$@" > $ZCONFDIR/zconfig.zsh
    : > $LOG
}

# Usage: _ss   Applies the settings without a terminal; prints the output and the status
_ss() {
    local out
    out=$(_apply_system_settings 2>&1 </dev/null)
    local -i rc=$status
    [[ -n $out ]] && print -r -- "$out"
    print -r -- "rc=$rc"
}

# Usage: _has <text> <substring>...
_has() {
    local text=$1 part
    shift
    for part; do
        [[ $text == *"$part"* ]] || return 1
    done
}

# Usage: _count <text> <pattern>   Prints the number of lines that match
_count() {
    local -a found=(${(M)${(@f)1}:#${~2}})
    print -r -- ${#found}
}

local out
local zone='ZSH_TIMEZONE=${ZSH_TIMEZONE:-Europe/Warsaw}' loc='export ZSH_LOCALE=${ZSH_LOCALE:-pl_PL.UTF-8}'

## Everything agrees: no output, no sudo. No file means the defaults
_ss_reset
assert_eq "$(_ss)" "rc=0" "defaults: nothing to do"
_ss_reset 'ZSH_LOCALE=en_US.UTF-8' 'ZSH_TIMEZONE=Etc/UTC'
assert_eq "$(_ss)" "rc=0" "settings agree with the system"
_ss_reset 'ZSH_TIMEZONE=UTC'
assert_eq "$(_ss)" "rc=0" "another name of the same zone"
_ss_reset 'ZSH_TIMEZONE='
assert_eq "$(_ss)" "rc=0" "an empty zone keeps that of the system"
assert_eq "$(cat $LOG)" "" "no sudo when nothing differs"

## A difference is put in place, once
_ss_reset $zone $loc
_check_system_settings
assert_eq "$status:${#reply}" "1:2" "both differences are reported"
assert_eq "$(cat $LOG)" "" "a check runs no sudo"
out=$(_ss)
assert_ok _has "$out" "Setting timezone: Etc/UTC → Europe/Warsaw" "Generating locale: pl_PL.UTF-8" "rc=0"
assert_eq "$(readlink $root/etc/localtime)" "$root/usr/share/zoneinfo/Europe/Warsaw" "the zone is set"
assert_ok grep -qx pl_PL.utf8 $root/locales
assert_ok grep -qx en_US.utf8 $root/locales
assert_eq "$(grep -c '^pl_PL.UTF-8 UTF-8$' $root/etc/locale.gen)" 1 "one entry in locale.gen"
assert_ok _has "$(cat $LOG)" "sudo -n timedatectl set-timezone Europe/Warsaw"
assert_fail _has "$(cat $LOG)" update-locale
assert_fail _has "$(cat $LOG)" apt-get
: > $LOG
assert_eq "$(_ss)" "rc=0" "the second run has nothing to do"
assert_eq "$(cat $LOG)" "" "the second run needs no sudo"
# An entry that is active already is not added again
_ss_reset $loc
print 'pl_PL.UTF-8 UTF-8' > $root/etc/locale.gen
out=$(_ss)
assert_eq "$(cat $root/etc/locale.gen)" "pl_PL.UTF-8 UTF-8" "an active entry stays alone"
# A file without an end of the last line
_ss_reset $loc
print -n 'en_US.UTF-8 UTF-8' > $root/etc/locale.gen
out=$(_ss)
assert_ok grep -qx 'en_US.UTF-8 UTF-8' $root/etc/locale.gen
assert_ok grep -qx 'pl_PL.UTF-8 UTF-8' $root/etc/locale.gen

## The package locales is installed only to generate one; it brings the list
_ss_reset $loc
touch $root/nolocales
mv $root/usr/share/i18n/SUPPORTED $root/SUPPORTED
out=$(_ss)
assert_ok _has "$(cat $LOG)" "apt-get install -qq -y locales" "locale-gen"
assert_ok grep -qx pl_PL.utf8 $root/locales
_ss_reset 'ZSH_LOCALE=xx_XX.UTF-8'
touch $root/nolocales
mv $root/usr/share/i18n/SUPPORTED $root/SUPPORTED
out=$(_ss)
assert_ok _has "$out" "not a locale of this system: xx_XX.UTF-8"
assert_fail _has "$(cat $LOG)" locale-gen

## A new value in the file wins over the old one exported by this shell
_ss_reset $zone $loc
out=$(export ZSH_LOCALE=en_US.UTF-8 ZSH_TIMEZONE=Asia/Tokyo; _ss)
assert_ok _has "$out" "→ Europe/Warsaw" "locale: pl_PL.UTF-8"
# Values of this shell alone do nothing
_ss_reset
out=$(export ZSH_LOCALE=pl_PL.UTF-8 ZSH_TIMEZONE=Asia/Tokyo; _ss)
assert_eq "$out" "rc=0" "values of this shell alone do nothing"
# What the file prints is not taken for a value, and its status does not matter
_ss_reset 'print hello; print -u2 hello' $zone 'false'
out=$(_ss)
assert_ok _has "$out" "→ Europe/Warsaw"
assert_fail _has "$out" hello

## A wrong value is a warning, and the other setting is put in place
local value
for value in Europe/Nowhere ../../../etc/passwd /etc/localtime Europe tzdata 'Europe/Warsaw;id' 'a b'; do
    _ss_reset "ZSH_TIMEZONE='$value'" $loc
    out=$(_ss)
    assert_ok _has "$out" "not a time zone of this system: $value" "rc=0"
    assert_eq "$(readlink $root/etc/localtime)" "$root/usr/share/zoneinfo/Etc/UTC" "zone '$value' changes nothing"
    assert_ok grep -qx pl_PL.utf8 $root/locales
done
for value in pl_PL pl_PL.ISO-8859-2 xx_XX.UTF-8 'pl_PL.UTF-8;id' ../x; do
    _ss_reset $zone "ZSH_LOCALE='$value'"
    out=$(_ss)
    assert_ok _has "$out" "ZSH_LOCALE is not a locale" $value "→ Europe/Warsaw" "rc=0"
    assert_fail _has "$(cat $LOG)" locale-gen
done

## A file that cannot be used: a warning and no change
_ss_reset $zone 'if then'
out=$(_ss)
assert_ok _has "$out" "syntax error" "rc=0"
_ss_reset $zone 'exit 0'
out=$(_ss)
assert_ok _has "$out" "could not be loaded" "rc=0"
_ss_reset
ln -s $sandbox/gone $ZCONFDIR/zconfig.zsh
out=$(_ss)
assert_ok _has "$out" "broken link" "rc=0"
_ss_reset
mv $ZCONFDIR $HOME/aside
ln -s $sandbox/gone $ZCONFDIR
out=$(_ss)
assert_ok _has "$out" "broken link" "rc=0"
assert_eq "$(cat $LOG)" "" "no sudo with a file that cannot be used"

## Failures are warnings with the reason, and no password is asked for nothing
_ss_reset $zone $loc
out=$(export NOPASS=1; _ss)
assert_eq "$(_count "$out" "*a password is required*")" 2 "no terminal and no password"
assert_eq "${out##*$'\n'}" "rc=0" "no terminal: status"
assert_eq "$(readlink $root/etc/localtime)" "$root/usr/share/zoneinfo/Etc/UTC" "no terminal: nothing changed"
_ss_reset $zone
out=$(export TDFAIL=1; _ss)
assert_ok _has "$out" "Cannot set the timezone Europe/Warsaw: Failed to connect to bus" "rc=0"
_ss_reset $zone $loc
mv $root/run $root/norun
out=$(_ss)
assert_ok _has "$out" "does not run systemd" "Generating locale" "rc=0"
_ss_reset $zone
out=$(unset 'commands[timedatectl]'; _ss)
assert_ok _has "$out" "does not run systemd"
assert_eq "$(cat $LOG)" "" "no sudo without timedatectl"

## With a terminal sudo may ask
_ss_reset $zone
print -r -- "source ${(q)REPO_DIR}/tests/run.zsh --lib-only
export ZDOTDIR=${(q)REPO_DIR} ZCONFDIR=${(q)ZCONFDIR}
_SYSTEM_ROOT=${(q)root}
is_debian_based() { return 0 }
_apply_system_settings
print done" > $sandbox/on-tty
zpty ss "zsh -f ${(q)sandbox}/on-tty"
zpty -r ss out '*done*'
zpty -d ss
assert_eq "$(cat $LOG)" "sudo timedatectl set-timezone Europe/Warsaw" "sudo without -n on a terminal"

## macOS: nothing is changed or reported
_ss_reset $zone $loc
is_debian_based() { return 1 }
assert_eq "$(_ss)" "rc=0" "macOS: apply"
assert_ok _check_system_settings
assert_eq "$(cat $LOG)" "" "macOS: no sudo"
is_debian_based() { return 0 }

## The commands that bring new settings apply them once
# Usage: _ss_calls <command...>   Prints how many times the settings were applied, and the status
_ss_calls() {
    local out
    out=$(_apply_system_settings() { print APPLY; return 0 }; "$@" 2>&1 </dev/null)
    local -i rc=$status
    print -r -- "$(_count "$out" APPLY) rc=$rc"
}
_ss_reset $zone
mkdir -p $HOME/dots
mv $ZCONFDIR $HOME/dots/zconfig
assert_eq "$(_ss_calls zconfig link $HOME/dots/zconfig)" "1 rc=0" "zconfig link"
_ss_reset $zone
mkdir -p $HOME/dots
cp -R $ZCONFDIR $HOME/dots/zconfig
assert_eq "$(_ss_calls zconfig link $HOME/dots/zconfig)" "0 rc=1" "zconfig link, refused"
assert_eq "$(export EDITOR=true; _ss_calls zconfig config)" "1 rc=0" "zconfig config"
assert_eq "$(export EDITOR=false; _ss_calls zconfig config)" "0 rc=1" "zconfig config, editor fails"
assert_eq "$(export EDITOR=true; _ss_calls zconfig rc)" "0 rc=0" "zconfig rc"
assert_eq "$(_ss_calls zconfig init)" "0 rc=0" "zconfig init"

git -C $HOME/dots init -q -b main
git -C $HOME/dots add -A
git -C $HOME/dots -c user.name=t -c user.email=t@t commit -qm i
git clone -q --bare $HOME/dots $sandbox/dots.git
assert_eq "$(_ss_calls zdotfiles $sandbox/dots.git)" "0 rc=1" "zdotfiles, linking refused"
mv $ZCONFDIR $HOME/aside
assert_eq "$(_ss_calls zdotfiles $sandbox/dots.git)" "1 rc=0" "zdotfiles"
# zconfig itself is a clone that is up to date
git clone -q --bare $HOME/dots $sandbox/zc.git
git clone -q $sandbox/zc.git $sandbox/zc
local opt
for opt in -q -n -d; do
    assert_eq "$(ZDOTDIR=$sandbox/zc; _ss_calls zsync $opt)" "1 rc=0" "zsync $opt"
done
assert_eq "$(ZDOTDIR=$sandbox/zc; _ss_calls zsync -c)" "0 rc=0" "zsync -c"
# An update of zconfig alone brings no settings
for opt in -q -r; do
    assert_eq "$(ZDOTDIR=$sandbox/zc; _ss_calls zupdate $opt)" "0 rc=0" "zupdate $opt"
done
assert_eq "$(ZDOTDIR=$sandbox/zc ZSH_PLUGINS_DATA_DIR=$sandbox/plugins; hash brew=/usr/bin/true apt-get=/usr/bin/true
    update_plugins() { : }; brew() { : }; sudo() { : }; _ss_calls zupdate -a)" "1 rc=0" "zupdate -a"
git -C $DOTSDIR remote set-url origin $sandbox/gone.git
assert_eq "$(ZDOTDIR=$sandbox/zc; _ss_calls zsync)" "0 rc=1" "zsync fails"
git -C $DOTSDIR remote set-url origin $sandbox/dots.git
mv $HOME/.config $HOME/noconfig
ln -s $DOTSDIR $HOME/.config
assert_eq "$(_ss_calls zdotfiles $sandbox/dots.git)" "1 rc=0" "zdotfiles, settings used from the repository"

## A failure does not change the status of the command
_ss_reset $zone $loc
out=$(export EDITOR=true NOPASS=1; zconfig config 2>&1 </dev/null; print "rc=$status")
assert_ok _has "$out" "Cannot set the timezone" "rc=0"

## zcheck, zupdate -c and the start of a shell never run sudo
_ss_reset $zone $loc
# In the clone, and without the plugins of whoever runs the tests: zcheck fetches
ln -s $REPO_DIR/inc $sandbox/zc/inc
out=$(ZDOTDIR=$sandbox/zc ZSH_PLUGINS_DATA_DIR=$sandbox/plugins; zcheck 2>&1 </dev/null)
assert_ok _has "$out" "The system timezone is Etc/UTC, your settings have Europe/Warsaw." "pl_PL.UTF-8 from your settings is not generated"
# It also warns about two copies of the settings
mkdir -p $DOTSDIR/zconfig
out=$(ZDOTDIR=$sandbox/zc ZSH_PLUGINS_DATA_DIR=$sandbox/plugins; zcheck 2>&1 </dev/null)
assert_ok _has "$out" "~/.config/zconfig does not lead to your dotfiles: run zconfig link ~/.dotfiles/zconfig"
mv $ZCONFDIR $HOME/aside
ln -s $DOTSDIR/zconfig $ZCONFDIR
out=$(ZDOTDIR=$sandbox/zc ZSH_PLUGINS_DATA_DIR=$sandbox/plugins; zcheck 2>&1 </dev/null)
assert_fail _has "$out" "does not lead to your dotfiles"
_ss_reset $zone $loc
out=$(ZDOTDIR=$sandbox/zc ZSH_PLUGINS_DATA_DIR=$sandbox/plugins; zcheck 2>&1 </dev/null)
assert_fail _has "$out" "does not lead to your dotfiles"
out=$(ZDOTDIR=$sandbox/zc; zupdate -c 2>&1 </dev/null; print "rc=$status")
assert_ok _has "$out" "The system timezone is Etc/UTC" "rc=1"
print 'export PATH=$STUBS:$PATH' > $ZCONFDIR/zshenv.zsh
ln -s $REPO_DIR/.zshenv $HOME/.zshenv
out=$(env -i HOME=$HOME PATH=$PATH TERM=dumb STUBS=$stubs LOG=$LOG ROOT=$root ZSH_LOAD_PLUGINS=0 \
    zsh -ic 'print -r -- "LC_TIME=$LC_TIME"' 2>&1 </dev/null)
assert_ok _has "$out" "LC_TIME=pl_PL.UTF-8"
assert_eq "$(cat $LOG)" "" "zcheck, zupdate -c and a new shell run no sudo"

## The defaults and the user's choice reach the shell
# Usage: _ss_shell   Prints the locale variables of a new shell
_ss_shell() {
    env -i HOME=$HOME PATH=$PATH zsh -c 'print -r -- "$LC_TIME $LC_MESSAGES [$ZSH_TIMEZONE]"'
}
assert_eq "$(_ss_shell)" "pl_PL.UTF-8 en_US.UTF-8 [Europe/Warsaw]" "settings of the user"
_ss_reset
ln -s $REPO_DIR/.zshenv $HOME/.zshenv
assert_eq "$(_ss_shell)" "en_US.UTF-8 en_US.UTF-8 []" "defaults"

unset GIT_CONFIG_GLOBAL GIT_CONFIG_NOSYSTEM LOG ROOT
rm -rf "${sandbox:?}"
