#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start ${0:A}

##
# Application package-manager helpers used by zapp, and the list of the installer
# These functions are intentionally non-interactive and do not provide user UX.
# Configuration files and symlinks are outside their scope.
# What happened is in REPLY and reply; the commands print it.
# Supported managers: brew (formula or cask), apt, pipx
# Depends on: path.zsh (path_append, path_prepend, path_remove),
# git.zsh (hide_url_credentials)
##

## Python environment

# Activate zconfig's main Python virtual environment in the current shell
# Mirrors the runtime integration used by apps/python.zsh, but is also callable
# immediately after zapp creates the environment so no shell reload is needed.
# Usage: app_python_env_activate
# Returns: 0 activated, 1 venv unavailable, 2 invalid usage
app_python_env_activate() {
    (( ARGC == 0 )) || return 2
    local venv_path="${VENVDIR:-$HOME/.local/venv}/python"
    [[ -x $venv_path/bin/python ]] || return 1

    # zconfig owns PATH manipulation through lib/path.zsh. Validate helpers
    # before changing any shell state so activation is all-or-nothing.
    (( ${+functions[path_remove]} && ${+functions[path_prepend]} )) || return 1
    path_remove "$venv_path/bin" || return
    path_prepend "$venv_path/bin" || return

    export VIRTUAL_ENV=$venv_path
    unset PYTHONHOME
    export VIRTUAL_ENV_PROMPT=python
    rehash
}

# Get the main virtual environment and the name of its copy during a rebuild (internal)
# Usage: _app_python_env_dirs
# Output: none; sets reply to the two absolute paths
_app_python_env_dirs() {
    local dir=${VENVDIR:-$HOME/.local/venv}
    reply=(${dir:a}/python ${dir:a}/python.old)
}

# Find the Python that the main virtual environment is built with (internal)
# Never searched for in PATH, where the environment itself, that of a project, conda
# or pyenv can come first. On macOS, /usr/bin/python3 is an old Python of Apple.
# Usage: _app_python_base
# Output: none; sets REPLY to the path of python3
# Returns: 0 found, 1 not found, 2 invalid usage
_app_python_base() {
    (( ARGC == 0 )) || return 2
    REPLY=""
    local candidate
    local -a candidates=()
    (( ${+commands[brew]} )) && candidates+=(${commands[brew]:h}/python3)
    [[ $OSTYPE == linux* ]] && candidates+=(/usr/bin/python3)
    for candidate in $candidates; do
        [[ -x $candidate ]] || continue
        REPLY=$candidate
        return 0
    done
    return 1
}

# Run python, pip or pipx without input, in a directory that exists (internal)
# The current one may be in an environment that was removed, where they fail.
# Usage: _app_python_run <command> [<argument>...]
# Returns: status of the command
_app_python_run() {
    ( builtin cd -q / && exec "$@" </dev/null )
}

# Ask an interpreter for its version (internal)
# Usage: _app_python_version <python>
# Output: none; sets REPLY to <major>.<minor>
# Returns: 0 success, 1 it does not run
_app_python_version() {
    REPLY=$(_app_python_run "$1" -I -B -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null)
    [[ $REPLY == <->.<-> ]] && return 0
    REPLY=""
    return 1
}

# Check that the interpreter of a virtual environment runs and sees its packages (internal)
# After a release upgrade of Debian the interpreter runs, but it is a newer one, which
# does not look into lib/ of the old version.
# Usage: _app_venv_check <venv>
# Output: none; sets REPLY to the version when it works, and to the reason when not
# Returns: 0 works, 1 broken
_app_venv_check() {
    if ! _app_python_version "$1/bin/python"; then
        REPLY="its Python does not run"
        return 1
    fi
    [[ -d $1/lib/python$REPLY ]] && return 0
    REPLY="its packages are not for Python $REPLY, which it runs now"
    return 1
}

# Get the version of Python that a virtual environment was made with (internal)
# Read from its files, because its interpreter may be gone.
# Usage: _app_venv_made_with <venv>
# Output: none; sets REPLY to <major>.<minor>, or to "unknown"
_app_venv_made_with() {
    local line
    local -a parts=()
    if [[ -r $1/pyvenv.cfg ]]; then
        for line in "${(@f)$(<$1/pyvenv.cfg)}"; do
            [[ $line == version(|_info)[[:space:]]#=* ]] || continue
            parts=(${(s:.:)${line#*=}//[[:space:]]/})
            break
        done
    fi
    REPLY=${(j:.:)parts[1,2]}
    [[ $REPLY == <->.<-> ]] && return 0
    local -a libs=($1/lib/python<->.<->(N/n:t))
    REPLY=${${libs[-1]:-unknown}#python}
}

# Check the state of zconfig's main Python virtual environment, changing nothing
# It is outdated when it does not work, or when the minor version of Python (3.x)
# is not the current one. A new patch version (3.x.y) needs no rebuild.
# Usage: app_python_env_state
# Output: none; sets REPLY to missing, current, outdated or unknown, and reply to
#         (<reason> <version of the environment> <current version>)
# Returns: 0 success, 1 unknown: it cannot be compared or rebuilt, 2 invalid usage
app_python_env_state() {
    (( ARGC == 0 )) || return 2
    setopt local_options extended_glob
    _app_python_env_dirs
    local venv=${reply[1]} backup=${reply[2]} reason="" made_with current
    reply=()
    if [[ -f $backup/pyvenv.cfg ]]; then
        reason="an earlier rebuild was interrupted"
        _app_venv_made_with $backup
    elif [[ ! -e $venv && ! -L $venv ]]; then
        REPLY=missing
        return 0
    elif [[ ! -f $venv/pyvenv.cfg ]]; then
        reply=("$venv is not a virtual environment" "" "")
        REPLY=unknown
        return 1
    else
        _app_venv_made_with $venv
    fi
    made_with=$REPLY

    if ! _app_python_base || ! _app_python_version $REPLY; then
        reply=("there is no working python3 of the system package manager" $made_with "")
        REPLY=unknown
        return 1
    fi
    current=$REPLY

    if [[ -z $reason ]]; then
        if ! _app_venv_check $venv; then
            reason=$REPLY
        elif [[ $REPLY != $current ]]; then
            reason="the current Python is $current"
        elif ! _app_python_run "$venv/bin/python" -B -m pip --version &>/dev/null; then
            reason="its pip does not work"
        elif ! PYTHONDONTWRITEBYTECODE=1 _app_python_run "$venv/bin/pipx" --version &>/dev/null; then
            reason="its pipx does not work"
        fi
    fi
    reply=("$reason" $made_with $current)
    REPLY=${${reason:+outdated}:-current}
}

# Remove the main virtual environment or its old copy (internal)
# The only recursive removal here, so it accepts just these two paths.
# Usage: _app_python_env_remove <dir>
# Returns: 0 success or already absent, 1 error or another path
_app_python_env_remove() {
    local -a dirs
    () { local -a reply; _app_python_env_dirs; dirs=($reply) }
    [[ -n $1 ]] && (( ${dirs[(Ie)$1]} )) || return 1
    [[ -e $1 || -L $1 ]] || return 0
    command rm -rf -- "$1" 2>/dev/null
}

# Remove the old copy after a successful rebuild (internal)
# An interrupted removal must not look like an interrupted rebuild, which would bring
# back an incomplete copy: pyvenv.cfg is renamed first, and removed last.
# Usage: _app_python_env_drop_backup
# Returns: 0 success or nothing to remove, 1 error
_app_python_env_drop_backup() {
    local backup
    () { local -a reply; _app_python_env_dirs; backup=${reply[2]} }
    # Of a link, only the link itself
    if [[ ! -L $backup ]]; then
        [[ -f $backup/pyvenv.cfg ]] && { command mv -f -- $backup/pyvenv.cfg $backup/pyvenv.cfg.done || return 1 }
        # Not made by a rebuild
        [[ -f $backup/pyvenv.cfg.done ]] || return 0
        local -a entries=($backup/*(ND))
        entries=(${entries:#$backup/pyvenv.cfg.done})
        (( ${#entries} )) && { command rm -rf -- $entries 2>/dev/null || return 1 }
    fi
    _app_python_env_remove $backup
}

# List the packages installed on request in a virtual environment (internal)
# Read from its files, because its interpreter may be gone.
# Usage: _app_venv_packages <venv>
# Output: none; sets reply to names, without pip and pipx, and with their address
#         after a "|" for those that are not from an index (git, a directory)
_app_venv_packages() {
    local file name url MATCH
    local -a match mbegin mend
    local -A found=()
    for file in $1/lib/python3*/site-packages/*.dist-info/REQUESTED(N); do
        file=${file:h}
        name=${${file:t:r}%-*}
        [[ ${(L)name} == (pip|pipx) ]] && continue
        url=""
        if [[ -f $file/direct_url.json ]]; then
            url="an unknown address"
            [[ "$(<$file/direct_url.json)" =~ '"url": *"([^"]+)"' ]] && url=${match[1]}
        fi
        found[$name]=$url
    done
    reply=()
    for name in ${(ko)found}; do
        reply+=("$name${found[$name]:+|${found[$name]}}")
    done
}

# Say in one line what went wrong, from the output of python, pip or pipx (internal)
# Usage: _app_python_error <output>
# Output: none; sets REPLY
_app_python_error() {
    setopt local_options extended_glob
    local -a lines=(${${(f)1}##[[:space:]]#})
    # Debian has the module venv in a package of its own, and python names it
    local -a errors=(${(M)lines:#apt(|-get) install *venv*})
    if (( ${#errors} )); then
        REPLY="its venv module is not installed (run sudo ${errors[1]})"
        return 0
    fi
    # "ERROR: ..." and "SomeError: ..." say more than other lines with that word
    errors=(${(M)lines:#(#i)[[:alnum:]_.]#error:*} ${(M)lines:#(#i)*error*})
    hide_url_credentials "${errors[1]:-${lines[-1]:-unknown error}}" >/dev/null
}

# Create or rebuild the main virtual environment (internal)
# The scripts in bin/ have absolute paths, so the new one is built in its final place,
# and the old one waits under another name until pip and pipx work.
# Usage: _app_python_env_build
# Output: none; sets reply to the packages that were not restored, one message each,
#         or after a failure to its reason
# Returns: 0 success, 1 failure: everything is as before
_app_python_env_build() {
    _app_python_env_dirs
    local venv=${reply[1]} backup=${reply[2]} base out entry
    local -a packages=() wanted=() messages=()
    local -i failed=0
    if ! _app_python_base; then
        reply=("there is no python3 of the system package manager")
        return 1
    fi
    base=$REPLY

    if [[ -f $backup/pyvenv.cfg ]]; then
        # The unfinished result of an interrupted rebuild
        _app_python_env_remove $venv || { reply=("$venv cannot be removed"); return 1 }
    elif [[ -e $backup || -L $backup ]]; then
        reply=("$backup is in the way")
        return 1
    elif [[ -e $venv || -L $venv ]]; then
        command mv -- $venv $backup 2>/dev/null || { reply=("$venv cannot be renamed"); return 1 }
    fi
    _app_venv_packages $backup
    packages=("${reply[@]}")

    command mkdir -p -- ${venv:h} 2>/dev/null
    out=$(_app_python_run "$base" -m venv "$venv" 2>&1) &&
        out=$(_app_python_run "$venv/bin/python" -m pip install --quiet --no-input --upgrade pip 2>&1) &&
        out=$(_app_python_run "$venv/bin/python" -m pip install --quiet --no-input pipx 2>&1) &&
        out=$(_app_python_run "$venv/bin/pipx" --version 2>&1) || failed=1
    if (( failed )); then
        _app_python_error "$out"
        reply=("$REPLY")
        if ! _app_python_env_remove $venv; then
            reply+=("$venv is unfinished and cannot be removed; the old one is $backup")
        elif [[ -d $backup ]] && ! command mv -- $backup $venv 2>/dev/null; then
            reply+=("the old environment is left as $backup")
        fi
        reply=("${(j:; :)reply}")
        return 1
    fi

    for entry in $packages; do
        if [[ $entry == *\|* ]]; then
            hide_url_credentials "${entry#*|}" >/dev/null
            messages+=("Python package ${entry%%|*} was not restored: install it again from $REPLY")
        else
            wanted+=($entry)
        fi
    done
    # Together, so that pip finds versions that fit each other
    if (( ${#wanted} )) &&
       ! _app_python_run "$venv/bin/python" -m pip install --quiet --no-input $wanted &>/dev/null; then
        for entry in $wanted; do
            _app_python_run "$venv/bin/python" -m pip install --quiet --no-input $entry &>/dev/null ||
                messages+=("Python package $entry was not restored: run pip install $entry")
        done
    fi

    _app_python_env_drop_backup || messages+=("The old environment could not be removed: $backup")
    reply=("${messages[@]}")
}

# Get the pipx applications whose virtual environments do not work
# Those that work with an older Python are not listed.
# Usage: get_broken_pipx_apps
# Output: names, one per line; also sets reply
# Returns: 0 success (reply can be empty), 1 pipx unavailable or failed, 2 invalid usage
get_broken_pipx_apps() {
    reply=()
    (( ARGC == 0 )) || return 2
    _app_pipx_path || return 1
    local dir venv
    dir=$(_app_python_run "$REPLY" environment --value PIPX_LOCAL_VENVS 2>/dev/null) || return 1
    [[ $dir == /* ]] || return 1
    for venv in $dir/*(N/); do
        _app_venv_check $venv || reply+=(${venv:t})
    done
    (( ${#reply} )) && print -rl -- $reply
    return 0
}

# Reinstall the pipx applications that do not work (internal)
# Usage: _app_pipx_repair
# Output: none; sets reply to the reinstalled ones, and adds a message for each of
#         the others to the array "messages" of the caller
_app_pipx_repair() {
    get_broken_pipx_apps >/dev/null || return 1
    local -a broken=($reply) repaired=()
    local app out hint
    reply=()
    (( ${#broken} )) || return 0
    _app_pipx_path || return 1
    local pipx_cmd=$REPLY
    for app in $broken; do
        out=$(PIPX_BIN_DIR=${BINDIR:-$HOME/.local/bin} _app_python_run "$pipx_cmd" reinstall $app 2>&1)
        if (( status == 0 )); then
            repaired+=($app)
            continue
        fi
        if [[ $out == *--assume-no-preinstalls* ]]; then
            # Only the user knows whether there were --preinstall options
            hint=": if you installed it without --preinstall, run pipx reinstall --assume-no-preinstalls $app"
        elif [[ $out == *"pipx unpin"* ]]; then
            hint=": run pipx unpin $app && pipx reinstall $app"
        else
            _app_python_error "$out"
            hint=" ($REPLY): run pipx reinstall $app"
        fi
        messages+=("pipx application $app does not work and was not reinstalled$hint")
    done
    reply=($repaired)
}

# Enter the directory of the shell again, when a rebuild has replaced it (internal)
# The path is the same, but the shell is still in the old directory, now removed.
# Usage: _app_python_env_reenter <dir>
# Output: none
_app_python_env_reenter() {
    setopt local_options no_auto_pushd
    local dir=$1 previous=$OLDPWD
    if [[ ! -d $dir ]]; then
        () { local -a reply; _app_python_env_dirs; dir=${reply[1]} }
        [[ -d $dir ]] || return 0
    fi
    # Without chpwd hooks; the first step keeps the directory of "cd -"
    [[ -d $previous ]] && builtin cd -q -- $previous 2>/dev/null
    builtin cd -q -- $dir 2>/dev/null
}

# Create zconfig's main Python virtual environment, or rebuild an outdated one
# A rebuild restores the packages installed on request. Then, in each case, the pipx
# applications that do not work are reinstalled. A current environment is not changed.
# Usage: app_python_env_sync
# Output: none; sets REPLY to "<created|rebuilt|current|failed> <old version> <new version>
#         [<reinstalled pipx application>...]" ("-" for no version), and reply to messages
#         about what failed or was not restored
# Returns: 0 success (reply can have messages), 1 failure: nothing was changed, 2 invalid usage
app_python_env_sync() {
    (( ARGC == 0 )) || return 2
    setopt local_options extended_glob
    local state made_with current action venv here=""
    local -i rc
    local -a messages=()
    app_python_env_state
    state=$REPLY made_with=${reply[2]:--} current=${reply[3]:--}
    if [[ $state == unknown ]]; then
        reply=("The Python environment was left as it is: ${reply[1]}")
        REPLY="failed $made_with $current"
        return 1
    fi
    _app_python_env_dirs
    venv=${reply[1]}

    if [[ $state == current ]]; then
        action=current
        # What an interrupted removal has left
        _app_python_env_drop_backup
    else
        action=${${state/missing/created}/outdated/rebuilt}
        # Before the rebuild, also through a symlink
        [[ $PWD/ == (${venv}|${reply[2]})/* || ${PWD:A}/ == (${venv:A}|${reply[2]:A})/* ]] && here=$PWD
        _app_python_env_build
        rc=$status
        [[ -n $here ]] && _app_python_env_reenter $here
        if (( rc )); then
            reply=("The Python environment could not be ${action}: ${reply[1]}")
            REPLY="failed $made_with $current"
            return 1
        fi
        messages=("${reply[@]}")
        _app_python_version $venv/bin/python && current=$REPLY
    fi
    # Not over another active environment, unless this one is new
    if [[ $action != current ]] || (( ! ${path[(Ie)$venv/bin]} )); then
        app_python_env_activate || messages+=("The Python environment could not be activated: open a new terminal")
    fi

    _app_pipx_repair || messages+=("The pipx applications could not be checked")
    REPLY="$action $made_with $current${reply:+ $reply}"
    reply=("${messages[@]}")
    return 0
}

## Internal helpers

# Resolve pipx executable (internal)
# pipx is installed inside zconfig's main Python virtual environment, so it may
# exist before that venv has been added to PATH in the current shell.
# Usage: _app_pipx_path
# Output: none; sets REPLY to the path of the first pipx that works
# Returns: 0 found, 1 not found, 2 invalid usage
_app_pipx_path() {
    (( ARGC == 0 )) || return 2
    REPLY=""
    local candidate
    local -aU candidates=($^path/pipx(N:a) "${VENVDIR:-$HOME/.local/venv}/python/bin/pipx")
    for candidate in $candidates; do
        # Run it: after an upgrade of Python the script stays, but its interpreter is gone
        [[ -x $candidate ]] && _app_python_run "$candidate" --version &>/dev/null || continue
        REPLY=$candidate
        return 0
    done
    return 1
}

# Validate manager/type pair and manager availability (internal)
# Usage: _app_validate <manager> [type]
# Output: none; for pipx, sets REPLY to its path (see app_manager_available)
# Returns: 0 valid and available, 1 manager unavailable, 2 invalid usage
_app_validate() {
    case $1 in
        brew)      [[ -z $2 || $2 == cask ]] || return 2 ;;
        apt|pipx)  [[ -z $2 ]] || return 2 ;;
        *)         return 2 ;;
    esac
    app_manager_available "$1"
}

# Run a brew subcommand non-interactively (internal)
# Usage: _app_brew <install|uninstall|upgrade> <package> [cask]
# Returns: brew exit status
_app_brew() {
    local -a cmd=(brew $1 -q)
    [[ $3 == cask ]] && cmd+=(--cask)
    # Assignment prefix instead of `env`: no extra fork
    HOMEBREW_NO_ASK=1 HOMEBREW_AUTO_UPDATE_QUIET=1 $cmd "$2"
}

## Installer

# Get the commands of the tools that install.sh installs
# The arrays "utils" of install.sh are the only list of them. They are read as text,
# and nothing in the file is run. Names with a variable are left out.
# Usage: get_installer_tools
# Output: commands, one per line; also sets reply
# Returns: 0 success, 1 an array is missing, empty or has another format, 2 invalid usage
get_installer_tools() {
    reply=()
    (( ARGC == 0 )) || return 2
    local file=${ZDOTDIR:-}/install.sh line in_function="" in_array=""
    local -a names=() match mbegin mend
    local -A entries=()
    [[ -r $file ]] || return 1
    for line in "${(@f)$(<$file)}"; do
        if [[ $line =~ '^(install_core_utils|install_extra_utils)\(\)' ]]; then
            in_function=${match[1]}
        elif [[ -n $in_array ]]; then
            if [[ $line =~ '^[[:space:]]*"([^":]+):[^"]*"[[:space:]]*(#.*)?$' ]]; then
                (( entries[$in_array]++ ))
                [[ ${match[1]} == *\$* ]] || names+=(${match[1]})
            elif [[ $line =~ '^[[:space:]]*\)' ]]; then
                in_array=""
            elif [[ ! $line =~ '^[[:space:]]*(#.*)?$' ]]; then
                return 1
            fi
        elif [[ $line == '}' ]]; then
            in_function=""
        elif [[ -n $in_function && $line =~ '^[[:space:]]*local utils=\($' ]]; then
            in_array=$in_function
        fi
    done
    [[ -z $in_array ]] && (( ${#entries} == 2 )) || return 1
    reply=($names)
    print -rl -- $reply
}

## Package manager operations

# Check whether a package manager required by zapp is available
# Usage: app_manager_available <brew|apt|pipx>
# Output: none; for pipx, sets REPLY to the path of the one that works
# Returns: 0 available, 1 unavailable, 2 invalid usage
app_manager_available() {
    (( ARGC == 1 )) || return 2
    case $1 in
        brew) (( ${+commands[brew]} )) ;;
        apt)  (( ${+commands[apt-get]} && ${+commands[dpkg-query]} )) ;;
        pipx) _app_pipx_path ;;
        *)    return 2 ;;
    esac
}

# Check whether a package is installed by a specific package manager
# Usage: app_is_installed <brew|apt|pipx> <package> [cask]
# Returns: 0 installed, 1 not installed or manager unavailable, 2 invalid usage
app_is_installed() {
    (( ARGC >= 2 && ARGC <= 3 )) || return 2
    local manager=$1 package=$2 type=$3
    _app_validate "$manager" "$type" || return

    case $manager in
        brew)
            if [[ $type == cask ]]; then
                brew list --cask --versions "$package" &>/dev/null
            else
                brew list --formula --versions "$package" &>/dev/null
            fi
            ;;
        apt)
            [[ $(dpkg-query -W -f='${Status}' "$package" 2>/dev/null) == "install ok installed" ]]
            ;;
        pipx)
            local output line
            output=$(_app_python_run "$REPLY" list --short 2>/dev/null) || return 1
            for line in "${(@f)output}"; do
                [[ ${line%% *} == "$package" ]] && return 0
            done
            return 1
            ;;
    esac
}

# List the installed packages of a manager, with one call of it
# Formulae are listed under their aliases too (python3 for python@3.14), as
# app_is_installed accepts them.
# Usage: get_installed_apps <brew|apt|pipx> [cask]
# Output: names, one per line; also sets reply
# Returns: 0 success (reply can be empty), 1 manager unavailable or failed, 2 invalid usage
get_installed_apps() {
    reply=()
    (( ARGC == 1 || ARGC == 2 )) || return 2
    local manager=$1 type=${2:-} output alias
    local -a names=()
    _app_validate "$manager" "$type" || return
    case $manager in
        brew)
            output=$(brew list --${type:-formula} -1 2>/dev/null) || return 1
            names=(${(f)output})
            if [[ -z $type ]]; then
                # opt/ has a link to the Cellar for every name of a formula
                for alias in ${commands[brew]:h:h}/opt/*(N@); do
                    (( ${names[(Ie)${${alias:A}:h:t}]} )) && names+=(${alias:t})
                done
            fi
            ;;
        apt)
            output=$(dpkg-query -W -f='${Status}|${Package}\n' 2>/dev/null) || return 1
            names=(${${(M)${(f)output}:#install ok installed\|*}#*\|})
            ;;
        pipx)
            output=$(_app_python_run "$REPLY" list --short 2>/dev/null) || return 1
            names=(${${(f)output}%% *})
            ;;
    esac
    reply=(${(u)names})
    (( ${#reply} )) && print -rl -- $reply
    return 0
}

# Install a package non-interactively
# Usage: app_install <brew|apt|pipx> <package> [cask]
# Returns: 0 success or already installed, 1 execution error, 2 invalid usage
app_install() {
    (( ARGC >= 2 && ARGC <= 3 )) || return 2
    local manager=$1 package=$2 type=$3
    _app_validate "$manager" "$type" || return
    local pipx_cmd=$REPLY
    # pipx: the PATH helper is used only when BINDIR is missing from PATH
    [[ $manager == pipx ]] && { (( ${+functions[path_append]} )) || return 1 }

    app_is_installed "$manager" "$package" "$type" && return 0

    case $manager in
        brew)
            _app_brew install "$package" "$type" || return
            ;;
        apt)
            sudo apt-get install -y -qq "$package" || return
            ;;
        pipx)
            local pipx_bin=${BINDIR:-$HOME/.local/bin}
            command mkdir -p -- "$pipx_bin" || return 1
            PIPX_BIN_DIR=$pipx_bin _app_python_run "$pipx_cmd" install --quiet "$package" || return
            # Expose pipx applications immediately without changing zconfig's
            # established PATH priority. Append BINDIR only when it is absent.
            (( ${path[(Ie)$pipx_bin]} )) || path_append "$pipx_bin" || return
            ;;
    esac
    rehash
}

# Upgrade an installed package non-interactively
# Usage: app_upgrade <brew|apt|pipx> <package> [cask]
# Returns: 0 success, 1 not installed or execution error, 2 invalid usage
app_upgrade() {
    (( ARGC >= 2 && ARGC <= 3 )) || return 2
    local manager=$1 package=$2 type=$3
    _app_validate "$manager" "$type" || return
    local pipx_cmd=$REPLY
    app_is_installed "$manager" "$package" "$type" || return 1

    case $manager in
        brew)
            _app_brew upgrade "$package" "$type" || return
            ;;
        apt)
            # --only-upgrade: never installs a package that is missing
            sudo apt-get install --only-upgrade -y -qq "$package" || return
            ;;
        pipx)
            _app_python_run "$pipx_cmd" upgrade --quiet "$package" || return
            ;;
    esac
    rehash
}

# Remove a package non-interactively
# Usage: app_remove <brew|apt|pipx> <package> [cask]
# Returns: 0 success or already absent, 1 execution error, 2 invalid usage
app_remove() {
    (( ARGC >= 2 && ARGC <= 3 )) || return 2
    local manager=$1 package=$2 type=$3
    _app_validate "$manager" "$type" || return
    local pipx_cmd=$REPLY

    app_is_installed "$manager" "$package" "$type" || return 0

    case $manager in
        brew)
            _app_brew uninstall "$package" "$type" || return
            ;;
        apt)
            sudo apt-get remove -y -qq "$package" || return
            ;;
        pipx)
            PIPX_BIN_DIR=${BINDIR:-$HOME/.local/bin} _app_python_run "$pipx_cmd" uninstall --quiet "$package" || return
            ;;
    esac
    rehash
}

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
