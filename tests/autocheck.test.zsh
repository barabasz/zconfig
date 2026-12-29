# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for lib/autocheck.zsh: the automatic check for updates
# Runs with throw-away homes, local bare repositories, and a git that records its calls

if ! (( $+commands[git] )) || ! zsystem supports flock; then
    print -r -- "SKIP [$T_FILE] git or flock not available"
    return 0
fi

local sandbox=$(mktemp -d)
[[ -d $sandbox ]] || return 1
sandbox=${sandbox:A}
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=$sandbox/gitconfig
print -l '[user]' 'name = test' 'email = test@example.com' > $GIT_CONFIG_GLOBAL
zmodload zsh/zpty
export ZSH_UPDATE_CHECK_INTERVAL=24 ZSH_DOTFILES_CHECK_INTERVAL=24

# git that writes down what it was asked for; a fetch takes $AC_SLEEP
local calls=$sandbox/calls
mkdir $sandbox/bin
print -r -- "#!/bin/sh
printf '%s\n' \"\$*\" >> ${(q)calls}
case \" \$* \" in *' fetch '*) sleep \${AC_SLEEP:-0} ;; esac
exec ${(q)commands[git]} \"\$@\"" > $sandbox/bin/git
chmod +x $sandbox/bin/git
path=($sandbox/bin $path)

# Usage: _ac_remote <name> <clone>
_ac_remote() {
    git init -q --bare -b main $root/$1.git
    git clone -q $root/$1.git $root/$1.work 2>/dev/null
    git -C $root/$1.work checkout -q -b main 2>/dev/null
    _ac_push $1
    git clone -q $root/$1.git $2
}
# Usage: _ac_push <name>   One new commit in the remote
_ac_push() {
    print -r -- $RANDOM$RANDOM >> $root/$1.work/file
    git -C $root/$1.work add -A
    git -C $root/$1.work commit -qm change
    git -C $root/$1.work push -q origin HEAD:main 2>/dev/null
}
# A new home, without any state. The old one stays until the end of the tests
_ac_home() {
    root=$(mktemp -d $sandbox/root.XXXXXX)
    export HOME=$root/home DOTSDIR=$root/home/.dotfiles ZSH_STATE_DIR=$root/home/.local/state/zsh
    ZDOTDIR=$root/zconfig
    mkdir -p $ZSH_STATE_DIR
}
# The same with new repositories
_ac_reset() {
    _ac_home
    _ac_remote zc $ZDOTDIR
    _ac_remote dots $DOTSDIR
    : > $calls
}
# Usage: _ac_state <name> <last_attempt> <last_success> <pending>
_ac_state() {
    mkdir -p $ZSH_STATE_DIR/updates
    print -l "last_attempt $2" "last_success $3" "pending $4" > $ZSH_STATE_DIR/updates/$1.state
}
# Usage: _ac_get <name> <key>
_ac_get() {
    local -A state
    _autocheck_read $1
    print -r -- ${state[$2]}
}
# Usage: _ac_fetches [repo]   The number of fetches since the last reset
_ac_fetches() { grep -c "${1:-} fetch " $calls }
# What a new shell says; the checks run at once instead of in the background
_ac_shell() {
    (
        _autocheck_start() { local name; for name; do _autocheck_run $name; done }
        _autocheck_precmd 2>&1
    )
}
# Usage: _has <text> <substring>
_has() { [[ $1 == *"$2"* ]] }

local root out now
local -i i

## Intervals
assert_eq "$(ZSH_UPDATE_CHECK_INTERVAL=12; _autocheck_interval zconfig; print $status $REPLY)" "0 12" "interval"
assert_eq "$(ZSH_DOTFILES_CHECK_INTERVAL=0; _autocheck_interval dotfiles; print $status $REPLY)" "0 0" "interval: off"
for out in abc -1 1.5 99999999999999999999 '$(touch x)'; do
    assert_eq "$(ZSH_UPDATE_CHECK_INTERVAL=$out; _autocheck_interval zconfig; print $status $REPLY)" "1 24" "interval: $out"
done

## The state is read as data
_ac_home
mkdir -p $ZSH_STATE_DIR/updates
print -rl 'last_attempt $(touch '$sandbox'/hacked)' 'last_success 99999999999999999999999' 'pending 1' \
    'PATH 5' 'x[$(touch '$sandbox'/hacked)] 1' '' garbage > $ZSH_STATE_DIR/updates/zconfig.state
local -A state
assert_eq "$(_autocheck_read zconfig 2>&1)" "" "state: no errors"
_autocheck_read zconfig
assert_eq "${state[last_attempt]} ${state[last_success]} ${state[pending]} ${#state}" "0 0 1 3" "state: invalid values"
assert_fail test -e $sandbox/hacked

## When a check is due
now=$EPOCHSECONDS
# Usage: _ac_due <last_attempt> <last_success>
_ac_due() { state=(last_attempt $1 last_success $2 pending 0); _autocheck_due zconfig }
assert_ok _ac_due 0 0
assert_fail _ac_due $(( now - 86000 )) $(( now - 86000 ))
assert_ok _ac_due $(( now - 86400 )) $(( now - 86400 ))
assert_fail _ac_due $(( now - 3000 )) 0
assert_ok _ac_due $(( now - 3600 )) 0
assert_ok _ac_due $(( now + 1000 )) $(( now + 1000 ))
ZSH_UPDATE_CHECK_INTERVAL=0
assert_fail _ac_due 0 0
ZSH_UPDATE_CHECK_INTERVAL=24

## The first shell checks, the next one says what was found, once
_ac_reset
_ac_push zc; _ac_push zc; _ac_push dots
print x > $DOTSDIR/new1; print x > $DOTSDIR/new2
assert_eq "$(_ac_shell)" "" "the first shell says nothing"
assert_eq "$(_ac_fetches)" 2 "one fetch of each"
assert_eq "$(_ac_get zconfig pending) $(_ac_get dotfiles pending)" "1 1" "found"
out=$(_ac_shell)
assert_ok _has "$out" "zconfig: 2 new commits (zupdate) · dotfiles: 1 new commit, 2 files not committed (zsync)"
assert_eq "${#${(f)out}}" "${#out}" "one line"
: > $calls
assert_eq "$(_ac_shell)" "" "said once"
assert_eq "$(cat $calls)" "" "an ordinary start does not run git"

## Nothing waits
_ac_reset
_ac_shell >/dev/null
assert_eq "$(_ac_get zconfig pending) $(_ac_get dotfiles pending)" "0 0" "nothing found"
assert_eq "$(_ac_shell)" "" "nothing to say"

## A repository changed by hand after the check
_ac_reset
_ac_push zc; _ac_push dots
_ac_shell >/dev/null
git -C $ZDOTDIR pull -q
out=$(_ac_shell)
assert_ok _has "$out" "dotfiles: 1 new commit (zsync -d)"
assert_fail _has "$out" "zconfig:"

## Turned off: no check, and nothing is said
_ac_reset
_ac_push zc
_ac_state zconfig $now $now 1
out=$(ZSH_UPDATE_CHECK_INTERVAL=0 ZSH_DOTFILES_CHECK_INTERVAL=0; _ac_shell)
assert_eq "$out|$(_ac_fetches)" "|0" "both off"
out=$(ZSH_UPDATE_CHECK_INTERVAL=0; _ac_shell)
assert_eq "$out|$(_ac_fetches)|$(_ac_fetches $DOTSDIR)" "|1|1" "only the dotfiles"
# No dotfiles
_ac_reset
DOTSDIR=$root/none
assert_eq "$(_ac_shell)|$(_ac_fetches)" "|1" "no dotfiles"
assert_fail test -e $ZSH_STATE_DIR/updates/dotfiles.state

## A failure says nothing, and is repeated after an hour
_ac_reset
git -C $ZDOTDIR remote set-url origin $root/gone.git
assert_eq "$(_ac_shell)$(_ac_shell)" "" "a failure is silent"
assert_eq "$(_ac_fetches $ZDOTDIR)" 1 "not repeated at once"
assert_eq "$(_ac_get zconfig last_success)" 0 "no success"
# Without an upstream there is nothing to fetch, but files can wait
_ac_reset
git -C $DOTSDIR branch -q --unset-upstream
print x > $DOTSDIR/new
_ac_shell >/dev/null
assert_eq "$(_ac_fetches $DOTSDIR)" 0 "no upstream"
assert_ok _has "$(_ac_shell)" "dotfiles: 1 file not committed (zsync)"

## No place for the state
_ac_reset
assert_eq "$(ZSH_STATE_DIR=/nonexistent; _ac_shell)|$(_ac_fetches)" "|0" "no state directory"
if (( EUID )); then
    assert_eq "$(ZSH_STATE_DIR=/; _ac_shell)|$(_ac_fetches)" "|0" "a directory of another user"
fi

## Many shells at once: one check, then one message
_ac_reset
_ac_push zc
print -r -- "source ${(q)REPO_DIR}/tests/run.zsh --lib-only
ZDOTDIR=${(q)ZDOTDIR} ZSH_STATE_DIR=${(q)ZSH_STATE_DIR} DOTSDIR=/nonexistent
if [[ \$1 == run ]]; then _autocheck_run zconfig; else _autocheck_precmd 2>&1; fi" > $sandbox/shell.zsh
export AC_SLEEP=1
for (( i = 0; i < 12; i++ )); do zsh -f $sandbox/shell.zsh run & done
wait
assert_eq "$(_ac_fetches)" 1 "12 shells, one check"
unset AC_SLEEP
for (( i = 0; i < 12; i++ )); do zsh -f $sandbox/shell.zsh say > $sandbox/said.$i & done
wait
assert_eq "$(cat $sandbox/said.* | grep -c 'zconfig: 1 new commit')" 1 "12 shells, one message"

## Commands record their fetch, so that the check does not repeat it
fpath=($REPO_DIR/functions $fpath)
autoload -Uz zsync zupdate
_ac_reset
_ac_push dots
_ac_state dotfiles $now $now 1
zupdate -c &>/dev/null
assert_eq "$(_ac_get dotfiles pending)" 0 "zupdate -c: nothing more to say"
assert_ok eval '(( $(_ac_get zconfig last_success) >= now ))'
: > $calls
assert_eq "$(_ac_shell)|$(_ac_fetches)" "|0" "no check after zupdate -c"
_ac_state dotfiles 0 0 0
zsync -d &>/dev/null
assert_ok eval '(( $(_ac_get dotfiles last_success) >= now ))'
# While another shell holds the lock, a command does not wait for it
_ac_state dotfiles 5 5 0
local lock_fd
_autocheck_lock dotfiles
(_autocheck_record dotfiles)
assert_eq "$(_ac_get dotfiles last_success)" 5 "the lock is respected"
zsystem flock -u $lock_fd

## Real shells: only one with a prompt starts a check
# A copy of zconfig with a remote of its own
_ac_home
mkdir $root/zc.work
cp -R $REPO_DIR/{.zshenv,.zshrc,inc,lib,apps,functions} $root/zc.work/
print '*.zwc' > $root/zc.work/.gitignore
git init -q --bare -b main $root/zc.git
git -C $root/zc.work init -q -b main
git -C $root/zc.work remote add origin $root/zc.git
_ac_push zc
git clone -q $root/zc.git $ZDOTDIR
_ac_push zc
ln -s $ZDOTDIR/.zshenv $HOME/.zshenv
: > $calls
local -a env=(env -i HOME=$HOME PATH=$PATH TERM=dumb ZSH_LOAD_PLUGINS=0 ZSH_LOAD_COMPLETION=0
    ZSH_LOAD_APPS=0 GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=$GIT_CONFIG_GLOBAL)
# Usage: _ac_tty [VAR=value...]
# Starts a shell on a terminal, and closes the terminal after its first command
_ac_tty() {
    local out="" chunk
    local -i i
    zpty ac "${(j: :)${(@q)env}} ${(j: :)${(@q)@}} zsh -i"
    zpty -w ac 'print -r -- "rc=$status jobs=${#jobstates} hooks=${(j:,:)precmd_functions}."'
    for (( i = 0; i < 200; i++ )); do
        while zpty -rt ac chunk 2>/dev/null; do out+=$chunk; done
        [[ $out == *"jobs="<->" hooks="* ]] && break
        zselect -t 5
    done
    zpty -d ac
    print -r -- "${out//$'\r'/}"
}
$env zsh -c true
$env zsh -ic true &>/dev/null
$env zsh -lic true &>/dev/null
assert_eq "$(_ac_fetches)" 0 "no check without a prompt"
_ac_tty ZSH_LOAD_LIB=0 >/dev/null
assert_eq "$(_ac_fetches)" 0 "no check without lib/"
# The terminal is closed while git still runs
out=$(_ac_tty AC_SLEEP=1)
assert_ok _has "$out" "rc=0 jobs=0 hooks=."
assert_fail _has "$out" "new commit"
for (( i = 0; i < 100; i++ )); do
    [[ $(_ac_get zconfig pending) == 1 ]] && break
    zselect -t 10
done
assert_eq "$(_ac_get zconfig pending)" 1 "the check outlives its terminal"
assert_ok _has "$(_ac_tty)" "zconfig: 1 new commit"
# An invalid setting is reported, and the default is used
out=$($env ZSH_UPDATE_CHECK_INTERVAL=daily zsh -ic 'zcheck; zinfo -rz' 2>&1)
assert_ok _has "$out" "ZSH_UPDATE_CHECK_INTERVAL is not a number of hours: 24 is used"
assert_fail _has "$out" "ZSH_DOTFILES_CHECK_INTERVAL is not"
assert_ok _has "$out" "check: every 24 h, last 20"
assert_eq "$(git -C $ZDOTDIR status --porcelain)" "" "nothing appears in the code directory"

rm -rf -- "${sandbox:?}"
