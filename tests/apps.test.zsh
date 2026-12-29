# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for lib/apps.zsh: the main Python virtual environment, its rebuild, and the pipx
# applications, then the same through zupdate and zcheck. Python, pip and pipx are
# stand-ins in a throw-away $VENVDIR, so nothing is downloaded. Packages: zapp.test.zsh.

local sandbox=$(mktemp -d)
[[ -d $sandbox ]] || return 1
sandbox=${sandbox:A}
export HOME=$sandbox/home STUB_DIR=$sandbox
export VENVDIR=$HOME/.local/venv BINDIR=$HOME/.local/bin
local venv=$VENVDIR/python backup=$VENVDIR/python.old
fpath=($REPO_DIR/functions $fpath)
autoload -Uz zupdate zcheck
mkdir -p $sandbox/{brew,other,pythons} $HOME

## Stubs

# An interpreter knows its version from its name, and its environment from the path it is
# called by. The files unavailable, fail-venv, refuse and fail-app in the sandbox say what
# fails. Like the real ones, pip and pipx fail in a directory that was removed.
print -r -- '#!/bin/sh
self=$(readlink "$0" || printf "%s" "$0")
version=${self##*/python}
env=${0%/bin/*}
test "$1" = -I && shift
test "$1" = -B && shift
case "$1 $2" in
    "-c "*) printf "%s\n" "$version" ;;
    "-m venv")
        printf "%s\n" "venv $version" >> "$STUB_DIR/log"
        mkdir -p "$3/bin"
        test -s "$STUB_DIR/fail-venv" && { cat "$STUB_DIR/fail-venv"; exit 1; }
        mkdir -p "$3/lib/python$version/site-packages"
        printf "home = /x\nversion = %s.1\n" "$version" > "$3/pyvenv.cfg"
        ln -s "$self" "$3/bin/python" ;;
    "-m pip")
        /bin/pwd -P >/dev/null 2>&1 || { printf "FileNotFoundError: getcwd\n"; exit 1; }
        test -d "$env/lib/python$version" || exit 1
        test -e "$env/no-pip" && exit 1
        test "$3" = --version && exit 0
        shift 3
        for name in "$@"; do
            case $name in -*) continue ;; esac
            grep -qx "$name" "$STUB_DIR/unavailable" && { printf "Collecting\nERROR: No matching distribution for %s\nhint\n" "$name"; exit 1; }
        done
        for name in "$@"; do
            case $name in -*) continue ;; esac
            printf "%s\n" "pip $name" >> "$STUB_DIR/log"
            mkdir -p "$env/lib/python$version/site-packages/$name-2.0.dist-info"
            : > "$env/lib/python$version/site-packages/$name-2.0.dist-info/REQUESTED"
            test "$name" = pipx && cp "$STUB_DIR/pipx" "$env/bin/pipx"
        done
        exit 0 ;;
esac' > $sandbox/python
print -r -- '#!/bin/sh
/bin/pwd -P >/dev/null 2>&1 || { printf "Traceback\nFileNotFoundError: getcwd\n"; exit 1; }
"${0%/*}/python" -m pip --version || exit 1
case $1 in
    --version) printf "1.0\n" ;;
    environment) printf "%s\n" "$STUB_DIR/apps" ;;
    reinstall)
        printf "%s\n" "reinstall $2 $PIPX_BIN_DIR" >> "$STUB_DIR/log"
        grep -qx "$2" "$STUB_DIR/refuse" && { printf "no preinstall history. Run pipx reinstall --assume-no-preinstalls %s\n" "$2"; exit 1; }
        grep -qx "$2" "$STUB_DIR/pinned" && { printf "Package is pinned. Run pipx unpin %s to unpin it first.\n" "$2"; exit 1; }
        test -s "$STUB_DIR/fail-app" && { cat "$STUB_DIR/fail-app"; exit 1; }
        rm -rf "${STUB_DIR:?}/apps/${2:?}"
        "$STUB_DIR/brew/python3" -m venv "$STUB_DIR/apps/$2" ;;
esac' > $sandbox/pipx
print -r -- '#!/bin/sh
printf "%s\n" "brew $1" >> "$STUB_DIR/log"
test ! -e "$STUB_DIR/fail-brew"' > $sandbox/brew/brew
chmod +x $sandbox/{python,pipx} $sandbox/brew/brew
local git_cmd=${commands[git]:-}
[[ -n $git_cmd ]] && ln -s $git_cmd $sandbox/other/git

# Usage: _py_base <version>   The Python of Homebrew; an older one is removed
_py_base() {
    rm -f ${sandbox:?}/pythons/python3*(N) ${sandbox:?}/brew/python3
    cp $sandbox/python $sandbox/pythons/python$1
    ln -s $sandbox/pythons/python$1 $sandbox/brew/python3
}

# Usage: _py_add <version>   Another version stays installed next to it
_py_add() { cp $sandbox/python $sandbox/pythons/python$1 }

# Usage: _py_package <name> [<url>]   A package of the environment, made with Python 3.14
_py_package() {
    local info=$venv/lib/python3.14/site-packages/$1-1.0.dist-info
    mkdir -p $info
    : > $info/REQUESTED
    [[ -z ${2:-} ]] || print -r -- "{\"dir_info\": {}, \"url\": \"$2\"}" > $info/direct_url.json
}

# Remove the environments of the test
_py_clean() { rm -rf ${sandbox:?}/home/.local/venv }

# A fresh environment with Python 3.14, without pipx applications
_py_reset() {
    _py_clean
    rm -rf ${sandbox:?}/apps
    rm -f ${sandbox:?}/fail-venv ${sandbox:?}/fail-brew ${sandbox:?}/fail-app
    mkdir -p $sandbox/apps
    : > $sandbox/unavailable
    : > $sandbox/refuse
    : > $sandbox/pinned
    path=($sandbox/brew $sandbox/other /usr/bin /bin)
    unset VIRTUAL_ENV
    rehash
    _py_base 3.14
    app_python_env_sync
    : > $sandbox/log
}

# Usage: _py_state   Prints the state, with the reason and both versions
_py_state() {
    app_python_env_state
    local -i rc=$status
    print -r -- "$rc:$REPLY:${(j:|:)reply}"
}

# Usage: _py_files <dir>   Names and link targets of everything in a directory
_py_files() {
    local file
    for file in $1/**/*(ND); do
        print -r -- "$file $(readlink $file)"
    done
}
local before

## Creating
mkdir -p $sandbox/apps
path=($sandbox/brew $sandbox/other /usr/bin /bin)
rehash
: > $sandbox/unavailable
_py_base 3.14
assert_eq "$(_py_state)" "0:missing:" "state: missing"
assert_eq "$(app_python_env_sync)" "" "sync prints nothing"
_py_clean
app_python_env_sync
assert_eq "$status:$REPLY:$#reply" "0:created - 3.14:0" "sync: created"
assert_eq "${path[1]}:$VIRTUAL_ENV" "$venv/bin:$venv" "sync: activated"
assert_eq "$(_py_state)" "0:current:|3.14|3.14" "state: current"
before=$(_py_files $VENVDIR)
app_python_env_sync
assert_eq "$status:$REPLY:$#reply" "0:current 3.14 3.14:0" "sync: current"
assert_eq "$(_py_files $VENVDIR)" "$before" "sync: a current environment is not changed"
assert_rc 2 app_python_env_state x
assert_rc 2 app_python_env_sync x
assert_rc 2 get_broken_pipx_apps x

## A new patch version: no rebuild
_py_reset
sed 's/3\.14\.1/3.14.0/' $venv/pyvenv.cfg > $sandbox/cfg
mv $sandbox/cfg $venv/pyvenv.cfg
assert_eq "$(_py_state)" "0:current:|3.14|3.14" "a patch version"

## What makes it outdated
_py_reset
_py_base 3.15
assert_eq "$(_py_state)" "0:outdated:its Python does not run|3.14|3.15" "a dead link"
_py_reset
_py_base 3.15
_py_add 3.14
assert_eq "$(_py_state)" "0:outdated:the current Python is 3.15|3.14|3.15" "another minor version"
_py_reset
_py_base 3.15
ln -sf $sandbox/pythons/python3.15 $venv/bin/python
assert_eq "$(_py_state)" "0:outdated:its packages are not for Python 3.15, which it runs now|3.14|3.15" "no lib/ of the version"
_py_reset
: > $venv/no-pip
assert_eq "$(_py_state)" "0:outdated:its pip does not work|3.14|3.14" "pip"
_py_reset
rm $venv/bin/pipx
assert_eq "$(_py_state)" "0:outdated:its pipx does not work|3.14|3.14" "pipx"

## The Python to build with: never from PATH
_py_reset
mkdir -p $sandbox/project
_py_base 3.15
_py_add 3.12
ln -sf $sandbox/pythons/python3.12 $sandbox/project/python3
path=($venv/bin $sandbox/project $path)
rehash
_app_python_base
assert_eq "$REPLY" "$sandbox/brew/python3" "base: Homebrew, not the first one in PATH"
assert_eq "$( (path=($sandbox/project); rehash; OSTYPE=darwin27; _app_python_base; print "$status:$REPLY") )" "1:" "base: never /usr/bin/python3 on macOS"
if [[ -x /usr/bin/python3 ]]; then
    assert_eq "$( (path=($sandbox/project); rehash; OSTYPE=linux-gnu; _app_python_base; print "$status:$REPLY") )" "0:/usr/bin/python3" "base: the system one on Linux"
    assert_eq "$( (OSTYPE=linux-gnu; _app_python_base; print "$status:$REPLY") )" "0:$sandbox/brew/python3" "base: Homebrew first on Linux"
fi
# Without one: an error, and nothing is changed
functions[_saved_base]=$functions[_app_python_base]
_app_python_base() { REPLY=""; return 1 }
before=$(_py_files $VENVDIR)
assert_eq "$(_py_state)" "1:unknown:there is no working python3 of the system package manager|3.14|" "no base: state"
app_python_env_sync
assert_eq "$status:${REPLY%% *}:$#reply" "1:failed:1" "no base: sync"
assert_eq "$(_py_files $VENVDIR)" "$before" "no base: nothing is changed"
_py_clean
app_python_env_sync
assert_eq "$status:${REPLY%% *}" "1:failed" "no base: nothing to create it with"
functions[_app_python_base]=$functions[_saved_base]
unfunction _saved_base

## A directory that is not an environment is left alone
_py_clean
mkdir -p $venv
print x > $venv/file
app_python_env_sync
assert_eq "$status:$(cat $venv/file)" "1:x" "not an environment"
_py_reset
mkdir $backup
print x > $backup/file
app_python_env_sync
assert_eq "$status:$(cat $backup/file)" "0:x" "a foreign python.old, current environment"
_py_base 3.15
app_python_env_sync
assert_eq "$status:$(cat $backup/file)" "1:x" "a foreign python.old is in the way"
assert_ok test -f $venv/pyvenv.cfg
assert_fail _app_python_env_remove $HOME
assert_fail _app_python_env_remove ""
assert_fail _app_python_env_remove $VENVDIR
assert_ok test -d $venv

## Rebuild: packages are restored without versions, dependencies are not listed
_py_reset
_py_package pypdf
_py_package typing_extensions
mkdir -p $venv/lib/python3.14/site-packages/dependency-1.0.dist-info
_py_base 3.15
app_python_env_sync
assert_eq "$status:$REPLY:$#reply" "0:rebuilt 3.14 3.15:0" "rebuild"
assert_eq "$(cat $sandbox/log)" "venv 3.15
pip pip
pip pipx
pip pypdf
pip typing_extensions" "rebuild: what is installed"
assert_eq "$(_py_state)" "0:current:|3.15|3.15" "rebuild: current afterwards"
assert_fail test -e $backup
assert_eq "${path[1]}" "$venv/bin" "rebuild: activated"

## A package that cannot be installed, and those that are not from an index
_py_reset
_py_package pypdf
_py_package slowpkg
_py_package mine "file:///home/me/mine"
_py_package private "https://me:token@example.com/private.git"
print slowpkg > $sandbox/unavailable
_py_base 3.15
app_python_env_sync
assert_eq "$status:$REPLY" "0:rebuilt 3.14 3.15" "packages not restored"
assert_eq "${(F)reply}" "Python package mine was not restored: install it again from file:///home/me/mine
Python package private was not restored: install it again from https://example.com/private.git
Python package slowpkg was not restored: run pip install slowpkg" "packages not restored: messages"
assert_ok test -e $venv/lib/python3.15/site-packages/pypdf-2.0.dist-info/REQUESTED
assert_fail test -e $backup

## A failure brings the old environment back, with its list of packages
_py_reset
_py_package pypdf
before=$(_py_files $VENVDIR)
_py_base 3.15
print "Error: ensurepip is not available" > $sandbox/fail-venv
app_python_env_sync
assert_eq "$status:$REPLY" "1:failed 3.14 3.15" "venv fails"
assert_eq "$reply" "The Python environment could not be rebuilt: Error: ensurepip is not available" "venv fails: reason"
assert_eq "$(_py_files $VENVDIR)" "$before" "venv fails: the old one is back"
rm $sandbox/fail-venv
print pipx > $sandbox/unavailable
app_python_env_sync
assert_eq "$status:$reply" "1:The Python environment could not be rebuilt: ERROR: No matching distribution for pipx" "pipx fails"
assert_eq "$(_py_files $VENVDIR)" "$before" "pipx fails: the old one is back"
: > $sandbox/unavailable
app_python_env_sync
assert_eq "$status:$REPLY" "0:rebuilt 3.14 3.15" "the next try"
assert_ok test -e $venv/lib/python3.15/site-packages/pypdf-2.0.dist-info/REQUESTED
# A first installation that fails leaves nothing
_py_clean
print "Error: ensurepip is not available" > $sandbox/fail-venv
app_python_env_sync
assert_eq "$status:$REPLY" "1:failed - -" "creating fails"
assert_fail test -e $venv
rm $sandbox/fail-venv

## An interrupted rebuild: python.old is the old one, and python is unfinished
_py_reset
_py_package pypdf
mv $venv $backup
mkdir -p $venv/bin
_py_base 3.15
assert_eq "$(_py_state)" "0:outdated:an earlier rebuild was interrupted|3.14|3.15" "interrupted: state"
app_python_env_sync
assert_eq "$status:$REPLY" "0:rebuilt 3.14 3.15" "interrupted: rebuilt"
assert_ok test -e $venv/lib/python3.15/site-packages/pypdf-2.0.dist-info/REQUESTED
assert_fail test -e $backup
# An interrupted removal of python.old: the new environment is finished, and stays
mkdir -p $backup/lib
: > $backup/pyvenv.cfg.done
assert_eq "$(_py_state)" "0:current:|3.15|3.15" "interrupted removal: state"
app_python_env_sync
assert_eq "$status:$REPLY" "0:current 3.15 3.15" "interrupted removal: sync"
assert_fail test -e $backup

## pipx applications: only those that do not work are reinstalled
# Usage: _py_apps   dead: no interpreter, nolib: no packages for it, older: works, kept: refused
_py_apps() {
    local app
    _py_add 3.13
    for app in dead nolib older kept; do
        $sandbox/pythons/python3.13 -m venv $sandbox/apps/$app
    done
    ln -sf $sandbox/pythons/gone $sandbox/apps/dead/bin/python
    ln -sf $sandbox/pythons/gone $sandbox/apps/kept/bin/python
    mv $sandbox/apps/nolib/lib/python3.13 $sandbox/apps/nolib/lib/python3.9
    print kept > $sandbox/refuse
    : > $sandbox/log
}
_py_reset
assert_eq "$(get_broken_pipx_apps; print $status)" 0 "no broken applications"
_py_apps
assert_eq "$(get_broken_pipx_apps)" $'dead\nkept\nnolib' "broken applications"
app_python_env_sync
assert_eq "$status:$REPLY" "0:current 3.14 3.14 dead nolib" "applications, also when the environment is current"
assert_eq "$reply" "pipx application kept does not work and was not reinstalled: if you installed it without --preinstall, run pipx reinstall --assume-no-preinstalls kept" "a refused application"
assert_eq "$(grep "^reinstall" $sandbox/log)" "reinstall dead $BINDIR
reinstall kept $BINDIR
reinstall nolib $BINDIR" "what pipx is asked for"
assert_eq "$(get_broken_pipx_apps)" "kept" "applications afterwards"

# The reason of a failure, unless the command to run already says it
print older > $sandbox/pinned
ln -sf $sandbox/pythons/gone $sandbox/apps/older/bin/python
ln -sf $sandbox/pythons/gone $sandbox/apps/dead/bin/python
print -r -- 'Fatal error from pip prevented installation. Full pip output in file:
    /x/pip_errors.log
Some possibly relevant errors from pip install:
    ERROR: No matching distribution found for dead
Error installing dead.' > $sandbox/fail-app
app_python_env_sync
assert_eq "$status:${(F)reply}" "0:pipx application dead does not work and was not reinstalled (ERROR: No matching distribution found for dead): run pipx reinstall dead
pipx application kept does not work and was not reinstalled: if you installed it without --preinstall, run pipx reinstall --assume-no-preinstalls kept
pipx application older does not work and was not reinstalled: run pipx unpin older && pipx reinstall older" "why applications were not reinstalled"

## Debian without the package python3-venv
_py_reset
_py_base 3.15
print -r -- 'The virtual environment was not created successfully because ensurepip is not
available.  On Debian/Ubuntu systems, you need to install the python3-venv
package using the following command.

    apt install python3.15-venv

You may need to use sudo with that command.

Failing command: /x/bin/python3' > $sandbox/fail-venv
app_python_env_sync
assert_eq "$status:$reply" "1:The Python environment could not be rebuilt: its venv module is not installed (run sudo apt install python3.15-venv)" "no venv module"

## A rebuild started inside the environment: the shell ends up in the new one
# Usage: _py_inside <dir> <the same place, when it is gone>
_py_inside() {
    local dir=$1 after=$2 said
    local -i hooks=0
    chpwd() { (( hooks++ )) }
    _py_reset
    _py_apps
    _py_base 3.15
    _py_add 3.13
    mkdir -p $dir
    builtin cd -q $sandbox/other
    builtin cd -q $dir
    # Failed: in the old one, which is back
    print "Error: x" > $sandbox/fail-venv
    app_python_env_sync > $sandbox/said 2>&1
    assert_eq "$status:$PWD:$(/bin/pwd -P)" "1:$dir:${dir:A}" "inside, failed: ${dir#$sandbox}"
    rm $sandbox/fail-venv
    app_python_env_sync >> $sandbox/said 2>&1
    assert_eq "$status:$REPLY" "0:rebuilt 3.14 3.15 dead nolib" "inside, rebuilt: ${dir#$sandbox}"
    assert_eq "$PWD:$(/bin/pwd -P)" "$after:${after:A}" "inside, the directory: ${dir#$sandbox}"
    assert_eq "$hooks:$OLDPWD:$(cat $sandbox/said)" "0:$sandbox/other:" "inside, no hooks and output: ${dir#$sandbox}"
    unfunction chpwd
    builtin cd -q $REPO_DIR
}
_py_inside $venv $venv
_py_inside $venv/bin $venv/bin
_py_inside $venv/lib/python3.14 $venv
ln -s $VENVDIR $sandbox/link
_py_inside $sandbox/link/python/bin $sandbox/link/python/bin
# Elsewhere the directory does not change, also next to the environment
_py_reset
_py_base 3.15
mkdir -p $VENVDIR/python-other
builtin cd -q $VENVDIR/python-other
app_python_env_sync
assert_eq "$PWD" "$VENVDIR/python-other" "a directory outside stays"
# A directory that was removed gives no false state
mkdir $sandbox/gone
builtin cd -q $sandbox/gone
rmdir $sandbox/gone
assert_eq "$(_py_state)" "0:current:|3.15|3.15" "state: in a removed directory"
assert_ok app_manager_available pipx
builtin cd -q $REPO_DIR

## pipx with a dead interpreter is not available
_py_reset
assert_ok app_manager_available pipx
_py_base 3.15
rehash
assert_fail app_manager_available pipx
mkdir -p $sandbox/second
print -r -- '#!/bin/sh' > $sandbox/second/pipx
chmod +x $sandbox/second/pipx
path+=($sandbox/second)
_app_pipx_path
assert_eq "$REPLY" "$sandbox/second/pipx" "the first pipx that works"

## Packages of pipx: it is looked for once in a check or a list, and twice in a change,
## which starts with a check
print -r -- '#!/bin/sh
printf "%s\n" "$*" >> "$STUB_DIR/pipx-log"
test "$1" = list && printf "tool 1.0\n"
exit 0' > $sandbox/second/pipx
# Usage: _pipx_calls <status> <versions> <last call> <command> [<arg>...]
_pipx_calls() {
    local -i rc=$1 versions=$2
    local last=$3
    shift 3
    : > $sandbox/pipx-log
    "$@" >/dev/null
    local -i got=$status
    local -a calls=("${(@f)$(cat $sandbox/pipx-log)}")
    assert_eq "$got:${#${(@M)calls:#--version}}:${calls[-1]}" "$rc:$versions:$last" "$*"
}
_pipx_calls 0 1 "list --short" app_is_installed pipx tool
_pipx_calls 1 1 "list --short" app_is_installed pipx other
_pipx_calls 0 1 "list --short" get_installed_apps pipx
_pipx_calls 0 2 "install --quiet other" app_install pipx other
_pipx_calls 0 2 "upgrade --quiet tool" app_upgrade pipx tool
_pipx_calls 0 2 "uninstall --quiet tool" app_remove pipx tool

## zupdate
if [[ -n $git_cmd ]]; then
    export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
    export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
    export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
    git init -q --bare -b main $sandbox/remote.git
    git init -q -b main $sandbox/zconfig
    git -C $sandbox/zconfig commit -q --allow-empty -m init
    git -C $sandbox/zconfig remote add origin $sandbox/remote.git
    git -C $sandbox/zconfig push -q -u origin main 2>/dev/null
    local out plain

    # Usage: _py_zupdate <args>   Sets out to the output of zupdate, and its status
    _py_zupdate() {
        out=$(ZDOTDIR=$sandbox/zconfig ZSH_PLUGINS_DATA_DIR=$sandbox/plugins OSTYPE=darwin27 zupdate "$@" 2>&1; print "rc=$status")
    }

    # Without an environment, and with a current one: not a word
    _py_reset
    _py_zupdate -b
    plain=$out
    assert_eq "${out##*$'\n'}" "rc=0" "zupdate: current"
    assert_fail eval '[[ $out == *Python* ]]'
    _py_clean
    _py_zupdate -b
    assert_eq "$out" "$plain" "zupdate: missing"
    assert_fail test -e $venv
    _py_zupdate -c -s
    assert_eq "${out##*$'\n'}" "rc=0" "zupdate -c: missing"
    assert_fail eval '[[ $out == *Python* ]]'

    # Outdated: -c and the default choice only say so
    _py_reset
    _py_package slowpkg
    _py_apps
    print slowpkg > $sandbox/unavailable
    _py_base 3.15
    _py_add 3.13
    before=$(_py_files $VENVDIR)
    _py_zupdate -c -s
    assert_eq "${out##*$'\n'}" "rc=1" "zupdate -c: outdated"
    assert_ok eval '[[ $out == *"Python environment is outdated"*"zupdate -s"* ]]'
    _py_zupdate -n
    assert_eq "${out##*$'\n'}" "rc=0" "zupdate: only a hint"
    local -a said=(${(M)${(f)out}:#*Python*})
    assert_eq "$#said" 1 "zupdate: a hint of one line"
    _py_zupdate -r -n
    assert_fail eval '[[ $out == *Python* ]]'
    assert_eq "$(_py_files $VENVDIR)" "$before" "zupdate -c and zupdate change nothing"

    # Rebuilt also after a failure of Homebrew
    : > $sandbox/fail-brew
    _py_zupdate -s
    assert_eq "${out##*$'\n'}" "rc=1" "zupdate -s: brew fails"
    assert_ok eval '[[ $out == *"Python 3.14 → 3.15"* && $out == *"completed with 1 error"* ]]'
    assert_ok eval '[[ $out == *"run pip install slowpkg"* && $out == *"--assume-no-preinstalls kept"* ]]'
    assert_eq "$(_py_state)" "0:current:|3.15|3.15" "zupdate -s: rebuilt"
    rm $sandbox/fail-brew

    # Not restored is a warning, and a broken application is reported by -c
    _py_zupdate -c -s
    assert_eq "${out##*$'\n'}" "rc=1" "zupdate -c: a broken application"
    assert_ok eval '[[ $out == *"do not work: kept."* ]]'
    _py_zupdate -s
    assert_eq "${out##*$'\n'}" "rc=0" "zupdate -s: a warning is not an error"
    assert_ok eval '[[ $out == *"--assume-no-preinstalls kept"* ]]'

    # The same version before and after
    _py_reset
    : > $venv/no-pip
    _py_zupdate -s
    assert_ok eval '[[ $out == *"Python environment rebuilt: Python 3.14."* ]]'

    # A failed rebuild is an error
    _py_reset
    _py_base 3.15
    print pipx > $sandbox/unavailable
    _py_zupdate -a -n
    assert_eq "${out##*$'\n'}" "rc=1" "zupdate -a: the rebuild fails"
    assert_ok eval '[[ $out == *"could not be rebuilt"* && $out == *"completed with 1 error"* ]]'
    assert_ok test -e $venv/pyvenv.cfg

    ## zcheck
    out=$(zcheck -e 2>&1)
    assert_ok eval '[[ $out == *"Python environment is outdated"*"zupdate -s"* ]]'
    _py_clean
    out=$(zcheck -e 2>&1)
    assert_fail eval '[[ $out == *"Python environment"* ]]'
fi

rm -rf ${sandbox:?}
