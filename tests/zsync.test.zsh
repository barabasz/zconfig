# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for functions/zsync, and for the dotfiles in functions/zupdate (lib/update.zsh)
# Runs with a throw-away HOME and local bare repositories

if ! (( $+commands[git] )); then
    print -r -- "SKIP [$T_FILE] git not installed"
    return 0
fi

local sandbox=$(mktemp -d)
sandbox=${sandbox:A}
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=$sandbox/gitconfig
unset EMAIL GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
print -l '[user]' 'name = test' 'email = test@example.com' > $GIT_CONFIG_GLOBAL
zmodload zsh/zpty
fpath=($REPO_DIR/functions $fpath)
autoload -Uz zsync zupdate

export HOME=$sandbox/home XDG_CONFIG_HOME=$sandbox/home/.config
export DOTSDIR=$HOME/.dotfiles ZCONFDIR=$HOME/.config/zconfig
local dots=$DOTSDIR work=$sandbox/work remote=$sandbox/remote.git

# zconfig itself: a clone that is up to date
git init -q --bare -b main $sandbox/zc.git
git clone -q $sandbox/zc.git $sandbox/zcwork 2>/dev/null
print a > $sandbox/zcwork/file
git -C $sandbox/zcwork add -A
git -C $sandbox/zcwork commit -qm init
git -C $sandbox/zcwork push -q origin HEAD:main 2>/dev/null
git clone -q $sandbox/zc.git $sandbox/zconfig

# Usage: _dz_reset
# A new remote with a clone in ~/.dotfiles, another clone in $work, and linked settings
_dz_reset() {
    rm -rf $HOME $work $remote
    mkdir -p $HOME/.config
    git init -q --bare -b main $remote
    git clone -q $remote $work 2>/dev/null
    git -C $work checkout -q -b main 2>/dev/null
    mkdir -p $work/zconfig/lib $work/mc
    print one > $work/mc/ini
    print '# rc' > $work/zconfig/zshrc.zsh
    print '# lib' > $work/zconfig/lib/u.zsh
    print 'ignored' > $work/.gitignore
    _dz_push init
    git clone -q $remote $dots
    ln -s $dots/zconfig $ZCONFDIR
}

# Usage: _dz_push <message>   Commits and pushes everything in $work
_dz_push() {
    git -C $work add -A
    git -C $work commit -qm $1
    git -C $work push -q origin HEAD:main 2>/dev/null
}

# reload_zconfig only records its calls here
print -r -- 'reload_zconfig() { print -r -- "RELOAD $*" }' > $sandbox/stub.zsh
source $sandbox/stub.zsh

# Usage: _dz_run <command> <args>
# Runs a command without a terminal and prints its output, then its status
_dz_run() {
    local out
    out=$(ZDOTDIR=$sandbox/zconfig ZSH_PLUGINS_DATA_DIR=$sandbox/plugins "$@" 2>&1 </dev/null)
    local -i rc=$status
    print -r -- "$out"
    print -r -- "rc=$rc"
}
_dz() { _dz_run zsync "$@" }
_du() { _dz_run zupdate "$@" }

print -r -- "source ${(q)REPO_DIR}/tests/run.zsh --lib-only
source ${(q)sandbox}/stub.zsh
fpath=(${(q)REPO_DIR}/functions \$fpath)
autoload -Uz zsync
HOST=box.example.org
export DOTSDIR=\$HOME/.dotfiles ZDOTDIR=${(q)sandbox}/zconfig
zsync \"\$@\"
print -r -- \"rc=\$status\"" > $sandbox/run-zsync

# Usage: _dz_tty <answers> <args>
# Runs zsync on a terminal. Each letter of the answers is for one question;
# $dz_hook, if set, is run once before the first answer.
typeset -g dz_hook=""
_dz_tty() {
    local answers=$1 out="" chunk seen
    shift
    local -i i asked=0
    zpty dz "zsh -f ${(q)sandbox}/run-zsync ${(j: :)${(q)@}}"
    for (( i = 0; i < 400; i++ )); do
        while zpty -rt dz chunk 2>/dev/null; do
            out+=$chunk
        done
        seen=${out//\[y\/N\]/}
        if (( (${#out} - ${#seen}) / 5 > asked && asked < ${#answers} )); then
            (( asked )) || eval $dz_hook
            zpty -w -n dz ${answers[++asked]}
        fi
        [[ $out == *rc=<->* ]] && break
        zselect -t 5
    done
    zpty -d dz
    print -r -- "${out//$'\r'/}"
}

# Usage: _has <text> <substring>...
_has() {
    local text=$1 part
    shift
    for part; do
        [[ $text == *"$part"* ]] || return 1
    done
}

# Usage: _dz_state
# Everything a refused or failed operation must not change
_dz_state() {
    git -C $dots rev-parse HEAD
    git -C $dots status --porcelain -uall
    git -C $dots stash list
    git -C $remote rev-parse main
}

# Usage: _dz_unchanged <description> <expected status> <message> <args>
# Runs without a terminal and expects an error and no change
_dz_unchanged() {
    local before=$(_dz_state)
    out=$(_dz "${@[4,-1]}")
    assert_eq "${out##*$'\n'}" "rc=$2" "$1: status"
    assert_ok _has "$out" "$3"
    assert_eq "$(_dz_state)" "$before" "$1: nothing changed"
}

local out head

## No ~/.dotfiles: zupdate skips it silently, for zsync it is an error
_dz_reset
rm -rf $dots
for out in "" -c; do
    out=$(_du $=out)
    assert_eq "${out##*$'\n'}" "rc=0" "no dotfiles: skipped"
    assert_fail _has "${(L)out}" dotfiles
done
for out in "" -d -c; do
    out=$(_dz $=out)
    assert_eq "${out##*$'\n'}" "rc=1" "no dotfiles: an error"
    assert_ok _has "$out" "zdotfiles <owner/repo>"
done

## A shell without DOTSDIR stops before it builds a path
out=$(unset DOTSDIR; _dz)
assert_eq "${out##*$'\n'}" "rc=1" "DOTSDIR is not set"
assert_ok _has "$out" "open a new terminal"
out=$(unset DOTSDIR; _du -r)
assert_eq "${out##*$'\n'}" "rc=0" "-r does not need DOTSDIR"

## -c with -d is a usage error
out=$(_dz -cd)
assert_eq "${out##*$'\n'}" "rc=2" "-cd"

## zupdate only says what waits in the dotfiles, and -r does not look at them
_dz_reset
out=$(_du)
assert_eq "${out##*$'\n'}" "rc=0" "nothing waits"
assert_ok _has "$out" "Checking zconfig..." "zconfig is already up to date"
# One step needs no summary, and nothing was updated
assert_fail _has "$out" "Finished"
assert_fail _has "$out" $'\n\n'
assert_eq "$(_du -q)" $'\nrc=0' "zupdate -q: silent without news"
assert_fail _has "${(L)out}" dotfiles
print two > $work/mc/ini; _dz_push second
# Only what is known here: zupdate does not connect to the remote of the dotfiles
assert_fail _has "$(_du)" "Dotfiles:"
git -C $dots fetch -q
head=$(_dz_state)
out=$(_du)
assert_eq "${out##*$'\n'}" "rc=0" "a notice is no error"
assert_eq "${${${(f)out}[-2]}#*Dotfiles}" ": 1 new commit. Run zsync -d." "a notice at the end"
print x > $dots/new
out=$(_du)
assert_ok _has "$out" "Dotfiles: 1 new commit, 1 file not committed. Run zsync."
rm $dots/new
out=$(_du -r)
assert_fail _has "${(L)out}" dotfiles
out=$(_du -c)
assert_eq "${out##*$'\n'}" "rc=1" "zupdate -c: an update of the dotfiles"
assert_ok _has "$out" "Dotfiles: 1 new commit. Run zsync -d."
out=$(_du -c -r)
assert_eq "${out##*$'\n'}" "rc=0" "zupdate -cr: only zconfig"
assert_fail _has "${(L)out}" dotfiles
assert_eq "$(_dz_state)" "$head" "zupdate changes no dotfiles"
## Download
out=$(_dz -c)
assert_eq "${out##*$'\n'}" "rc=1" "check: an update"
assert_ok _has "$out" "Dotfiles: 1 new commit. Run zsync -d."
assert_eq "$(cat $dots/mc/ini)" one "check downloads nothing"
out=$(_dz -d)
assert_eq "${out##*$'\n'}" "rc=0" "download"
assert_ok _has "$out" " mc/ini | 2 +-" "1 file changed"
assert_fail _has "$out" RELOAD "Your configuration" "Checking zconfig"
out=$(_dz -d)
assert_ok _has "$out" "Checking dotfiles..." "dotfiles are already up to date"
print three > $work/mc/ini; _dz_push third
out=$(_dz -d)
assert_eq "$(cat $dots/mc/ini)" three "-d updates the dotfiles"
print three3 > $work/mc/ini; _dz_push third3
out=$(_dz -d -q)
assert_fail _has "$out" "mc/ini"
out=$(_dz -d -q)
assert_eq "${out##*$'\n'}" "rc=0" "-q"
assert_fail _has "$out" "already up to date"
assert_eq "$out|$(_dz -q)" $'\nrc=0|\nrc=0' "-q: silent without news"
# -a: with the plugins; the package managers are stand-ins
print four > $work/mc/ini; _dz_push fourth
out=$(update_plugins() { : }; brew() { : }; sudo() { : }; hash brew=/usr/bin/true apt-get=/usr/bin/true; _du -a)
assert_eq "${out##*$'\n'}" "rc=0" "-a"
assert_ok _has "$out" $'\n\n' "Finished without errors."
assert_eq "$(cat $dots/mc/ini)" four "-a updates the dotfiles"
# It never commits or pushes
print mine > $dots/mc/own; git -C $dots add mc/own; git -C $dots commit -qm own; print x > $dots/mc/own2
head=$(_dz_state)
out=$(update_plugins() { : }; brew() { : }; sudo() { : }; hash brew=/usr/bin/true apt-get=/usr/bin/true; _du -a)
assert_eq "$(_dz_state)" "$head" "-a commits and pushes nothing"
git -C $dots reset -q --hard origin/main; rm $dots/mc/own2

## Local changes are counted and kept
print mine > $dots/mc/local; print mine > $dots/mc/other; print x >> $dots/mc/ini
git -C $dots commit -qam local
print x >> $dots/mc/ini
out=$(_dz -d)
assert_eq "${out##*$'\n'}" "rc=0" "local changes are no error"
assert_ok _has "$out" "3 files not committed, 1 commit not pushed" "zsync"
head=$(_dz_state)
out=$(_dz -c)
assert_eq "${out##*$'\n'}" "rc=1" "check: local changes"
assert_ok _has "$out" "3 files not committed, 1 commit not pushed"
assert_eq "$(_dz_state)" "$head" "check changes nothing"

## Different commits, or a file in the way: an error that points to -S
print other > $work/mc/remote; _dz_push remote
_dz_unchanged "diverged" 1 "different commits" -d
_dz_reset
print theirs > $work/mc/ini; _dz_push theirs
print mine > $dots/mc/ini
# pull.rebase and autostash of the user do not change what -d does
git -C $dots config pull.rebase true
git -C $dots config rebase.autostash true
git -C $dots config merge.autostash true
_dz_unchanged "a file in the way" 1 "would overwrite local changes" -d
assert_ok _has "$out" "zsync"

## An unreachable remote is named as the reason
_dz_reset
git -C $dots remote set-url origin https://me:s3cr3t@localhost:1/x.git
_dz_unchanged "no network" 1 "could not be downloaded" -d
assert_ok _has "$out" "localhost"
assert_fail _has "$out" s3cr3t
_dz_unchanged "no network, sync" 1 "Download failed (git fetch)"
assert_fail _has "$out" s3cr3t
_dz_unchanged "no network, check" 1 "could not be checked: fetch failed" -c

## A repository that cannot be updated is left as it is
_dz_reset
rm -rf $dots; ln -s $HOME/gone $dots
out=$(_dz)
assert_eq "${out##*$'\n'}" "rc=1" "broken link"
assert_ok _has "$out" "broken link"
rm $dots; mkdir $dots
out=$(_dz -c)
assert_eq "${out##*$'\n'}" "rc=1" "no repository"
assert_ok _has "$out" "not a git repository"
_dz_reset
git -C $dots branch --unset-upstream
local opt
for opt in "" -c -d; do
    _dz_unchanged "no upstream $opt" 1 "has no upstream" $=opt
done
_dz_reset
git -C $dots checkout -q --detach
_dz_unchanged "detached HEAD" 1 "detached HEAD"
# A rebase started by the user is not aborted
_dz_reset
print theirs > $work/mc/ini; _dz_push theirs
print mine > $dots/mc/ini
git -C $dots commit -qam mine
git -C $dots pull -q --rebase >/dev/null 2>&1
for opt in "" -c -d; do
    _dz_unchanged "a rebase in progress $opt" 1 "rebase is in progress" $=opt
done
assert_ok test -d $dots/.git/rebase-merge

## Settings: one reload for lib/ and functions/, a new shell for the rest
_dz_reset
print '# lib 2' > $work/zconfig/lib/u.zsh; _dz_push lib
out=$(_dz -d)
assert_ok _has "$out" "RELOAD"
assert_fail _has "$out" "Your configuration changed" "Your settings changed"
print '# lib 3' > $work/zconfig/lib/u.zsh; _dz_push lib3
out=$(_dz -d -n)
assert_fail _has "$out" "RELOAD"
assert_ok _has "$out" "run reload_zconfig"
print '# rc 2' > $work/zconfig/zshrc.zsh; _dz_push rc
out=$(_dz -d)
assert_fail _has "$out" "RELOAD"
assert_ok _has "$out" "Your configuration changed: open a new terminal, or run reload"
print '# conf' > $work/zconfig/zconfig.zsh; _dz_push conf
out=$(_dz -d)
assert_ok _has "$out" "Your settings changed: open a new terminal"
# A new functions/ is not in fpath yet; in it, a changed command is reloaded
mkdir $work/zconfig/functions; print 'print hi' > $work/zconfig/functions/hi; _dz_push functions
out=$(_dz -d)
assert_fail _has "$out" "RELOAD"
assert_ok _has "$out" "Your configuration changed"
print 'print hi2' > $work/zconfig/functions/hi; _dz_push hi2
out=$(fpath+=($ZCONFDIR/functions); _dz -d)
assert_ok _has "$out" "RELOAD"
git -C $work mv zconfig/functions/hi zconfig/functions/hello; _dz_push rename
out=$(fpath+=($ZCONFDIR/functions); _dz -d)
assert_ok _has "$out" "RELOAD" "Your configuration changed"
rm $work/zconfig/lib/u.zsh; print x > $work/zconfig/README; _dz_push remove
out=$(_dz -d)
assert_fail _has "$out" "RELOAD"
assert_ok _has "$out" "Your configuration changed"
# Both zconfig and the settings changed: still one reload
print '# lib 4' > $work/zconfig/lib.zsh; mkdir -p $work/zconfig/lib; print '# n' > $work/zconfig/lib/n.zsh; _dz_push both
print b > $sandbox/zcwork/file
git -C $sandbox/zcwork commit -qam b
git -C $sandbox/zcwork push -q origin HEAD:main 2>/dev/null
out=$(_dz -c)
assert_fail _has "$out" "zconfig:"
git -C $sandbox/zconfig fetch -q
out=$(_dz -c)
assert_ok _has "$out" "zconfig: 1 new commit. Run zupdate."
out=$(update_plugins() { : }; brew() { : }; sudo() { : }; hash brew=/usr/bin/true apt-get=/usr/bin/true; _du -a)
assert_eq "${#${(@M)${(@f)out}:#RELOAD*}}" 1 "one reload for both"
# $ZCONFDIR elsewhere: the settings in the repository are not in use
rm $ZCONFDIR; mkdir $ZCONFDIR
print '# n2' > $work/zconfig/lib/n.zsh; _dz_push n2
out=$(_dz -d)
assert_fail _has "$out" "RELOAD"

## Synchronization of a repository that is up to date, or only behind
_dz_reset
_dz_unchanged "sync: up to date" 0 "already up to date"
print two > $work/mc/ini; _dz_push second
out=$(_dz)
assert_eq "${out##*$'\n'}" "rc=0" "sync: fast-forward"
assert_eq "$(cat $dots/mc/ini)" two "sync: fast-forward downloads"
assert_eq "$(git -C $dots log --format=%s -1)" second "sync: fast-forward makes no commit"

## Commits only: joined and pushed without a question, also without a terminal
print three > $work/mc/new; _dz_push third
print mine > $dots/mc/ini
git -C $dots commit -qam mine
git -C $dots tag -a -m t v1
git -C $dots config push.followTags true
out=$(_dz)
assert_eq "${out##*$'\n'}" "rc=0" "sync: commits only"
assert_eq "$(git -C $remote log --format=%s -2 main)" $'mine\nthird' "sync: the commit is on top of the remote one"
assert_eq "$(git -C $remote tag)" "" "sync: no tags are pushed"

## Uncommitted changes: a list and a question
print changed > $dots/mc/ini
rm $dots/zconfig/zshrc.zsh
mkdir -p "$dots/new dir/sub"
print SECRET > "$dots/new dir/sub/file"
print x > $dots/ignored
git -C $dots reset -q
_dz_unchanged "sync: no terminal" 1 "no terminal"
assert_ok _has "$out" "changed  mc/ini" "deleted  zconfig/zshrc.zsh" "new      new dir/sub/file"
assert_fail _has "$out" "not pushed"
git -C $dots -c core.hooksPath=/dev/null commit -q --allow-empty -m waiting
out=$(_dz)
assert_ok _has "$out" "1 commit not pushed yet"
git -C $dots reset -q --soft HEAD~1
git -C $dots reset -q
assert_fail _has "$out" SECRET
assert_fail _has "$out" ignored
head=$(_dz_state)
out=$(_dz_tty n)
assert_eq "${out##*rc=}" 1 "sync: no"
assert_eq "$(_dz_state)" "$head" "sync: no changes nothing"
out=$(_dz_tty y -q)
assert_eq "${out##*rc=}" 0 "sync: yes, with -q"
assert_ok _has "$out" "new      new dir/sub/file" "[y/N]"
assert_eq "$(git -C $remote log --format=%s -1 main)" "Sync from box" "sync: the commit is pushed"
assert_eq "$(git -C $dots status --porcelain)" "" "sync: everything is committed"
assert_eq "$(git -C $remote ls-tree -r --name-only main | grep -c -e ignored -e zshrc.zsh)" 0 "sync: no ignored file, and the deletion"

## A file that appears after the list: a new list and a second question
print a > $dots/first
dz_hook='print b > $dots/second'
out=$(_dz_tty yn)
assert_eq "${out##*rc=}" 1 "a new file: asked again, no"
assert_ok _has "$out" "New files appeared" "new      second"
assert_eq "$(git -C $dots diff --cached --name-only)" "" "a new file: nothing is staged after no"
rm $dots/second
out=$(_dz_tty yy)
assert_eq "${out##*rc=}" 0 "a new file: asked again, yes"
assert_eq "$(git -C $remote ls-tree --name-only main | grep -c -e first -e second)" 2 "a new file: both are pushed"
# Contents may change: no second question
print c > $dots/first
dz_hook='print d > $dots/first'
out=$(_dz_tty y)
assert_eq "${out##*rc=}" 0 "changed contents: no second question"
dz_hook=""

## Without an identity: commands to set one, and no commit
print e > $dots/first
cp $GIT_CONFIG_GLOBAL $sandbox/gitconfig.saved
print -l '[user]' 'name = test' > $GIT_CONFIG_GLOBAL
_dz_unchanged "no identity" 1 "git config --global user.email"
assert_fail _has "$out" "zapp link git"
mkdir $dots/git; print x > $dots/git/config
_dz_unchanged "no identity, git in the dotfiles" 1 "zapp link git"
mkdir $HOME/.config/git; print y > $HOME/.config/git/config
_dz_unchanged "no identity, another git config" 1 "zapp link git"
rm -r $HOME/.config/git; ln -s $dots/git $HOME/.config/git
_dz_unchanged "no identity, git linked" 1 "git config --global user.email"
assert_fail _has "$out" "zapp link git"
rm -r $HOME/.config/git $dots/git
cp $sandbox/gitconfig.saved $GIT_CONFIG_GLOBAL

## A failed push: the commit stays, and downloaded settings are applied
print -l '#!/bin/sh' 'exit 1' > $remote/hooks/pre-receive
chmod +x $remote/hooks/pre-receive
out=$(_dz_tty y)
assert_eq "${out##*rc=}" 1 "failed push"
assert_ok _has "$out" "Push failed"
assert_eq "$(git -C $dots log --format=%s -1)" "Sync from box" "failed push: the commit stays"
rm $remote/hooks/pre-receive
git -C $work pull -q --rebase; print '# n' > $work/zconfig/lib/u.zsh; _dz_push lib
print -l '#!/bin/sh' 'exit 1' > $remote/hooks/pre-receive
chmod +x $remote/hooks/pre-receive
out=$(_dz)
assert_eq "${out##*$'\n'}" "rc=1" "failed push after a download"
assert_ok _has "$out" "Push failed" "RELOAD" "Downloaded from other machines" "zconfig/lib/u.zsh |"
assert_fail _has "$out" "first |"
rm $remote/hooks/pre-receive

## A conflict: the files are named, the rebase is undone, nothing is pushed
_dz_reset
print theirs > $work/mc/ini; _dz_push theirs
print mine > $dots/mc/ini
out=$(_dz_tty y)
assert_eq "${out##*rc=}" 1 "conflict"
assert_ok _has "$out" "conflict with the remote in" "  mc/ini" "git rebase --continue"
assert_eq "$(git -C $dots log --format=%s -1)" "Sync from box" "conflict: the local commit stays"
assert_eq "$(cat $dots/mc/ini)" mine "conflict: the local file stays"
assert_fail test -d $dots/.git/rebase-merge
assert_eq "$(git -C $remote log --format=%s -1 main)" theirs "conflict: nothing is pushed"

unset GIT_CONFIG_GLOBAL GIT_CONFIG_NOSYSTEM
rm -rf $sandbox
