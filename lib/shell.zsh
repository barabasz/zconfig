#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start ${0:A}

##
# Shell and terminal related functions
# Depends on: print.zsh (output), system.zsh (OS detection), zsh/terminfo
##

## Information

# Get zsh version
# Usage: shell_version
# Output: version number, e.g. "5.9" (stdout); also sets REPLY
# Returns: 0 success, 2 invalid usage
shell_version() {
    (( ARGC == 0 )) || return 2
    REPLY=$ZSH_VERSION
    print -r -- "$REPLY"
}
# Alias: shell_ver (old name)
functions[shell_ver]=$functions[shell_version]

# Get current shell name
# Usage: shell_name
# Output: shell name, e.g. "zsh" (stdout); also sets REPLY
# Returns: 0 success, 2 invalid usage
shell_name() {
    (( ARGC == 0 )) || return 2
    REPLY=$ZSH_NAME
    print -r -- "$REPLY"
}

# Get login shell path ($SHELL environment variable)
# Usage: shell_path
# Output: full path (stdout); also sets REPLY
# Returns: 0 success, 2 invalid usage
shell_path() {
    (( ARGC == 0 )) || return 2
    REPLY=$SHELL
    print -r -- "$REPLY"
}

# Get shell level (nesting depth)
# Usage: shell_level
# Output: nesting level, 1 = top level (stdout); also sets REPLY
# Returns: 0 success, 2 invalid usage
shell_level() {
    (( ARGC == 0 )) || return 2
    REPLY=${SHLVL:-1}
    print -r -- "$REPLY"
}

# Get parent process name
# Usage: parent_process
# Output: process name (stdout); also sets REPLY
# Returns: 0 success, 1 unknown, 2 invalid usage
parent_process() {
    (( ARGC == 0 )) || return 2
    if [[ -r $_SYSTEM_ROOT/proc/$PPID/comm ]]; then
        # Linux: read /proc directly (no fork)
        REPLY=$(<$_SYSTEM_ROOT/proc/$PPID/comm)
    else
        # macOS/BSD: ps (comm= removes the header)
        REPLY=$(command ps -p $PPID -o comm= 2>/dev/null)
        REPLY=${REPLY:t}
    fi
    [[ -n $REPLY ]] || return 1
    print -r -- "$REPLY"
}

## State checks

# Check if running in interactive shell
# Usage: is_interactive
# Returns: 0 true, 1 false, 2 invalid usage
is_interactive() {
    (( ARGC == 0 )) || return 2
    [[ -o interactive ]]
}

# Check if running in login shell
# Usage: is_login_shell
# Returns: 0 true, 1 false, 2 invalid usage
is_login_shell() {
    (( ARGC == 0 )) || return 2
    [[ -o login ]]
}

# Check if running inside a subshell
# Usage: is_subshell
# Returns: 0 true, 1 false, 2 invalid usage
is_subshell() {
    (( ARGC == 0 )) || return 2
    (( ZSH_SUBSHELL > 0 ))
}

# Check if the calling code is being sourced (not executed directly)
# ZSH_EVAL_CONTEXT lists the evaluation stack, e.g. "toplevel:file:shfunc"
# when a function is called from a sourced file.
# Usage: is_sourced
# Returns: 0 true, 1 false, 2 invalid usage
is_sourced() {
    (( ARGC == 0 )) || return 2
    [[ $ZSH_EVAL_CONTEXT == *:file* ]]
}

# Check if running as root
# Usage: is_root
# Returns: 0 true, 1 false, 2 invalid usage
is_root() {
    (( ARGC == 0 )) || return 2
    (( EUID == 0 ))
}

# Check if running under tmux
# Usage: is_tmux
# Returns: 0 true, 1 false, 2 invalid usage
is_tmux() {
    (( ARGC == 0 )) || return 2
    [[ -n $TMUX ]]
}

# Check if running under GNU screen
# Usage: is_screen
# Returns: 0 true, 1 false, 2 invalid usage
is_screen() {
    (( ARGC == 0 )) || return 2
    [[ -n $STY ]]
}

# Check if running via SSH
# Usage: is_ssh
# Returns: 0 true, 1 false, 2 invalid usage
is_ssh() {
    (( ARGC == 0 )) || return 2
    [[ -n $SSH_CLIENT || -n $SSH_TTY || -n $SSH_CONNECTION ]]
}

## Configuration and management

# Get default (login) shell for current user
# Usage: get_default_shell
# Output: path to default shell (stdout); also sets REPLY
# Returns: 0 success, 1 unknown, 2 invalid usage
get_default_shell() {
    (( ARGC == 0 )) || return 2
    REPLY=""
    if is_macos; then
        # dscl output: "UserShell: /bin/zsh"
        local record
        record=$(command dscl . -read /Users/$USER UserShell 2>/dev/null)
        REPLY=${record##* }
    elif (( ${+commands[getent]} )); then
        # getent respects LDAP/NIS/local; shell is the last field
        local ent
        ent=$(getent passwd "$USER" 2>/dev/null) && REPLY=${ent##*:}
    fi
    [[ -n $REPLY ]] || return 1
    print -r -- "$REPLY"
}

# Set default shell for current user
# Usage: set_default_shell <path/to/shell>
# Returns: 0 success, 1 failure, 2 invalid usage, 127 chsh not found
set_default_shell() {
    (( ARGC == 1 )) || { _lib_usage "set_default_shell /path/to/shell"; return }
    local new_shell="$1"

    if [[ ! -x "$new_shell" ]]; then
        printe "Shell '$new_shell' not executable or found."
        return 1
    fi

    get_available_shells >/dev/null
    if (( ! ${reply[(Ie)$new_shell]} )); then
        printe "Shell '$new_shell' is not listed in /etc/shells."
        printi "Add it to /etc/shells first (requires sudo)."
        return 1
    fi

    if (( ! ${+commands[chsh]} )); then
        printe "'chsh' command not found."
        return 127
    fi

    printi "Changing shell to $new_shell (password may be required)..."
    if chsh -s "$new_shell"; then
        prints "Default shell changed. Please re-login."
    else
        printe "Failed to change shell."
        return 1
    fi
}

# Get available shells from /etc/shells
# Usage: get_available_shells
# Output: shells, one per line (stdout); also sets reply
# Returns: 0 success, 1 /etc/shells not readable, 2 invalid usage
get_available_shells() {
    (( ARGC == 0 )) || return 2
    reply=()
    [[ -r $_SYSTEM_ROOT/etc/shells ]] || return 1
    local -a lines=("${(@f)$(<$_SYSTEM_ROOT/etc/shells)}")
    # Drop comments and empty lines
    reply=(${${lines:#\#*}:#})
    print -rl -- $reply
}

# Reload shell configuration by replacing the current shell with a login shell
# Background jobs would be lost, so the reload is refused while jobs exist
# Usage: reload_shell [-f|--force]
# Returns: 1 refused because of running jobs, 2 invalid usage (on success it does not return)
reload_shell() {
    local -a force
    zparseopts -D f=force -force=force
    (( ARGC == 0 )) || return 2
    if (( ${#jobstates} && ! ${#force} )); then
        str_plural ${#jobstates} "background job" >/dev/null
        printw "$REPLY would be lost."
        printi "Finish what is running first, or use: reload_shell --force"
        return 1
    fi
    printi "Reloading zconfig..."
    exec zsh -l
}

# Reload zconfig code in the current shell without restarting it:
# recompiles changed files, re-sources lib/ and re-autoloads all functions/,
# with the user's $ZCONFDIR/lib and $ZCONFDIR/functions after them
# (otherwise an already loaded function keeps its old body until a new shell).
# Startup files, inc/, apps/ and plugins are not re-read: use reload_shell for them.
# Usage: reload_zconfig [-q|--quiet]
# Returns: 0 success, 1 at least one lib file failed to load, 2 invalid usage
reload_zconfig() {
    local -a quiet_opt
    zparseopts -D q=quiet_opt -quiet=quiet_opt
    (( ARGC == 0 )) || return 2
    # Aliases defined at startup (e.g. global alias G='| grep') must not expand
    # inside re-sourced function definitions
    setopt localoptions noaliases
    local name
    local -a names=()
    local -i failed=0

    (( ZSH_AUTOCOMPILE )) && compile_zsh_config -q

    if (( ZSH_LOAD_LIB )) && [[ -d $ZSH_LIB_DIR ]]; then
        source_zsh_dir "$ZSH_LIB_DIR" || failed=1
        if [[ -n ${ZCONFDIR:-} ]]; then
            source_zsh_dir -t "$ZCONFDIR/lib" || failed=1
        fi
        # Re-sourced files are tracked again; keep each file listed once
        (( ${+ZFILES_ORDER} )) && ZFILES_ORDER=(${(u)ZFILES_ORDER})
    fi

    if (( ZSH_LOAD_USER_FUNCS )) && [[ -d $ZSH_FUNCS_DIR ]]; then
        # Same selection as autoload_dir: not hidden, not private (_*)
        names=($ZSH_FUNCS_DIR/[^_.]*(N.:t))
        [[ -n ${ZCONFDIR:-} ]] && names+=($ZCONFDIR/functions/[^_.]*(N-.:t))
        names=(${(u)names:#*.zwc})
        for name in $names; do
            # A function of lib/ wins over a command of the same name, as at startup
            if [[ ${functions_source[$name]:-} == $ZSH_LIB_DIR/* ]] ||
               [[ -n ${ZCONFDIR:-} && ${functions_source[$name]:-} == $ZCONFDIR/lib/* ]]; then
                names=("${(@)names:#$name}")
                continue
            fi
            # Safe even for the running function: it finishes with its old body
            (( ${+functions[$name]} )) && unfunction $name
        done
        # The same calls as in .zshrc: they also add a directory of the user made
        # since then to fpath, whose order decides where a shared name comes from
        autoload_dir "$ZSH_FUNCS_DIR"
        [[ -n ${ZCONFDIR:-} ]] && autoload_dir -a "$ZSH_FUNCS_DIR" "$ZCONFDIR/functions"
        # New commands; completions that the user has set since the start stay
        register_completions -k
    fi

    if (( failed )); then
        printw "zconfig reloaded with errors (see above)."
        return 1
    fi
    (( ${#quiet_opt} )) || prints "zconfig reloaded (${#names} functions)."
    return 0
}

## Startup files of zconfig

# List zconfig startup files changed outside git, e.g. by "conda init"
# Installers write to ${ZDOTDIR:-$HOME}/.zshrc, which is a file of the repository;
# the change is lost on reinstallation and stops "git pull --rebase" (zupdate).
# Usage: get_changed_startup_files
# Output: names of the changed files, one per line; also sets reply
# Returns: 0 at least one changed, 1 none or not a git repository, 2 invalid usage
get_changed_startup_files() {
    (( ARGC == 0 )) || return 2
    reply=()
    (( ${+commands[git]} )) && [[ -n ${ZDOTDIR:-} && -e $ZDOTDIR/.git ]] || return 1
    local out
    out=$(git -C "$ZDOTDIR" status --porcelain -- .zshenv .zshrc .zprofile .zlogin .zlogout 2>/dev/null) ||
        return 1
    # Porcelain lines are "XY name"
    reply=(${${(f)out}#???})
    (( ${#reply} )) || return 1
    print -rl -- $reply
}

# Get the startup time of this shell: the sum of the load times of the startup
# files (.zshenv, .zshrc, ...) only, as each of them includes the files it sources
# (the total of zfiles)
# Usage: get_startup_time
# Output: milliseconds with a dot in every locale, e.g. "95.48" (stdout); also sets REPLY
# Returns: 0 success, 1 not tracked (no startup file in ZFILES_TIME, REPLY="0.00"), 2 invalid usage
get_startup_time() {
    (( ARGC == 0 )) || return 2
    local file
    local -F total=0
    local -i found=0
    for file in ${(k)ZFILES_TIME}; do
        [[ ${file:t} == .z* ]] || continue
        (( total += ${ZFILES_TIME[$file]:-0}, found++ ))
    done
    # LC_ALL, if set, would win over LC_NUMERIC
    local LC_ALL=C
    printf -v REPLY "%.2f" $total
    print -r -- "$REPLY"
    (( found ))
}

# List startup files in the home directory, which zsh never reads
# ZDOTDIR points to zconfig, but installers such as Homebrew still write to them.
# Usage: get_orphaned_startup_files
# Output: paths of the files, one per line; also sets reply
# Returns: 0 at least one found, 1 none, 2 invalid usage
get_orphaned_startup_files() {
    (( ARGC == 0 )) || return 2
    reply=()
    [[ -n ${ZDOTDIR:-} && ${ZDOTDIR:A} != ${HOME:A} ]] || return 1
    reply=($HOME/.(zshrc|zprofile|zlogin|zlogout)(N))
    (( ${#reply} )) || return 1
    print -rl -- $reply
}

# Get the user file in $ZCONFDIR for what was added to a startup file
# There is no zprofile.zsh: what goes to .zprofile (mostly PATH) fits zshenv.zsh.
# Usage: get_user_startup_file <startup file>
# Example: get_user_startup_file ~/.zprofile -> ~/.config/zconfig/zshenv.zsh
# Output: path of the user file; also sets REPLY
# Returns: 0 success, 1 not a startup file, 2 invalid usage
get_user_startup_file() {
    (( ARGC == 1 )) || return 2
    REPLY=""
    case ${1:t} in
        .zshenv|.zprofile) REPLY=$ZCONFDIR/zshenv.zsh ;;
        .zshrc|.zlogin|.zlogout) REPLY=$ZCONFDIR/${${1:t}#.}.zsh ;;
        *) return 1 ;;
    esac
    print -r -- "$REPLY"
}

# Get the options that differ from the zsh defaults, as setopt lists them (an
# option that is on by default and now off as no<name>). Read in this shell, not
# in a subshell, which drops e.g. zle and monitor; a function that sets local
# options must call it before them, or it gets those too.
# Usage: get_shell_options
# Output: sorted option names, one per line; also sets reply
# Returns: 0 success, 2 invalid usage
get_shell_options() {
    (( ARGC == 0 )) || return 2
    # =(:) is a temporary file under $TMPPREFIX (not TMPDIR), which zsh removes
    # when the anonymous function returns; setopt itself runs in this shell
    () { setopt >| $1; reply=(${(fo)"$(<$1)"}) } =(:)
    print -rl -- $reply
}

## Terminal info

# Get terminal type
# Usage: terminal_type
# Output: $TERM or "unknown" (stdout); also sets REPLY
# Returns: 0 success, 2 invalid usage
terminal_type() {
    (( ARGC == 0 )) || return 2
    REPLY=${TERM:-unknown}
    print -r -- "$REPLY"
}

# Get the terminal program, e.g. for a bug report
# kitty, Alacritty and Windows Terminal do not set TERM_PROGRAM, and over ssh
# only TERM and iTerm2's LC_TERMINAL usually arrive, so these are checked too.
# Usage: terminal_program
# Output: name and version if known, e.g. "iTerm.app 3.5.0", "kitty" (stdout); also sets REPLY
# Returns: 0 success, 1 unknown (REPLY="unknown"), 2 invalid usage
terminal_program() {
    (( ARGC == 0 )) || return 2
    if [[ -n ${TERM_PROGRAM:-} ]]; then
        REPLY="$TERM_PROGRAM${TERM_PROGRAM_VERSION:+ $TERM_PROGRAM_VERSION}"
    elif [[ -n ${LC_TERMINAL:-} ]]; then
        REPLY="$LC_TERMINAL${LC_TERMINAL_VERSION:+ $LC_TERMINAL_VERSION}"
    elif [[ -n ${KITTY_WINDOW_ID:-} || ${TERM:-} == xterm-kitty ]]; then
        REPLY=kitty
    elif [[ -n ${ALACRITTY_WINDOW_ID:-} || ${TERM:-} == alacritty ]]; then
        REPLY=Alacritty
    elif [[ ${TERM:-} == xterm-ghostty ]]; then
        REPLY=ghostty
    elif [[ -n ${WT_SESSION:-} ]]; then
        REPLY="Windows Terminal"
    else
        REPLY=unknown
        print -r -- "$REPLY"
        return 1
    fi
    print -r -- "$REPLY"
}

# Check if stdout is a terminal that supports at least 8 colors (terminfo)
# Usage: is_color_terminal
# Returns: 0 true, 1 false, 2 invalid usage
is_color_terminal() {
    (( ARGC == 0 )) || return 2
    [[ -t 1 ]] || return 1
    (( ${terminfo[colors]:-0} >= 8 ))
}

# Get number of terminal columns
# Usage: terminal_columns
# Output: columns (stdout); also sets REPLY
# Returns: 0 success, 2 invalid usage
terminal_columns() {
    (( ARGC == 0 )) || return 2
    # 0 without a terminal
    REPLY=$(( COLUMNS > 0 ? COLUMNS : 80 ))
    print -r -- "$REPLY"
}

# Get number of terminal lines
# Usage: terminal_lines
# Output: lines (stdout); also sets REPLY
# Returns: 0 success, 2 invalid usage
terminal_lines() {
    (( ARGC == 0 )) || return 2
    REPLY=$(( LINES > 0 ? LINES : 24 ))
    print -r -- "$REPLY"
}

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
