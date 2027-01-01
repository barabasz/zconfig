# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for functions/zupdate: zconfig, plugins and package managers, and --check,
# which changes nothing (dotfiles: zsync.test.zsh). A throw-away clone of a
# local bare "remote" stands in for $ZDOTDIR, and stubs for the package managers.

if ! (( $+commands[git] )); then
    print -r -- "SKIP [$T_FILE] git not installed"
    return 0
fi

local tmp=$(mktemp -d)
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
fpath=($REPO_DIR/functions $fpath)
autoload -Uz zupdate

git init -q --bare -b main $tmp/remote.git
git clone -q $tmp/remote.git $tmp/work 2>/dev/null
print a > $tmp/work/file
git -C $tmp/work add file
git -C $tmp/work commit -qm init
git -C $tmp/work push -q origin HEAD:main 2>/dev/null
git clone -q $tmp/remote.git $tmp/zconfig

# Usage: _zu <args>
# Runs zupdate on the test clone, without plugins, and prints its output, then its status
_zu() {
    local out
    out=$(ZDOTDIR=$tmp/zconfig ZSH_PLUGINS_DATA_DIR=$tmp/plugins zupdate "$@" 2>&1)
    local -i rc=$status
    print -r -- "$out"
    print -r -- "rc=$rc"
}

# Usage: _zu_state
# The commit and the working tree of the clone, to see that a check changes nothing
_zu_state() {
    git -C $tmp/zconfig rev-parse HEAD
    git -C $tmp/zconfig status --porcelain
}

local out before

## Up to date
out=$(_zu -c)
assert_eq "${out##*$'\n'}" "rc=0" "check: up to date"
assert_ok eval '[[ $out == *"zconfig is up to date"* ]]'

## Behind: reported, and nothing is pulled
print b >> $tmp/work/file
git -C $tmp/work commit -qam second
git -C $tmp/work push -q origin HEAD:main 2>/dev/null
before=$(_zu_state)
out=$(_zu --check)
assert_eq "${out##*$'\n'}" "rc=1" "check: an update"
assert_ok eval '[[ $out == *"zconfig has an update: 1 new commit"* ]]'
assert_eq "$(_zu_state)" "$before" "check changes nothing"
assert_eq "$(cat $tmp/zconfig/file)" a "check pulls nothing"

## Unreachable remote: unknown, and not up to date
git -C $tmp/zconfig remote set-url origin $tmp/missing.git
out=$(_zu -c)
assert_eq "${out##*$'\n'}" "rc=1" "check: no network"
assert_ok eval '[[ $out == *"zconfig could not be checked: fetch failed"* ]]'
assert_eq "$(_zu_state)" "$before" "check without network changes nothing"
git -C $tmp/zconfig remote set-url origin $tmp/remote.git

## Plugins: listed when outdated, none when there are none
mkdir -p $tmp/plugins
out=$(_zu -c -p)
assert_eq "${out##*$'\n'}" "rc=0" "check plugins: none installed"
assert_ok eval '[[ $out == *"No plugins installed."* && $out != *"up to date"* ]]'
git clone -q $tmp/remote.git $tmp/plugins/demo
git -C $tmp/plugins/demo reset -q --hard HEAD~1
out=$(_zu -c -p)
assert_eq "${out##*$'\n'}" "rc=1" "check plugins: one outdated"
assert_ok eval '[[ $out == *"demo: 1 new commit"*"1 plugin has an update"* ]]'
assert_eq "$(git -C $tmp/plugins/demo rev-list --count HEAD)" 1 "check plugins changes nothing"
git -C $tmp/plugins/demo commit -q --allow-empty -m mine
git clone -q $tmp/remote.git $tmp/plugins/lost
git -C $tmp/plugins/lost remote set-url origin $tmp/missing.git
out=$(_zu -c -p)
assert_ok eval '[[ $out == *"demo: 1 new commit, 1 local commit"*"lost: could not be checked: fetch failed"*"Some plugins could not be checked."* ]]'
# One check needs no summary, more than one do
assert_fail eval '[[ $out == *"see above"* ]]'
out=$(_zu -c -r -p)
assert_ok eval '[[ $out == *"see above"* ]]'
rm -rf $tmp/plugins/lost
rm -rf $tmp/plugins/demo

## Homebrew: the packages that brew outdated lists (brew is a stand-in here)
local saved_brew=${commands[brew]:-}
hash brew=/usr/bin/true
brew() { print -l foo bar }
out=$(_zu -c -b)
assert_eq "${out##*$'\n'}" "rc=1" "check brew: outdated packages"
assert_ok eval '[[ $out == *"Homebrew: 2 outdated packages: foo, bar"* ]]'
brew() { print -l p{1..12} }
out=$(_zu -c -b)
assert_ok eval '[[ $out == *"12 outdated packages: p1, p2, p3, p4, p5, p6, p7, p8, p9, p10, and 2 more."* ]]'
brew() { : }
out=$(_zu -c -b)
assert_eq "${out##*$'\n'}" "rc=0" "check brew: up to date"
unfunction brew
if [[ -n $saved_brew ]]; then
    hash brew=$saved_brew
else
    unhash brew
fi

## The package managers of --system and --all on each system, all of them stand-ins
mkdir -p $tmp/bin $tmp/bin-brew
print -r -- '#!/bin/sh
printf "%s\n" "brew $1" >> "$PM_LOG"
test "$PM_FAIL" != brew' > $tmp/bin-brew/brew
print -r -- '#!/bin/sh
for last in "$@"; do :; done
printf "%s\n" "${0##*/} $last" >> "$PM_LOG"' > $tmp/bin/apt-get
cp $tmp/bin/apt-get $tmp/bin/apt
print -r -- '#!/bin/sh
exec env "$@"' > $tmp/bin/sudo
print -r -- '#!/bin/sh' > $tmp/bin/sync
chmod +x $tmp/bin/* $tmp/bin-brew/*
# Usage: _zu_pm <OSTYPE> <brew: 1|0> <args>
# Sets out, and pms to the managers that ran, in order
_zu_pm() {
    local system=$1 with_brew=$2
    shift 2
    export PM_LOG=$tmp/pm.log
    : > $PM_LOG
    out=$(
        # A link to git, because a real brew can be next to it
        ln -sf $real_git $tmp/bin/git
        path=($tmp/bin /usr/bin /bin)
        (( with_brew )) && path=($tmp/bin-brew $path)
        rehash
        OSTYPE=$system DOTSDIR=$tmp/none
        _apply_system_settings() { : }
        _check_system_settings() { : }
        _zu "$@"
    )
    pms=(${(f)"$(cat $PM_LOG)"})
    pms=(${(u)pms%% *})
}
local real_git=${commands[git]:A} option
local -a pms
for option in -s -a; do
    _zu_pm linux-gnu 1 $option -n
    assert_eq "${out##*$'\n'}:$pms" "rc=0:apt-get brew" "$option on Linux"
    _zu_pm linux-gnu 0 $option -n
    assert_eq "${out##*$'\n'}:$pms" "rc=0:apt-get" "$option on Linux without Homebrew"
    assert_fail eval '[[ $out == *Homebrew* ]]'
    _zu_pm darwin27 0 $option -n
    assert_ok eval '[[ $out == *"Homebrew is not installed."*rc=1 ]]'
    _zu_pm darwin27 0 -c $option
    assert_ok eval '[[ $out == *"Homebrew is not installed."*rc=1 ]]'
    _zu_pm darwin27 1 $option -n
    assert_eq "${out##*$'\n'}:$pms" "rc=0:brew" "$option on macOS"
    # The state of apt depends on the machine, so only what was checked
    _zu_pm linux-gnu 1 -c $option
    assert_ok eval '[[ $out == *"Checking apt packages"*"Homebrew packages are up to date"* ]]'
    _zu_pm linux-gnu 0 -c $option
    assert_ok eval '[[ $out == *"Checking apt packages"* && $out != *Homebrew* ]]'
    _zu_pm darwin27 1 -c $option
    assert_eq "${out##*$'\n'}:$pms" "rc=0:brew" "check $option on macOS"
done
_zu_pm linux-gnu 1 -b
assert_eq "$pms" brew "-b on Linux"
_zu_pm linux-gnu 1 -A
assert_eq "$pms" apt-get "-A on Linux"
_zu_pm linux-gnu 0 -b
assert_eq "${out##*$'\n'}" "rc=1" "-b without Homebrew"
assert_ok eval '[[ $out == *"Homebrew is not installed"* ]]'
PM_FAIL=brew _zu_pm linux-gnu 1 -s
assert_eq "${out##*$'\n'}" "rc=1" "a failure of Homebrew on Linux"

## zupdate -A fails when an apt step fails
print -r -- '#!/bin/sh
for word in "$@"; do test "$word" = "$APT_FAIL" && exit 100; done
exit 0' > $tmp/bin/apt-get
local step
for step in none:0 update:1 upgrade:1 dist-upgrade:1; do
    APT_FAIL=${step%:*} _zu_pm linux-gnu 0 -A
    assert_eq "${out##*$'\n'}" "rc=${step#*:}" "apt-get ${step%:*} fails"
done

## --repo updates zconfig; the old --config is gone
out=$(_zu -r -n)
assert_eq "${out##*$'\n'}" "rc=0" "--repo updates"
assert_eq "$(cat $tmp/zconfig/file)" $'a\nb' "--repo pulls the update"
out=$(_zu --config)
assert_eq "${out##*$'\n'}" "rc=2" "--config is no longer an option"


## A failure of the only step: its own message and the status, without a summary
git -C $tmp/zconfig remote set-url origin $tmp/missing.git
out=$(_zu -r)
assert_eq "${out##*$'\n'}" "rc=1" "one step fails"
assert_ok eval '[[ $out == *"Git pull failed"* && $out != *"completed with"* ]]'
out=$(_zu -r -p)
assert_eq "${out##*$'\n'}" "rc=1" "one of two steps fails"
assert_ok eval '[[ $out == *"No plugins installed."*"completed with 1 error"* ]]'

rm -rf $tmp
unset PM_LOG
unfunction _zu _zu_state _zu_pm
