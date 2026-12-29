# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for install.sh
# Runs it in bash with a throw-away HOME, a local repository and stand-ins for the
# steps that change the system

local sandbox=$(mktemp -d)
local origin=$sandbox/origin
git init -q $origin
print new > $origin/.zshenv
mkdir -p $origin/inc
print -r -- '# zfiles' > $origin/inc/zfiles.zsh
git -C $origin add -A
git -C $origin -c user.name=t -c user.email=t@t commit -qm init

# The whole installer without its last line, which starts it. The steps that change
# the system are replaced: each only prints its name, and fails when FAIL names it.
sed -e '$d' -e "s|^ZCONFIG_REPO=.*|ZCONFIG_REPO=$origin|" $REPO_DIR/install.sh > $sandbox/installer
assert_eq "$(grep -c "^ZCONFIG_REPO=$origin\$" $sandbox/installer)" 1 "the tests clone a local repository"
assert_eq "$(tail -n 1 $REPO_DIR/install.sh)" "main" "the last line starts the installer"
print -r -- '
detect_os() { OS_TYPE=${OS:-debian}; TOTAL_STEPS=15; }
has_terminal() { [[ -n "$TTY" ]]; }
spin() { shift; "$@" >> "$DEBUGLOG" 2>&1 & SPIN_PID=$!; wait $SPIN_PID; }
step() { echo "STEP $1"; [[ "$FAIL" != "$1" ]]; }
for name in install_sudo init_sudo update_system configure_locales install_core_utils install_git install_homebrew \
            install_extra_utils install_omp set_default_shell; do
    eval "$name() { step $name; }"
done
minimize_login_info() { :; }; post_install_fixes() { :; }; prompt_start_zsh() { echo "STEP start"; }
[[ -n "$BREW" ]] && find_brew() { echo "$BREW"; }
[[ -n "$NOBREW" ]] && find_brew() { return 1; }
eval "$HOOK"
main' >> $sandbox/installer

local home=$sandbox/home zdir=$sandbox/home/.local/share/zconfig conf=$sandbox/home/.config/zconfig
local out today=$(date +%Y-%m-%d)

# Usage: _in_home [<setup>]
# A new HOME, with the commands of the setup run in it
_in_home() {
    rm -rf $home
    mkdir -p $home/.config $home/.local/share
    ( cd $home && export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t HOME=$home
      eval "$1" ) >/dev/null 2>&1
}
# An old installation: a clone with a link, one commit behind
local old='git clone -q '$origin' .local/share/zconfig; ln -s '$zdir'/.zshenv .zshenv; print old > .local/share/zconfig/.git/old'

# Usage: _in <answers, with \n between them> [VAR=value]...
# Runs the installer in the sandbox and prints its output, then its status
# In the timezone of the test, or the dates of backups differ from $today around midnight
_in() {
    local output
    output=$(print -n -- "$1" | env -i HOME=$home USER=${USER:-test} SHELL=/bin/zsh PATH=$PATH TERM=dumb TZ=${TZ:-UTC} \
        GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 "${@[2,-1]}" /bin/bash $sandbox/installer 2>&1)
    local -i rc=$status
    print -r -- "$output"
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

# Usage: _in_clean <description>   Nothing but the installation is left next to it
_in_clean() {
    assert_eq "$(print -rl -- $home/.local/share/*(DN:t) $home/.zshenv.*(DN:t))" "${2-zconfig}" "$1: nothing left behind"
}

## A clean machine: no question, and the hints about the next step
_in_home
out=$(_in "" TTY=1)
assert_eq "${out##*$'\n'}" "rc=0" "clean machine"
assert_eq "$(readlink $home/.zshenv)" "$zdir/.zshenv" "clean machine: ~/.zshenv"
assert_fail _has "$out" "?"
assert_ok _has "$out" "zdotfiles <owner/repo>" "zconfig init"
assert_fail test -e $conf
_in_clean "clean machine"

## An existing installation is replaced, and the old one removed at the end
_in_home $old
out=$(_in "" TTY=1)
assert_eq "${out##*$'\n'}" "rc=0" "replacing the installation"
assert_fail test -e $zdir/.git/old
assert_eq "$(cat $home/.zshenv)" new "replacing the installation: new code"
_in_clean "replacing the installation"
# With INTERACTIVE=1 and "yes" to backups: both are kept
out=$(_in 'y\n' INTERACTIVE=1)
local -a backups=($zdir.bak.*(N/)) links=($home/.zshenv.bak.*(N@))
assert_eq "${#backups} ${#links}" "1 1" "backups in the interactive mode"

## A directory that is not zconfig is never removed, an empty one is replaced
_in_home 'mkdir .local/share/zconfig; print data > .local/share/zconfig/notes'
out=$(_in "")
assert_eq "${out##*$'\n'}" "rc=1" "foreign directory stops the installation"
assert_fail _has "$out" STEP
assert_eq "$(cat $zdir/notes)" "data" "foreign directory is kept"
_in_home 'mkdir .local/share/zconfig'
out=$(_in "")
assert_eq "${out##*$'\n'}" "rc=0" "empty directory is replaced"

## A directory like the old fixed name of the clone belongs to the user
_in_home "$old; mkdir .local/share/zconfig.new; print x > .local/share/zconfig.new/mine"
out=$(_in "")
assert_eq "$(cat $zdir.new/mine)" x "zconfig.new is not touched"

## ~/.zshenv of the user is kept under a free name
_in_home "print mine > .zshenv; print other > .zshenv.bak-$today"
out=$(_in "")
assert_eq "${out##*$'\n'}" "rc=0" "plain ~/.zshenv"
assert_eq "$(cat $home/.zshenv.bak-$today-2)" mine "plain ~/.zshenv is kept"
assert_eq "$(cat $home/.zshenv.bak-$today)" other "an earlier backup is kept"
assert_ok _has "$out" "~/.zshenv.bak-$today-2"

## Work that exists only in the old directory is removed only after "yes"
local commit='print x > new; git add new; git commit -qm work' setup
for setup in $commit "git checkout -qb side; $commit; git checkout -q -" 'print x >> .zshenv; git stash -q' \
             'print x >> .zshenv' 'mkdir -p "a b"; print x > "a b/new"'; do
    _in_home "$old; cd .local/share/zconfig; $setup"
    out=$(_in 'no\n')
    assert_eq "${out##*$'\n'}" "rc=1" "local work, no: $setup"
    # Asked before the first change in the system
    assert_fail _has "$out" STEP
    assert_ok test -e $zdir/.git/old
    out=$(_in 'yes\n')
    assert_eq "${out##*$'\n'}" "rc=0" "local work, yes: $setup"
    assert_fail test -e $zdir/.git/old
done
# A worktree has a .git file
_in_home "git clone -q $origin main; git -C main worktree add -q -b wt $zdir; cd $zdir; $commit"
out=$(_in 'no\n')
assert_eq "${out##*$'\n'}" "rc=1" "worktree with local work"
assert_ok test -e $zdir/new
# Another worktree of the installation loses its repository, so it counts as work
_in_home "$old; git -C $zdir worktree add -q -b wt '$home/my wt'; git -C $zdir worktree add -q -b gone $home/gone; rm -rf $home/gone"
out=$(_in 'no\n')
assert_eq "${out##*$'\n'}" "rc=1" "another worktree, no"
assert_ok _has "$out" "worktree ${home:A}/my wt" "worktree remove"
assert_fail _has "$out" "${home:A}/gone"
assert_fail _has "$out" "worktree ${zdir:A}"$'\n'
assert_eq "$(git -C "$home/my wt" rev-parse --abbrev-ref HEAD)" wt "another worktree, no: it still works"
out=$(_in 'yes\n')
assert_eq "${out##*$'\n'}" "rc=0" "another worktree, yes"
_in_home "$old"
out=$(_in 'yes\n' HOOK='install_omp() { git -C "$ZCONFIG_DIR" worktree add -q -b wt "$HOME/late wt"; }')
assert_eq "${out##*$'\n'}" "rc=1" "a worktree after the question"
assert_ok _has "$out" "/late wt"
# One without files is no reason to ask
_in_home "$old; git -C $zdir worktree add -q -b gone $home/gone; rm -rf $home/gone"
out=$(_in '')
assert_eq "${out##*$'\n'}" "rc=0" "a prunable worktree"
# Work that appears after the answer stops the replacement; changed contents do not
_in_home "$old; print x > .local/share/zconfig/one"
out=$(_in 'yes\n' HOOK='install_omp() { echo y > "$ZCONFIG_DIR/two"; }')
assert_eq "${out##*$'\n'}" "rc=1" "new work after the answer"
assert_ok _has "$out" "file two"
assert_ok test -e $zdir/.git/old
_in_clean "new work after the answer"
_in_home "$old; print x > .local/share/zconfig/one"
out=$(_in 'yes\n' HOOK='install_omp() { echo y > "$ZCONFIG_DIR/one"; }')
assert_eq "${out##*$'\n'}" "rc=0" "changed contents after the answer"
# Without git at the beginning the question comes before the replacement
_in_home "$old; print x > .local/share/zconfig/one"
out=$(_in 'no\n' HOOK='git_usable() { return 1; }')
assert_eq "${out##*$'\n'}" "rc=1" "no git at the beginning"
assert_ok _has "${out%%lose this work*}" "STEP install_omp"
assert_ok test -e $zdir/one

## A failure brings back the old code and ~/.zshenv, and leaves the settings alone
local settings='mkdir .config/zconfig; print mine > .config/zconfig/zshrc.zsh' hook
# A failed clone, and failures after the code and after the link were replaced
for hook in 'ZCONFIG_REPO=/nonexistent/repo' 'mv() { [[ "$1" != */new ]] && command mv "$@"; }' \
            'create_symlink() { return 1; }' 'set_default_shell() { return 1; }' 'set_default_shell() { kill -INT $$; sleep 1; }' \
            'set_default_shell() { kill -HUP $$; sleep 1; }'; do
    _in_home "$old; $settings"
    out=$(_in 'd\n' TTY=1 HOOK=$hook)
    assert_fail _has "$out" "rc=0"
    assert_ok test -e $zdir/.git/old
    assert_eq "$(readlink $home/.zshenv)" "$zdir/.zshenv" "~/.zshenv is back: $hook"
    assert_eq "$(cat $conf/zshrc.zsh)" mine "settings stay: $hook"
    _in_clean "$hook"
done
# An old ~/.zshenv of the user comes back too
_in_home "$old; rm .zshenv; print mine > .zshenv"
out=$(_in "" FAIL=set_default_shell)
assert_eq "$(cat $home/.zshenv)" mine "a plain ~/.zshenv is back"
_in_clean "a plain ~/.zshenv is back"
# Without an old installation the new code stays
_in_home
out=$(_in "" FAIL=set_default_shell)
assert_eq "${out##*$'\n'}" "rc=1" "failure of a first installation"
assert_eq "$(cat $home/.zshenv)" new "first installation: the new code stays"
_in_clean "failure of a first installation"
# Ctrl+C during the clone
_in_home $old
out=$(_in "" HOOK='git() { [[ "$1" == clone ]] || { command git "$@"; return; }; mkdir "${@: -1}"; kill -INT $$; exec sleep 5; }')
assert_ok _has "$out" "rc=130"
assert_ok test -e $zdir/.git/old
_in_clean "Ctrl+C during the clone"

## The user's settings: one question, before the first change; the answer is carried out at the end
# Usage: _in_conf <answer> [VAR=value]...
_in_conf() {
    _in_home $settings
    out=$(_in "$1" TTY=1 "${@[2,-1]}")
    assert_eq "${out##*$'\n'}" "rc=0" "settings, answer '$1'"
}
local answer
for answer in '\n' 'k\n' 'x\n' 'yes\n' 'del\n' ''; do
    _in_conf $answer
    assert_eq "$(cat $conf/zshrc.zsh)" mine "settings are kept after '$answer'"
    assert_eq "$(print -rl -- $home/.config/*(N:t))" zconfig "no backup after '$answer'"
done
assert_ok _has "${out%%STEP*}" "Existing user configuration found: ~/.config/zconfig. [K]eep, [b]ackup or [d]elete?"
for answer in 'b\n' 'B\n' 'Backup\n'; do
    _in_conf $answer
    assert_fail test -e $conf
    assert_eq "$(cat $conf.bak-$today/zshrc.zsh)" mine "settings are moved after '$answer'"
done
for answer in 'd\n' 'D\n' 'DELETE\n'; do
    _in_conf $answer
    assert_eq "$(print -rl -- $home/.config/*(N:t))" "" "settings are removed after '$answer'"
done
# A taken name of the backup
_in_home "$settings; mkdir .config/zconfig.bak-$today"
out=$(_in 'b\n' TTY=1)
assert_eq "$(cat $conf.bak-$today-2/zshrc.zsh)" mine "a taken name of the backup"
# No terminal: kept without a question
_in_home $settings
out=$(_in 'd\n')
assert_eq "$(cat $conf/zshrc.zsh)" mine "no terminal: settings are kept"
assert_fail _has "$out" "[K]eep"

# A link, also a broken one: only the link is removed
for setup in 'mkdir dots; print mine > dots/zshrc.zsh; ln -s '$home'/dots .config/zconfig' 'ln -s '$home'/dots .config/zconfig' \
             'git init -q dots; ln -s '$home'/dots .config/zconfig'; do
    for answer in '\n' 'y\n' 'x\n'; do
        _in_home $setup
        out=$(_in $answer TTY=1)
        assert_eq "$(readlink $conf)" "$home/dots" "the link stays after '$answer'"
    done
    assert_ok _has "${out%%STEP*}" "Keep the link ~/.config/zconfig → ~/dots? [Y/n]"
    out=$(_in 'N\n' TTY=1)
    assert_eq "${out##*$'\n'}" "rc=0" "removing the link"
    assert_fail test -L $conf
    [[ $setup == mkdir* ]] && assert_eq "$(cat $home/dots/zshrc.zsh)" mine "the target of the link stays"
done

# A kept link into a clone, without ~/.dotfiles: zdotfiles will use that clone
local clone='git init -q dots; mkdir dots/zconfig; ln -s '$home'/dots/zconfig .config/zconfig'
_in_home $clone
out=$(_in '\n' TTY=1)
assert_ok _has "${out%%STEP*}" "zdotfiles with the same repository will use the clone in"
out=$(_in 'n\n' TTY=1)
assert_fail _has "$out" "will use the clone"
for setup in "$clone; mkdir .dotfiles" "$clone; ln -s $home/gone .dotfiles" \
             'mkdir -p dots/zconfig; ln -s '$home'/dots/zconfig .config/zconfig' \
             'ln -s '$home'/gone/zconfig .config/zconfig'; do
    _in_home $setup
    out=$(_in '\n' TTY=1)
    assert_eq "${out##*$'\n'}" "rc=0" "a kept link: $setup"
    assert_fail _has "$out" "will use the clone"
done

# Never a question: nothing, an empty directory, a file, and what a repository holds
for setup in ':' 'mkdir .config/zconfig' 'print x > .config/zconfig' 'git init -q .config; '$settings \
             'git init -q .config/zconfig' 'git init -q .config; ln -s '$home' .config/zconfig' \
             'rmdir .config; git init -q dots; ln -s dots .config; '$settings; do
    _in_home $setup
    local before=$(cd $home && print -rl -- .config/**/*(DN))
    out=$(_in 'd\n' TTY=1)
    assert_eq "${out##*$'\n'}" "rc=0" "no question: $setup"
    assert_fail _has "$out" "?"
    assert_eq "$(cd $home && print -rl -- .config/**/*(DN))" "$before" "nothing changed: $setup"
done

# Changed since the question: left as it is
_in_home $settings
out=$(_in 'd\n' TTY=1 HOOK='install_omp() { mv "$ZCONFDIR" "$HOME/moved"; ln -s "$HOME/moved" "$ZCONFDIR"; }')
assert_ok _has "$out" "has changed since the question"
assert_eq "$(cat $conf/zshrc.zsh)" mine "settings that changed stay"
_in_home 'mkdir one two; ln -s '$home'/one .config/zconfig'
out=$(_in 'n\n' TTY=1 HOOK='install_omp() { ln -sfn "$HOME/two" "$ZCONFDIR"; }')
assert_eq "$(readlink $conf)" "$home/two" "a link that changed stays"

## The installer writes nothing to the settings, also with the variables of older versions
_in_home
out=$(_in "" ZCONFIG_LOCALE=de_DE.UTF-8 ZCONFIG_TIMEZONE=Asia/Tokyo)
assert_eq "${out##*$'\n'}" "rc=0" "variables of older versions"
assert_fail test -e $conf

## macOS asks for sudo at the beginning, and only when a later step needs it
_in_home
out=$(_in "" OS=macos BREW=/opt/homebrew/bin/brew)
assert_fail _has "$out" "STEP init_sudo"
for setup in SHELL=/bin/bash NOBREW=1; do
    out=$(_in "" OS=macos BREW=/opt/homebrew/bin/brew $setup)
    assert_ok _has "${out%%STEP update_system*}" "STEP init_sudo"
done

## get_installer_tools reads the same tools as the real functions install, on both systems
local utils_code=$(sed -n '/^install_core_utils() {/,/^}/p; /^install_extra_utils() {/,/^}/p' $REPO_DIR/install.sh) system
get_installer_tools >/dev/null
assert_eq "$status" 0 "get_installer_tools"
local -a parsed=($reply) real
assert_eq "$(( ${#parsed} > 15 ))" 1 "the list has the tools"
for system in macos debian; do
    out=$(FUNCS=$utils_code OS_TYPE=$system bash -c '
        eval "$FUNCS"
        is_debian() { return 0; }
        install_utils() { shift; for tool in "$@"; do printf "%s\n" "${tool%%:*}"; done; }
        install_core_utils; install_extra_utils')
    real=(${(f)out})
    assert_eq "$real" "$parsed" "get_installer_tools on $system"
done
# Another format, or a missing or empty array, is an error and not an empty list
# Usage: _in_tools <sed command>   Reads a changed copy
_in_tools() {
    mkdir -p $sandbox/tools
    sed "$1" $REPO_DIR/install.sh > $sandbox/tools/install.sh
    ZDOTDIR=$sandbox/tools get_installer_tools
}
assert_ok _in_tools ''
_in_tools 's/"bat:bat:"/"$cmd:bat:"/' >/dev/null
assert_eq "$status:${reply[(Ie)bat]}:${reply[(Ie)\$cmd]}" "0:0:0" "a name with a variable is left out"
assert_fail _in_tools 's/^install_core_utils()/other()/'
assert_fail _in_tools 's/local utils=(/local tools=(/'
assert_fail _in_tools 's/"bat:bat:"/bat:bat:/'
assert_fail _in_tools 's/"bat:bat:"/"bat"/'
assert_fail _in_tools 's/"bat:bat:"/"bat:bat:" "cat::cat"/'
assert_fail _in_tools '/"unzip::/d; /"realpath::/d'
ZDOTDIR=$sandbox/none assert_fail get_installer_tools

## dasel reports its version through a subcommand only
local stubs=$sandbox/stubs
mkdir -p $stubs
print -l '#!/bin/sh' '[ "$1" = version ] && echo 3.11.2 || exit 80' > $stubs/dasel
chmod +x $stubs/dasel
local version_funcs=$(sed -n -e '/^cmd_exists() {/,/^}/p' -e '/^get_version() {/,/^}/p' $REPO_DIR/install.sh)
assert_eq "$(PATH=$stubs:$PATH FUNCS=$version_funcs bash -c 'eval "$FUNCS"; get_version dasel')" "3.11.2" "dasel version"
# A program that writes its default configuration even for --version
print -r -- '#!/bin/sh
dir=${XDG_CONFIG_HOME:-$HOME/.config}/writer
mkdir -p "$dir" && : > "$dir/writer.yml"
printf "%s\n" "$dir" >> "$HOME/runs"
test "$1" = "$GOOD" && printf "writer version 3.1.0\n"' > $stubs/writer
chmod +x $stubs/writer
local version_home=$sandbox/version-home flag
for flag in --version -V none; do
    rm -rf $version_home
    mkdir -p $version_home/.config $version_home/tmp
    out=$(env -u XDG_CONFIG_HOME HOME=$version_home TMPDIR=$version_home/tmp GOOD=$flag PATH=$stubs:$PATH \
        FUNCS=$version_funcs /bin/bash -c 'eval "$FUNCS"; get_version writer; printf "%s\n" "${XDG_CONFIG_HOME-unset}"')
    [[ $flag == none ]] && assert_eq "$out" $'unknown\nunset' "no version" ||
        assert_eq "$out" $'3.1.0\nunset' "version from $flag, and the variable only for the program"
    assert_eq "$(print -rl -- $version_home/.config/*(DN) $version_home/tmp/*(DN))" "" "get_version leaves no files ($flag)"
    assert_ok test -s $version_home/runs
done

## Only the English locale is generated, and the timezone is left alone
local locale_code=$(sed -n '/^configure_locales() {/,/^}/p' $REPO_DIR/install.sh)
out=$(FUNCS=$locale_code DEBUGLOG=$sandbox/locale.log bash -c '
    eval "$FUNCS"
    is_debian() { :; }; print_header() { :; }; print_error() { :; }; print_success() { printf "%s\n" "$1"; }
    dpkg-query() { printf "install ok installed"; }
    locale() { printf "%s\n" C.utf8 en_US.utf8; }
    do_sudo() { printf "sudo %s\n" "$*"; }
    configure_locales
' 2>&1)
assert_eq "$out" "Locales available: en_US.UTF-8" "the installer needs en_US.UTF-8 only"
assert_fail grep -q -e set-timezone -e ZCONFIG_LOCALE -e ZCONFIG_TIMEZONE $REPO_DIR/install.sh

## A failed su explains that the root account may have no password
local bootstrap_code=$(sed -n '/^bootstrap_sudo() {/,/^}/p' $REPO_DIR/install.sh)

# Usage: _bootstrap_run <message of su>
_bootstrap_run() {
    : > $sandbox/bootstrap.log
    env MSG=$1 FUNCS=$bootstrap_code DEBUGLOG=$sandbox/bootstrap.log bash -c '
        eval "$FUNCS"
        print_info() { printf "info: %s\n" "$1"; }; print_error() { :; }; print_log() { :; }
        su() { printf "%s\n" "$MSG" >&2; return 1; }
        g= x=
        bootstrap_sudo
    ' 2>/dev/null
}
out=$(_bootstrap_run "su: Authentication failure")
assert_eq "${#${(@M)${(@f)out}:#info: The root account may have no password*}}" 1 "root password hint"
assert_eq "${#${(@M)${(@f)out}:#info:   sudo usermod -aG sudo *}}" 1 "usermod hint"
out=$(_bootstrap_run "visudo: syntax error")
assert_eq "${#${(@M)${(@f)out}:#info: The root account*}}" 0 "no root hint for other errors"

## The clock is synchronized again instead of trusting a stale status
local clock_code=$(sed -n -e '/^sync_clock() {/,/^}/p' -e '/^clock_resync() {/,/^}/p' -e '/^uptime_seconds() {/,/^}/p' \
                          -e '/^explain_apt_error() {/,/^}/p' $REPO_DIR/install.sh)

# Usage: _clock_run <function> [VAR=value]...
# Stubs print every privileged call and every message, one per line
_clock_run() {
    env "${@:2}" FUNCS=$clock_code FN=$1 DEBUGLOG=$sandbox/clock.log bash -c '
        eval "$FUNCS"
        print_info() { echo "info: $1"; }; print_warning() { echo "warning: $1"; }
        spin() { shift; "$@"; }
        do_sudo() { echo "run: $*"; }
        systemctl() { [[ "$3" == "$ACTIVE" ]]; }
        chronyc() { echo "run: chronyc $*"; [[ -z "$CHRONY_FAIL" ]]; }
        timedatectl() { echo "{ Leap=0 }"; }
        c= g= x=
        $FN
    ' 2>&1
}

# Usage: _has_line <text> <line>
_has_line() { (( ${${(@f)1}[(Ie)$2]} )) }

out=$(_clock_run sync_clock ACTIVE=chrony)
assert_ok _has_line "$out" "run: timedatectl set-ntp true"
assert_ok _has_line "$out" "run: systemctl restart chrony"
assert_ok _has_line "$out" "run: chronyc waitsync 30 1 0 1"
assert_ok _has_line "$out" "info: System clock is synchronized"
out=$(_clock_run sync_clock ACTIVE=systemd-timesyncd)
assert_ok _has_line "$out" "run: systemctl restart systemd-timesyncd"
assert_ok _has_line "$out" "info: System clock is synchronized"
out=$(_clock_run sync_clock ACTIVE=chrony CHRONY_FAIL=1)
assert_ok _has_line "$out" "warning: Could not confirm clock synchronization (see $sandbox/clock.log)"
out=$(_clock_run sync_clock ACTIVE=none)
assert_eq "${#${(@M)${(@f)out}:#warning: Neither chrony*}}" 1 "no NTP service is reported"
assert_eq "${#${(@M)${(@f)out}:#run: systemctl restart*}}" 0 "nothing is restarted without an NTP service"

## A clock step is reported and kept out of the elapsed time
out=$(env FUNCS=$clock_code bash -c '
    eval "$FUNCS"
    print_info() { echo "info: $1"; }; print_warning() { :; }; do_sudo() { :; }
    systemctl() { [[ "$3" == chrony ]]; }
    spin() { shift; "$@"; }
    NOW=1000 START_TIME=5
    date() { echo $NOW; }
    uptime_seconds() { echo 50; }
    clock_resync() { NOW=$((NOW + 3600)); }
    c= x=
    sync_clock
    printf "start: %s\n" "$START_TIME"
' 2>&1)
assert_ok _has_line "$out" "info: System clock corrected by 3600s"
assert_ok _has_line "$out" "start: 3605"
assert_eq "$(bash -c "$(sed -n '/^uptime_seconds() {/,/^}/p' $REPO_DIR/install.sh); [[ -r /proc/uptime ]] || exit 0; uptime_seconds" | tr -d '0-9')" "" "uptime is whole seconds"

## A failed package list update explains a clock that is behind
print "E: Release file for http://example/InRelease is not valid yet (invalid for another 1h)." > $sandbox/clock.log
assert_eq "${#${(@M)${(@f)$(_clock_run explain_apt_error)}:#warning: The system clock is behind*}}" 1 "clock hint"
print "E: Failed to fetch http://example/InRelease" > $sandbox/clock.log
assert_eq "$(_clock_run explain_apt_error)" "" "no clock hint for other errors"
print -l "E: Could not get lock /var/lib/apt/lists/lock. It is held by process 1 (apt-get)" "█ Command FAILED" > $sandbox/clock.log
assert_eq "${#${(@M)${(@f)$(_clock_run explain_apt_error)}:#warning: Another apt process*}}" 1 "lock hint"

## apt waits for a lock held by another apt, but not for other errors
local apt_code=$(sed -n '/^apt_run() {/,/^}/p' $REPO_DIR/install.sh)

# Usage: _apt_run <attempts that find the lock taken> [<exit code after them>]
# Prints the exit code and the number of attempts
_apt_run() {
    : > $sandbox/apt.log
    env LOCKED=$1 RC=${2:-0} FUNCS=$apt_code DEBUGLOG=$sandbox/apt.log bash -c '
        eval "$FUNCS"
        print_log() { :; }; sleep() { :; }
        calls=0
        do_sudo() {
            calls=$((calls + 1))
            if (( calls <= LOCKED )); then
                printf "%s\n" "E: Could not get lock /var/lib/apt/lists/lock" >> "$DEBUGLOG"
                return 100
            fi
            (( RC )) && printf "%s\n" "E: Some other error" >> "$DEBUGLOG"
            return "$RC"
        }
        apt_run update
        printf "%s %s\n" "${PIPESTATUS[0]}" "$calls"
    '
}
assert_eq "$(_apt_run 0)" "0 1" "apt without a lock"
assert_eq "$(_apt_run 3)" "0 4" "apt waits for the lock"
assert_eq "$(_apt_run 0 100)" "100 1" "other apt errors are not retried"
assert_eq "$(_apt_run 2 100)" "100 3" "an error after the lock is not retried"
assert_eq "$(_apt_run 99)" "100 60" "apt gives up after 60 attempts"

## The new shell does not inherit ZDOTDIR of another clone
local start_code=$(sed -n '/^prompt_start_zsh() {/,/^}/p' $REPO_DIR/install.sh)
mkdir -p $sandbox/fakebin
print -r -- '#!/bin/sh
printf "%s\n" "${ZDOTDIR-unset}"' > $sandbox/fakebin/zsh
chmod +x $sandbox/fakebin/zsh
local start_out=$(ZDOTDIR=$sandbox/other PATH=$sandbox/fakebin:$PATH FUNCS=$start_code bash -c '
    eval "$FUNCS"
    confirm() { return 0; }; print_info() { :; }
    prompt_start_zsh
')
assert_eq "${${(f)start_out}[-1]}" unset "exec zsh drops ZDOTDIR of the calling shell"


## oh-my-posh is installed with Homebrew, and a failure stops the installer
local omp_code=$(sed -n '/^install_omp() {/,/^}/p' $REPO_DIR/install.sh)
mkdir -p $sandbox/omp/brew/bin $sandbox/omp/local
print -r -- '#!/bin/sh' > $sandbox/omp/local/oh-my-posh
cp $sandbox/omp/local/oh-my-posh $sandbox/omp/brew/bin/oh-my-posh
chmod +x $sandbox/omp/local/oh-my-posh $sandbox/omp/brew/bin/oh-my-posh

# Usage: _omp_run [VAR=value]...
# LISTED=1: the formula is installed; FAIL=1: brew install fails; LOCAL=1: another
# copy is in PATH, after that of Homebrew. Prints the brew calls and the
# messages, then the status
_omp_run() {
    env "$@" PATH=$sandbox/omp/brew/bin:/usr/bin:/bin FUNCS=$omp_code HOMEBREW_PREFIX=$sandbox/omp/brew \
        LOCALBIN=$sandbox/omp/local \
        DEBUGLOG=$sandbox/omp.log bash -c '
        eval "$FUNCS"
        [[ -n "$LOCAL" ]] && PATH="$PATH:$LOCALBIN"
        print_header() { :; }; fmt_version() { :; }
        print_success() { echo "success: $1"; }; print_warning() { echo "warning: $1"; }
        print_error() { echo "error: $1"; }
        track_skip() { echo "skip: $1"; }; track_install() { echo "install: $1"; }
        spin() { shift; "$@"; }
        brew() {
            printf "brew: %s\n" "$*"
            case "$1" in
                list) [[ -n "$LISTED" ]] ;;
                install) [[ -z "$FAIL" ]] ;;
            esac
        }
        c= g= x=
        install_omp && printf "rc=0\n" || printf "rc=1\n"
    ' 2>&1
}

out=$(_omp_run LISTED=1)
assert_ok _has_line "$out" "skip: oh-my-posh"
assert_eq "${#${(@M)${(@f)out}:#brew: install*}}" 0 "an installed formula is not installed again"
assert_ok _has_line "$out" "rc=0"
out=$(_omp_run)
assert_ok _has_line "$out" "brew: install oh-my-posh"
assert_ok _has_line "$out" "install: oh-my-posh"
assert_ok _has_line "$out" "rc=0"
assert_eq "${#${(@M)${(@f)out}:#warning: Another*}}" 0 "the copy of Homebrew is no other copy"
# Only a copy outside Homebrew: brew installs it all the same, and the copy stays
out=$(_omp_run LOCAL=1)
assert_ok _has_line "$out" "brew: install oh-my-posh"
assert_ok _has_line "$out" "warning: Another oh-my-posh is not used and can be removed: rm $sandbox/omp/local/oh-my-posh"
assert_ok _has_line "$out" "rc=0"
assert_eq "$(ls $sandbox/omp/local)" "oh-my-posh" "the other copy is not removed"
out=$(_omp_run FAIL=1)
assert_ok _has_line "$out" "error: Failed to install oh-my-posh (see $sandbox/omp.log)"
assert_ok _has_line "$out" "rc=1"
# main stops on a failure, and no install script is left
local main_code=$(sed -n '/^main() {/,/^}/p' $REPO_DIR/install.sh)
assert_ok _has_line "$main_code" "    install_omp || return 1"
assert_fail grep -q -e OHMYPOSH -e ohmyposh.dev/install $REPO_DIR/install.sh

## The clone has the whole history, so that git describe gives the version from a tag
local clone_code=$(sed -n '/^clone_repository() {/,/^}/p' $REPO_DIR/install.sh)
assert_eq "${clone_code//--depth/}" "$clone_code" "the clone is not shallow"

rm -rf $sandbox
