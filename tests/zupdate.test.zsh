# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for functions/zupdate: --check changes nothing, --repo updates zconfig
# A throw-away clone of a local bare "remote" stands in for $ZDOTDIR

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
assert_ok eval '[[ $out == *"zconfig is up to date"* && $out == *"Everything is up to date."* ]]'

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
git clone -q $tmp/remote.git $tmp/plugins/demo
git -C $tmp/plugins/demo reset -q --hard HEAD~1
out=$(_zu -c -p)
assert_eq "${out##*$'\n'}" "rc=1" "check plugins: one outdated"
assert_ok eval '[[ $out == *"demo: behind 1"* ]]'
assert_eq "$(git -C $tmp/plugins/demo rev-list --count HEAD)" 1 "check plugins changes nothing"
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

## --repo updates zconfig; the old --config is gone
out=$(_zu -r -n)
assert_eq "${out##*$'\n'}" "rc=0" "--repo updates"
assert_eq "$(cat $tmp/zconfig/file)" $'a\nb' "--repo pulls the update"
out=$(_zu --config)
assert_eq "${out##*$'\n'}" "rc=2" "--config is no longer an option"

rm -rf $tmp
unfunction _zu _zu_state
