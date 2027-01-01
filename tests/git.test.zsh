# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for lib/git.zsh (repository discovery, parallel fetch, status parsing)
# Builds throw-away repositories with a local bare "remote" in a temp directory

if ! (( $+commands[git] )); then
    print -r -- "SKIP [$T_FILE] git not installed"
    return 0
fi

local tmp=${TMPDIR:-/tmp}/zconfig-git-test.$$
rm -rf $tmp && mkdir -p $tmp/remotes $tmp/work $tmp/gh
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

# Create a bare remote with one commit on main and clone it to $tmp/gh/<name>
_mkrepo() {
    git init -q --bare -b main $tmp/remotes/$1.git
    git clone -q $tmp/remotes/$1.git $tmp/work/$1 2>/dev/null
    git -C $tmp/work/$1 checkout -q -b main 2>/dev/null
    print a > $tmp/work/$1/file
    git -C $tmp/work/$1 add file
    git -C $tmp/work/$1 commit -qm init
    git -C $tmp/work/$1 push -q origin main 2>/dev/null
    git clone -q $tmp/remotes/$1.git $tmp/gh/$1
}
# Commit in the "other" clone and push, so the tested clone is behind
_remote_commit() {
    print r >> $tmp/work/$1/file
    git -C $tmp/work/$1 commit -qam remote
    git -C $tmp/work/$1 push -q origin main 2>/dev/null
}
# Commit locally in the tested clone (not pushed)
_local_commit() {
    print l > $tmp/gh/$1/local
    git -C $tmp/gh/$1 add local
    git -C $tmp/gh/$1 commit -qm local
}

local name
for name in ahead behind clean diverged dirty noup; do _mkrepo $name; done
_local_commit ahead
_remote_commit behind
_local_commit diverged; _remote_commit diverged
print x >> $tmp/gh/dirty/file
print s > $tmp/gh/dirty/staged && git -C $tmp/gh/dirty add staged
: > $tmp/gh/dirty/.DS_Store
git -C $tmp/gh/noup checkout -q -b feature
# Not repositories: a plain folder, a file, a hidden clone
mkdir $tmp/gh/plain
: > $tmp/gh/.DS_Store
git clone -q $tmp/remotes/clean.git $tmp/gh/.hidden

## is_git_repo
assert_ok is_git_repo $tmp/gh/clean
assert_fail is_git_repo $tmp/gh/plain
assert_fail is_git_repo $tmp/gh/.DS_Store
assert_fail is_git_repo $tmp/missing
assert_rc 2 is_git_repo

## get_git_repos: only real clones, sorted, no hidden dirs or files
get_git_repos $tmp/gh >/dev/null
assert_eq "${(j: :)${(@)reply:t}}" "ahead behind clean dirty diverged noup" "get_git_repos list"
assert_fail get_git_repos $tmp/gh/plain
assert_rc 2 get_git_repos

## get_git_status before fetch: remote changes are not visible yet
get_git_status $tmp/gh/behind >/dev/null
assert_eq "$REPLY" up-to-date "behind (not fetched)"

## fetch_git_repos
get_git_repos $tmp/gh >/dev/null
assert_ok fetch_git_repos $reply
git clone -q $tmp/remotes/clean.git $tmp/gh/broken
git -C $tmp/gh/broken remote set-url origin $tmp/remotes/missing.git
fetch_git_repos $tmp/gh/clean $tmp/gh/broken
assert_eq "$status:${(j: :)${(@)reply:t}}" "1:broken" "fetch_git_repos reports failed repos"
assert_rc 2 fetch_git_repos

## get_git_status after fetch
get_git_status $tmp/gh/clean >/dev/null
assert_eq "$REPLY" up-to-date "clean"
assert_eq "${(j:,:)reply}" "main,origin/main,0,0,0,0,0,0," "clean reply"
get_git_status $tmp/gh/ahead >/dev/null
assert_eq "$REPLY:${reply[3]}:${reply[4]}" "ahead:1:0" "ahead"
get_git_status $tmp/gh/behind >/dev/null
assert_eq "$REPLY:${reply[3]}:${reply[4]}" "behind:0:1" "behind"
get_git_status $tmp/gh/diverged >/dev/null
assert_eq "$REPLY:${reply[3]}:${reply[4]}" "diverged:1:1" "diverged"
get_git_status $tmp/gh/dirty >/dev/null
assert_eq "$REPLY:${reply[5]}:${reply[6]}:${reply[7]}" "up-to-date:1:1:1" "dirty: staged, modified, untracked"
get_git_status $tmp/gh/noup >/dev/null
assert_eq "$REPLY:${reply[1]}" "no-upstream:feature" "no upstream"
assert_eq "$(get_git_status $tmp/gh/clean)" up-to-date "prints the state"

## get_git_root: the repository around a path, by the place of the path itself
mkdir -p $tmp/gh/clean/sub $tmp/noroot
ln -s $tmp/gh/clean $tmp/cleanlink
ln -s $tmp/gh/clean/sub $tmp/noroot/link
assert_eq "$(get_git_root $tmp/gh/clean/sub/nothing)" "${tmp:A}/gh/clean" "get_git_root of a path that does not exist"
assert_eq "$(get_git_root $tmp/cleanlink/sub)" "${tmp:A}/gh/clean" "get_git_root through a link above the path"
assert_fail get_git_root $tmp/noroot/link
assert_fail get_git_root $tmp/gh/clean
assert_rc 2 get_git_root
rmdir $tmp/gh/clean/sub

## get_git_url_id: every way to write one address gives one form
local url
for url in https://github.com/Me/Dots https://github.com/me/dots.git https://github.com/me/dots/ git@github.com:me/dots.git \
           ssh://git@github.com/me/dots.git ssh://git@ssh.github.com:443/me/dots https://me:secret@github.com/me/dots.git; do
    assert_eq "$(get_git_url_id $url)" "github.com/me/dots" "get_git_url_id $url"
done
for url in https://example.com/Me/Dots.git git@example.com:me/dots.git file:///srv/dots.git \
           https://github.com.example.com/me/dots https://notgithub.com/me/dots; do
    assert_eq "$(get_git_url_id $url)" "$url" "get_git_url_id leaves $url"
done
assert_eq "$(cd $tmp && get_git_url_id gh/../gh/clean/)" "${tmp:A}/gh/clean" "get_git_url_id of a relative path"
assert_rc 2 get_git_url_id
assert_eq "$(hide_url_credentials "a 'https://me:p@ss@h.example/x' b ssh://git@h/y c@d")" \
    "a 'https://h.example/x' b ssh://h/y c@d" "hide_url_credentials"
assert_rc 2 hide_url_credentials

## get_git_update: the data of the last fetch, or a new fetch with -f
get_git_update $tmp/gh/clean >/dev/null
assert_eq "$status:$REPLY" "0:current" "get_git_update current"
assert_ok test -n "${reply[4]}"
assert_eq "$(get_git_update $tmp/gh/behind)" "behind 1" "get_git_update behind (prints)"
get_git_update $tmp/gh/ahead >/dev/null
assert_eq "$status:$REPLY:${reply[2]}" "1:ahead 1:1" "get_git_update ahead"
get_git_update $tmp/gh/diverged >/dev/null
assert_eq "$REPLY:${reply[2]}:${reply[3]}" "diverged 1 1:1:1" "get_git_update diverged"
get_git_update $tmp/gh/noup >/dev/null
assert_eq "$status:$REPLY:${reply[5]}" "1:unknown:no upstream branch" "get_git_update without upstream"
get_git_update $tmp/gh/plain >/dev/null
assert_eq "$REPLY:${reply[5]}:${reply[4]}" "unknown:not a git repository:" "get_git_update outside a repository"
# Before any fetch, the time of the clone: the upstream ref it wrote
git clone -q $tmp/remotes/clean.git $tmp/fresh
assert_fail test -e $tmp/fresh/.git/FETCH_HEAD
touch -t 202001020304 $tmp/fresh/.git/packed-refs
get_git_update $tmp/fresh >/dev/null
assert_eq "$REPLY:$(strftime %Y%m%d%H%M ${reply[4]:-0})" "current:202001020304" "get_git_update: a fresh clone dates from the clone"
git -C $tmp/fresh fetch -q
touch -t 202101020304 $tmp/fresh/.git/FETCH_HEAD
get_git_update $tmp/fresh >/dev/null
assert_eq "$(strftime %Y%m%d%H%M ${reply[4]:-0})" "202101020304" "get_git_update: then the last fetch"
get_git_update -f $tmp/gh/broken >/dev/null
assert_eq "$status:$REPLY:${reply[5]}" "1:unknown:fetch failed" "get_git_update -f with an unreachable remote"
assert_rc 2 get_git_update
assert_rc 2 get_git_update -f
assert_rc 2 get_git_update a b
# A new commit on the remote is seen only after a fetch
_remote_commit clean
assert_eq "$(get_git_update $tmp/gh/clean)" current "get_git_update without -f does not fetch"
assert_eq "$(get_git_update -f $tmp/gh/clean)" "behind 1" "get_git_update -f fetches"
assert_eq "$(git -C $tmp/gh/clean rev-list --count HEAD)" 1 "get_git_update -f changes no files"
git -C $tmp/gh/clean pull -q

## outdated_plugins: behind or not checked, never the current ones
mkdir -p $tmp/plugins
git clone -q $tmp/remotes/clean.git $tmp/plugins/fresh
git clone -q $tmp/remotes/clean.git $tmp/plugins/old
git clone -q $tmp/remotes/clean.git $tmp/plugins/lost
git -C $tmp/plugins/old reset -q --hard HEAD~1
git -C $tmp/plugins/lost remote set-url origin $tmp/remotes/missing.git
local plugins_out
plugins_out=$(ZSH_PLUGINS_DATA_DIR=$tmp/plugins outdated_plugins)
assert_eq "$status:$plugins_out" "0:lost: unknown (fetch failed)"$'\n'"old: behind 1" "outdated_plugins lists outdated and unchecked plugins"
ZSH_PLUGINS_DATA_DIR=$tmp/plugins outdated_plugins >/dev/null
assert_eq "${(j: :)reply}" "lost|unknown (fetch failed) old|behind 1" "outdated_plugins sets reply"
rm -rf $tmp/plugins/lost $tmp/plugins/old
assert_fail eval 'ZSH_PLUGINS_DATA_DIR=$tmp/plugins outdated_plugins'
assert_rc 2 outdated_plugins extra

# Upstream branch deleted on the remote
git -C $tmp/gh/clean checkout -q -b tmp
git -C $tmp/gh/clean push -q -u origin tmp 2>/dev/null
git -C $tmp/gh/clean push -q origin --delete tmp 2>/dev/null
git -C $tmp/gh/clean fetch -q --prune
get_git_status $tmp/gh/clean >/dev/null
assert_eq "$REPLY" gone "upstream gone"
git -C $tmp/gh/clean checkout -q main

# Detached HEAD
git -C $tmp/gh/clean checkout -q --detach
get_git_status $tmp/gh/clean >/dev/null
assert_eq "$REPLY" detached "detached HEAD"
git -C $tmp/gh/clean checkout -q main

# Merge conflict in progress (both sides changed the same line)
_mkrepo conflict
_remote_commit conflict
print local > $tmp/gh/conflict/file
git -C $tmp/gh/conflict commit -qam local
git -C $tmp/gh/conflict pull -q --no-rebase --no-edit >/dev/null 2>&1
get_git_status $tmp/gh/conflict >/dev/null
assert_eq "$REPLY:${reply[8]}:${reply[9]}" "diverged:1:merge" "merge conflict"

assert_fail get_git_status $tmp/gh/plain
assert_rc 2 get_git_status

## zgit status (functions/zgit): one line per real repository, with its state
fpath=($REPO_DIR/functions $fpath)
autoload -Uz zgit
local out
out=$(GHDIR=$tmp/gh zgit status -n 2>&1)
assert_eq "$status" 0 "zgit status -n rc"
local -a out_lines=("${(@f)out}")
assert_eq "${#${(@M)out_lines:#*/8  *}}" 8 "zgit status: 8 repositories (no plain/hidden/.DS_Store)"
assert_eq "${#${(@M)out_lines:#*behind*"1 behind (pull needed)"}}" 1 "zgit status: behind"
assert_eq "${#${(@M)out_lines:#*ahead*"1 ahead (push needed)"}}" 1 "zgit status: ahead"
assert_eq "${#${(@M)out_lines:#*dirty*up to date · 1 staged · 1 modified · 1 untracked}}" 1 "zgit status: local changes"
assert_eq "${#${(@M)out_lines:#*conflict*merge in progress · 1 conflicted*}}" 1 "zgit status: conflict"
assert_eq "${#${(@M)out_lines:#*noup*feature*no upstream branch}}" 1 "zgit status: no upstream"
assert_eq "${#${(@M)out_lines:#*broken*}}" 1 "zgit status: broken remote listed"
out=$(GHDIR=$tmp/gh zgit status 2>&1)
assert_eq "$status" 1 "zgit status rc when a fetch fails"
assert_eq "${#${(@M)${(@f)out}:#*broken*fetch failed*}}" 1 "zgit status: fetch failure shown"

## zgit pull: fast-forwards repos that are behind, one line per repository
# A local commit that conflicts with the remote: the rebase must be aborted
_mkrepo rbconf
_remote_commit rbconf
print local > $tmp/gh/rbconf/file
git -C $tmp/gh/rbconf commit -qam local
local rbconf_head=$(git -C $tmp/gh/rbconf rev-parse HEAD)
# Uncommitted change that conflicts with the remote: autostash cannot be restored
_mkrepo stashconf
_remote_commit stashconf
print uncommitted > $tmp/gh/stashconf/file
# A changed file whose name contains "changed" must be listed by -f
_mkrepo fileview
print new > $tmp/work/fileview/changed.txt
git -C $tmp/work/fileview add changed.txt
git -C $tmp/work/fileview commit -qm "add changed.txt"
git -C $tmp/work/fileview push -q origin main 2>/dev/null

out=$(GHDIR=$tmp/gh zgit pull -f 2>&1)
assert_eq "$status" 1 "zgit pull rc when a repository fails"
out_lines=("${(@f)out}")
assert_eq "${#${(@M)out_lines:#*/11  *}}" 11 "zgit pull: one line per repository"
assert_eq "${#${(@M)out_lines:#*behind*updated*"1 commit · 1 file +1 -0"}}" 1 "zgit pull: behind updated"
assert_eq "${#${(@M)out_lines:#*clean*up to date}}" 1 "zgit pull: clean"
assert_eq "${#${(@M)out_lines:#*noup*skipped: no upstream branch}}" 1 "zgit pull: no upstream skipped"
assert_eq "${#${(@M)out_lines:#*broken*fetch failed, skipped}}" 1 "zgit pull: fetch failure"
assert_eq "${#${(@M)out_lines:#*\\n*}}" 0 "zgit pull: no literal \\n"
assert_eq "${#${(@M)out_lines:#*changed.txt*}}" 1 "zgit pull -f: lists changed.txt"

# Rebase conflict: aborted, repository unchanged
assert_eq "${#${(@M)out_lines:#*rbconf*pull failed*rebase aborted*}}" 1 "zgit pull: rebase conflict reported"
assert_eq "$(git -C $tmp/gh/rbconf rev-parse HEAD)" "$rbconf_head" "rebase conflict: HEAD unchanged"
assert_eq "$(git -C $tmp/gh/rbconf status --porcelain)" "" "rebase conflict: clean index and worktree"
get_git_status $tmp/gh/rbconf >/dev/null
assert_eq "$REPLY:${reply[9]}" "diverged:" "rebase conflict: no rebase in progress"

# Autostash conflict: reported as a failure, stash kept
assert_eq "${#${(@M)out_lines:#*stashconf*after autostash*}}" 1 "zgit pull: autostash conflict reported"
assert_eq "$(git -C $tmp/gh/stashconf stash list | wc -l | tr -d ' ')" 1 "autostash conflict: stash kept"

get_git_status $tmp/gh/behind >/dev/null
assert_eq "$REPLY" up-to-date "behind is up to date after zgit pull"

assert_rc 1 env GHDIR=$tmp/gh/plain zsh -fc "source $REPO_DIR/tests/run.zsh --lib-only; fpath=($REPO_DIR/functions \$fpath); autoload -Uz zgit; zgit status -n"

## get_git_version
local vshort=$(git -C $tmp/gh/clean rev-parse --short HEAD)
local vdate=$(git -C $tmp/gh/clean log -1 --format=%cs)
assert_eq "$(get_git_version $tmp/gh/clean)" "$vshort ($vdate)" "get_git_version: untagged repo"
get_git_version $tmp/gh/clean >/dev/null
assert_eq "${reply[1]}|${reply[2]}" "$vshort|$vdate" "get_git_version: sets reply=(ref date)"
git -C $tmp/gh/clean tag v1.2.3
assert_eq "$(get_git_version $tmp/gh/clean)" "v1.2.3 ($vdate)" "get_git_version: exact tag"
_local_commit clean
local vshort2=$(git -C $tmp/gh/clean rev-parse --short HEAD)
assert_eq "$(get_git_version $tmp/gh/clean)" "v1.2.3-1-g$vshort2 ($vdate)" "get_git_version: commit after tag"
assert_fail get_git_version $tmp/gh/plain
assert_fail get_git_version $tmp/missing
assert_rc 2 get_git_version a b

## zgit push-force: only from main, after a confirmation, shows what is lost
_mkrepo force
_remote_commit force
_local_commit force
local force_bare=$tmp/remotes/force.git force_dir=$tmp/gh/force
local remote_head=$(git -C $force_bare rev-parse main)
local force_answer=1 push_out
functions[_saved_confirm]=$functions[confirm]
confirm() { return $force_answer }

# Usage: _push_force
_push_force() { ( cd $force_dir && GHDIR=$tmp/gh zgit push-force 2>&1 ) }

git -C $force_dir checkout -q -b feature
force_answer=0
push_out=$(_push_force)
assert_eq "$status" 1 "push-force: refused outside main"
assert_eq "$(git -C $force_bare rev-parse main)" "$remote_head" "push-force: feature branch does not replace main"
git -C $force_dir checkout -q main

print w > $force_dir/dirty
force_answer=1
push_out=$(_push_force)
assert_eq "$status" 1 "push-force: declined"
assert_eq "${${(M)push_out:#*will be lost*remote*}:+shown}" shown "push-force: lost commits are listed"
assert_eq "$(git -C $force_bare rev-parse main)" "$remote_head" "push-force: nothing pushed when declined"
assert_eq "${${(M)push_out:#*will be committed*dirty*}:+shown}" shown "push-force: local changes are listed"
assert_eq "$(git -C $force_dir status --porcelain)" "?? dirty" "push-force: nothing committed when declined"

# An unfinished merge would be committed with its conflict markers
_mkrepo fmerge
_remote_commit fmerge
print l >> $tmp/gh/fmerge/file
git -C $tmp/gh/fmerge commit -qam local
git -C $tmp/gh/fmerge pull -q --no-rebase --no-edit >/dev/null 2>&1
confirm() { return 0 }
push_out=$(cd $tmp/gh/fmerge && GHDIR=$tmp/gh zgit push-force 2>&1)
assert_eq "$status" 1 "push-force: refused during a merge"
assert_eq "${${(M)push_out:#*merge is in progress*}:+shown}" shown "push-force: merge reported"

# Someone pushes while the question is on the screen
confirm() { _remote_commit force; return 0 }
git -C $tmp/work/force pull -q 2>/dev/null
push_out=$(_push_force)
assert_eq "$status" 1 "push-force: commit that was not shown is protected"

confirm() { return 0 }
push_out=$(_push_force)
assert_eq "$status" 0 "push-force: confirmed"
assert_eq "$(git -C $force_bare rev-parse main)" "$(git -C $force_dir rev-parse HEAD)" "push-force: main replaced"
functions[confirm]=$functions[_saved_confirm]

## zgit push: a repository in the middle of a merge is left alone, a failed push counts
autoload -Uz zcheck
mkdir $tmp/ghpush
_mkrepo pmerge
_remote_commit pmerge
print l > $tmp/gh/pmerge/file
git -C $tmp/gh/pmerge commit -qam local
git -C $tmp/gh/pmerge pull -q --no-rebase --no-edit >/dev/null 2>&1
_mkrepo pok
print new > $tmp/gh/pok/new
mv $tmp/gh/pmerge $tmp/gh/pok $tmp/ghpush
local merge_head=$(git -C $tmp/ghpush/pmerge rev-parse HEAD)
push_out=$(GHDIR=$tmp/ghpush zgit push 2>&1)
assert_eq "$status" 1 "zgit push: rc with a skipped repository"
assert_eq "${${(M)push_out:#*merge is in progress*}:+shown}" shown "zgit push: merge reported"
get_git_status $tmp/ghpush/pmerge >/dev/null
assert_eq "$(git -C $tmp/ghpush/pmerge rev-parse HEAD):${reply[8]}:${reply[9]}" "$merge_head:1:merge" "zgit push: the merge is untouched"
assert_eq "$(git -C $tmp/remotes/pok.git show main:new)" new "zgit push: the others are pushed"
# A conflict without an operation, as after a stash
git -C $tmp/ghpush/pmerge merge --abort
git -C $tmp/work/pok pull -q 2>/dev/null
_remote_commit pok
print local > $tmp/ghpush/pok/file
git -C $tmp/ghpush/pok pull -q --rebase --autostash >/dev/null 2>&1
push_out=$(GHDIR=$tmp/ghpush zgit push 2>&1)
assert_eq "$status:${${(M)push_out:#*1 conflicted file*}:+shown}" 1:shown "zgit push: conflict without an operation"
rm -rf $tmp/ghpush/pmerge
git -C $tmp/ghpush/pok reset -q --hard origin/main
assert_ok env GHDIR=$tmp/ghpush zsh -fc "source $REPO_DIR/tests/run.zsh --lib-only; fpath=($REPO_DIR/functions \$fpath); autoload -Uz zgit; zgit push"
# A refused commit is a failure, not "Everything up-to-date"
print -l '#!/bin/sh' 'echo "refused by the hook" >&2' 'exit 1' > $tmp/ghpush/pok/.git/hooks/pre-commit
chmod +x $tmp/ghpush/pok/.git/hooks/pre-commit
print more > $tmp/ghpush/pok/more
push_out=$(GHDIR=$tmp/ghpush zgit push 2>&1)
assert_eq "$status" 1 "zgit push: rc of a refused commit"
assert_ok eval '[[ $push_out == *"Pushing 1 repository to"*"Commit failed for pok"*"refused by the hook"*"Not pushed: 1 of 1 repository"*"- pok" ]]'
rm $tmp/ghpush/pok/.git/hooks/pre-commit
## zgit reset: after a confirmation, and a repository that is skipped counts
_reset_all() { ( GHDIR=$tmp/ghpush; read() { return 0 }; zgit reset 2>&1 ) }
push_out=$(_reset_all)
assert_eq "$status" 0 "zgit reset"
assert_fail test -e $tmp/ghpush/pok/more
git -C $tmp/ghpush/pok remote set-url origin $tmp/remotes/missing.git
push_out=$(_reset_all)
assert_eq "$status" 1 "zgit reset: rc with a skipped repository"
assert_ok eval '[[ $push_out == *"Not reset: 1 of 1 repository"*"- pok" ]]'
unfunction _reset_all
assert_fail env GHDIR=$tmp/ghpush zsh -fc "source $REPO_DIR/tests/run.zsh --lib-only; fpath=($REPO_DIR/functions \$fpath); autoload -Uz zgit; zgit push"

## zcheck -g: the state of the repository and of the plugins against their remotes
# Usage: _zcheck_git <repo>   Prints the output and the status of zcheck -g
_zcheck_git() {
    ( ZDOTDIR=$1 ZSH_PLUGINS_DATA_DIR=$tmp/zplugins; zcheck -g 2>&1; print "rc=$status" )
}
# Usage: _shows <text> <substring>...
_shows() {
    local text=$1 part
    shift
    for part; do
        [[ $text == *"$part"* ]] || return 1
    done
}
mkdir $tmp/zplugins
_mkrepo zcheck
local zrepo=$tmp/gh/zcheck
assert_ok _shows "$(_zcheck_git $zrepo)" "Repository is clean and up to date" "rc=0"
git -C $zrepo worktree add -q -b wt $tmp/zcheck-wt
git -C $zrepo branch -q --set-upstream-to=origin/main wt
assert_ok _shows "$(_zcheck_git $tmp/zcheck-wt)" "Repository is clean and up to date" "rc=0"
_local_commit zcheck
assert_ok _shows "$(_zcheck_git $zrepo)" "Repository is clean, 1 commit ahead of remote" "rc=0"
_remote_commit zcheck
assert_ok _shows "$(_zcheck_git $zrepo)" "Diverged from remote: 1 ahead, 1 behind" "rc=0"
assert_ok _shows "$(_zcheck_git $tmp/zcheck-wt)" "1 commit behind remote" "rc=0"
git clone -q $zrepo $tmp/zplugins/offline
# A pinned plugin has no upstream on purpose
git clone -q $zrepo $tmp/zplugins/pinned
git -C $tmp/zplugins/pinned checkout -q --detach
git -C $tmp/zplugins/offline remote set-url origin $tmp/remotes/missing.git
git -C $zrepo reset -q --hard origin/main
git -C $zrepo remote set-url origin $tmp/remotes/missing.git
push_out=$(_zcheck_git $zrepo)
assert_ok _shows "$push_out" "Cannot compare with remote: fetch failed" \
    "Plugin 'offline': not loaded, cannot check for updates: fetch failed" " 0 errors" "rc=0"
assert_fail _shows "$push_out" "up to date"
assert_fail _shows "$push_out" "'pinned': not loaded, cannot"

rm -rf $tmp
unfunction _zcheck_git _shows _mkrepo _remote_commit _local_commit _push_force _saved_confirm
