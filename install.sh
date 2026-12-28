#!/bin/bash
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# zconfig installer script
# Usage: /bin/bash -c "$(curl -fsSL https://zconfig.barabasz.in)"
#
# This script installs zconfig by:
#  1. Checking system requirements (macOS or Debian-based Linux) and asking
#     everything it has to ask: about local changes, your settings, and for sudo
#  2. Installing sudo and updating system packages (Linux only)
#  3. Generating English and regional locales, then installing core utilities (Linux only)
#  4. Installing git (xcode-select on macOS, apt on Linux)
#  5. Installing Homebrew (if not present)
#  6. Installing extra utilities like 7-Zip, eza, fzf, etc.
#  7. Installing the Z shell itself
#  8. Installing oh-my-posh, the prompt engine, with Homebrew
#  9. Cloning the zconfig repository to a temporary directory
# 10. Replacing any existing installation with the new clone; the old one comes
#     back when a later step fails
# 11. Creating symlink ~/.zshenv -> ~/.local/share/zconfig/.zshenv
# 12. Minimizing login info: .hushlogin, MOTD scripts (Linux only)
# 13. Setting zsh as default shell
# 14. Removing the old installation, and your old settings if you chose so
# 15. Starting zsh with new configuration
# Primary test targets: current macOS and Ubuntu Server.
# Older distribution releases are not a compatibility target.

## Configuration

SCRIPT_VERSION="0.11.0"
SCRIPT_DATE="2026-12-28"
ZCONFIG_REPO="https://github.com/barabasz/zconfig.git"
ZSHENV_LINK="$HOME/.zshenv"

# Linux timezone; set it empty to keep the timezone of the system
ZCONFIG_TIMEZONE=${ZCONFIG_TIMEZONE-Europe/Warsaw}

# Regional formats; the default must match ZSH_LOCALE in inc/zconfig.zsh
DEFAULT_LOCALE="pl_PL.UTF-8"
ZCONFIG_LOCALE=${ZCONFIG_LOCALE:-$DEFAULT_LOCALE}

XDG_CONFIG_HOME=${XDG_CONFIG_HOME:-$HOME/.config}
XDG_CACHE_HOME=${XDG_CACHE_HOME:-$HOME/.cache}
XDG_BIN_HOME=${XDG_BIN_HOME:-$HOME/.local/bin}
XDG_LIB_HOME=${XDG_LIB_HOME:-$HOME/.local/lib}
XDG_TMP_HOME=${XDG_TMP_HOME:-$HOME/.local/tmp}
XDG_DATA_HOME=${XDG_DATA_HOME:-$HOME/.local/share}
XDG_STATE_HOME=${XDG_STATE_HOME:-$HOME/.local/state}
TEMP=${TEMP:-$XDG_TMP_HOME}

# Code directory; any location works, because .zshenv finds it from its own path
ZCONFIG_DIR=${ZCONFIG_DIR:-$XDG_DATA_HOME/zconfig}

# User configuration: moved to a backup or removed only when the user says so;
# otherwise the installer creates at most a missing zconfig.zsh
ZCONFDIR="$XDG_CONFIG_HOME/zconfig"

# Ensure directories exist
mkdir -p "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_BIN_HOME" "$XDG_LIB_HOME" "$XDG_TMP_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" || exit 1

# Logging - clean log + verbose debug log
LOGFILE="$XDG_TMP_HOME/zconfig_$(date +%Y%m%d_%H%M%S).log"
DEBUGLOG="${LOGFILE%.log}.debug.log"
# Both advertised logs must exist even when installation stops during bootstrap.
if ! touch "$LOGFILE" "$DEBUGLOG"; then
    printf 'Cannot create installation logs in %s\n' "$XDG_TMP_HOME" >&2
    exit 1
fi

# Step counter - UPDATE THIS when adding/removing installation steps!
# macOS: 10 steps, Linux: 15 steps (set dynamically after OS detection)
TOTAL_STEPS=10
STEP_NUM=0

URL_HOMEBREW="https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh"

# State of the replacement, for a rollback (see rollback_installation)
ZCONFIG_TMP=""       # Own temporary directory next to ZCONFIG_DIR
OLD_CODE=""          # Where the old installation is kept until the end
OLD_CODE_BACKUP=""   # Where it goes then; empty: it is removed
OLD_ZSHENV=""        # Where the old ~/.zshenv is kept
NEW_LINK=0           # 1 when ~/.zshenv is the link made by this run
INSTALL_DONE=0       # 1 when all required steps have succeeded
CLONING=0            # 1 while git clone runs in background
SPIN_PID=""          # Background command of the spinner

# Answers given at the beginning
WORK_CHECKED=0       # 1 when the old code was checked for local work
WORK_LIST=""         # What was found, one item per line
CONF_STATE=""        # State of ZCONFDIR (see user_config_state)
CONF_ACTION=keep     # keep, backup, delete or unlink

# Interactive mode (0 = automatic, 1 = ask questions)
INTERACTIVE=${INTERACTIVE:-0}

# Bootstrap Linux with the always-available C locale. Requested UTF-8 locales
# may not exist yet on a minimal installation; configure_locales generates them.
if [[ "$(uname -s)" == "Linux" ]]; then
    export LANG=C LC_ALL=C LANGUAGE=C
else
    export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8
fi

# Make installer-managed user executables available before installing them.
case ":$PATH:" in
    *":$XDG_BIN_HOME:"*) ;;
    *) export PATH="$XDG_BIN_HOME:$PATH" ;;
esac

# Homebrew environment - cleaner output
export HOMEBREW_NO_ENV_HINTS=1
export HOMEBREW_NO_EMOJI=1

## Colors and output functions (bash/zsh compatible)
# Same color scheme as inc/colors.zsh

if [[ -t 1 ]]; then
    r=$'\033[0;31m'     # red
    g=$'\033[0;32m'     # green
    y=$'\033[0;33m'     # yellow
    b=$'\033[0;34m'     # blue
    c=$'\033[0;36m'     # cyan
    w=$'\033[0;37m'     # white
    d=$'\033[0;90m'     # dimmed (bright black) - for comments
    x=$'\033[0m'        # reset
else
    r='' g='' y='' b='' c='' w='' d='' x=''
fi

# Styled name (must be after colors)
ZCONFIG="${g}zconfig${x}"

# Installation tracking
INSTALLED=()
SKIPPED=()
FAILED_TOOLS=()

# Linux retains the password only in shell memory until cleanup. It is used
# solely by sudo -S -v (authentication), never as the stdin of a command.
SUDO_PASS=""
export -n SUDO_PASS
SUDO_PASSWORD_READY=0
SUDO_ACCESS_DENIED=0
SUDO_INITIALIZED=0

# PID of background sudo keep-alive loop (both platforms)
SUDO_KEEPALIVE_PID=""

# Timing - record start time
START_TIME=$SECONDS

# Generate repeated character string
# Usage: repeat_char "char" count
repeat_char() {
    local char="$1" count="$2" result="" i
    for ((i=0; i<count; i++)); do result+="$char"; done
    printf '%s' "$result"
}

# Get elapsed time in MM:SS format
get_elapsed_time() {
    local elapsed=$((SECONDS - START_TIME))
    local minutes=$((elapsed / 60))
    local seconds=$((elapsed % 60))
    printf "%02d:%02d" $minutes $seconds
}

# Log message to file only (not displayed to user)
# Strips installer color codes before writing
# Usage: print_log "message"
print_log() {
    local clean="$1" color
    for color in "$r" "$g" "$y" "$b" "$c" "$w" "$d" "$x"; do
        [[ -n "$color" ]] && clean="${clean//"$color"/}"
    done
    printf '%s\n' "$clean" >> "$LOGFILE"
}

# Print title in a box (used at script start)
# ▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁
# █ zconfig installer v0.5 █
# ▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔
print_title() {
    local text="$1"
    local len=$((${#text} + 4))
    printf "${y}$(repeat_char '▁' "$len")\n"
    printf "${y}█ ${w}%s${y} █\n" "$text"
    printf "$(repeat_char '▔' "$len")${x}\n"
    # Log title to file
    {
        echo ""
        echo "$(repeat_char '=' 60)"
        echo "$text"
        echo "Date: $(date '+%Y-%m-%d %H:%M:%S %Z %z')"
        echo "$(repeat_char '=' 60)"
    } >> "$LOGFILE"
}

# Print section header with step counter and elapsed time
# █ 2/9: git setup (elapsed: 00:03)
# ▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔
print_header() {
    ((STEP_NUM++))
    local elapsed
    elapsed=$(get_elapsed_time)
    local text="${STEP_NUM}/${TOTAL_STEPS}: $1"
    local text_elapsed=" ${w}(elapsed: ${elapsed})${x}"
    local len=$((${#text} + 2))

    printf "\n${y}█ %s${x}%s\n" "$text" "$text_elapsed"
    printf "${y}$(repeat_char '▔' "$len")${x}\n"

    # Log section to file
    {
        echo ""
        print_log "█ SECTION $text"
        echo "█ Time: $(date '+%Y-%m-%d %H:%M:%S %Z %z')"
        echo "█ Elapsed: $elapsed"
        echo "$(repeat_char '▔' 40)"
    } >> "$LOGFILE"
}

# Print end header (green, for completion)
print_end_header() {
    local text="$1"
    local elapsed
    elapsed=$(get_elapsed_time)
    local text_elapsed=" ${w}(total: ${elapsed})${x}"
    local len=$((${#text} + 4))

    printf "\n${g}$(repeat_char '▁' "$len")\n"
    printf "${g}█ ${w}%s${g} █${x}%s\n" "$text" "$text_elapsed"
    printf "${g}$(repeat_char '▔' "$len")${x}\n\n"
}

print_success() {
    printf "${g}✓${x} %s\n" "$1"
    print_log "SUCCESS: $1"
}

print_error() {
    printf "${r}✗${x} %s\n" "$1" >&2
    print_log "ERROR: $1"
}

print_warning() {
    printf "${y}!${x} %s\n" "$1"
    print_log "WARNING: $1"
}

print_info() {
    printf "${c}→${x} %s\n" "$1"
    print_log "INFO: $1"
}

print_comment() {
    printf "${d}# %s${x}\n" "$1"
}

## Helper functions

# Detect OS type and set TOTAL_STEPS accordingly
detect_os() {
    case "$(uname -s)" in
        Darwin)
            OS_TYPE="macos"
            TOTAL_STEPS=10  # macOS has fewer steps (no sudo, apt, etc.)
            ;;
        Linux)
            if [[ -f /etc/os-release ]]; then
                . /etc/os-release
                if [[ "$ID" == "debian" || "$ID_LIKE" == *"debian"* ]]; then
                    OS_TYPE="debian"
                    TOTAL_STEPS=15  # Linux has additional steps
                else
                    OS_TYPE="linux-other"
                fi
            else
                OS_TYPE="linux-unknown"
            fi
            ;;
        *)
            OS_TYPE="unknown"
            ;;
    esac
}

# Check if command exists
cmd_exists() {
    command -v "$1" &>/dev/null
}

# Get version of a command (searches all output lines for version pattern)
# Usage: get_version <command>
# Returns: version string or "unknown"
get_version() {
    local cmd="$1"
    cmd_exists "$cmd" || { echo "unknown"; return 1; }

    local output
    if [[ "$cmd" == "7zz" || "$cmd" == "7z" ]]; then
        # 7-Zip has no --version flag; its info command prints the banner.
        output=$("$cmd" i 2>/dev/null) || { echo "unknown"; return 1; }
    elif [[ "$cmd" == "tmux" ]]; then
        # -v enables verbose logging; only -V reports tmux's version.
        output=$("$cmd" -V 2>/dev/null) || { echo "unknown"; return 1; }
    elif [[ "$cmd" == "dasel" ]]; then
        # dasel has no version flags, only a subcommand.
        output=$("$cmd" version 2>/dev/null) || { echo "unknown"; return 1; }
    else
        output=$("$cmd" --version 2>/dev/null) || \
        output=$("$cmd" -v 2>/dev/null) || \
        output=$("$cmd" -V 2>/dev/null) || \
        { echo "unknown"; return 1; }
    fi

    # Extract version number from any line
    local version
    version=$(echo "$output" | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?[[:alpha:]]?' | head -1)
    echo "${version:-unknown}"
}

# Format version for display: (version) with cyan version and white parentheses
fmt_version() {
    local cmd="$1"
    local ver
    ver=$(get_version "$cmd")
    [[ "$ver" != "unknown" ]] && echo " (${c}${ver}${x})"
}

# Get apt package version
# Usage: get_apt_version <package>
get_apt_version() {
    local pkg="$1"
    dpkg -s "$pkg" 2>/dev/null | grep -oP '^Version: \K[0-9]+\.[0-9]+(\.[0-9]+)?' | head -1
}

# Format apt package version for display
fmt_apt_version() {
    local pkg="$1"
    local ver
    ver=$(get_apt_version "$pkg")
    [[ -n "$ver" ]] && echo " (${c}${ver}${x})"
}

# Check if running on Debian-based Linux
is_debian() {
    [[ "$OS_TYPE" == "debian" ]]
}

# Ask yes/no question (default: yes)
# In non-interactive mode, returns yes (0)
confirm() {
    [[ $INTERACTIVE -eq 0 ]] && return 0
    local prompt="$1"
    local response
    printf "${y}?${x} %s [Y/n] " "$prompt"
    read -r response
    [[ -z "$response" || "$response" =~ ^[Yy]$ ]]
}

# Ask yes/no question (default: no)
# In non-interactive mode, returns no (1)
confirm_no() {
    [[ $INTERACTIVE -eq 0 ]] && return 1
    local prompt="$1"
    local response
    printf "${y}?${x} %s [y/N] " "$prompt"
    read -r response
    [[ "$response" =~ ^[Yy]$ ]]
}

# Whether there is somebody to answer a question
has_terminal() {
    [[ -t 0 ]]
}

# Print a path with ~ for the home directory
tilde_path() {
    case "$1" in
        "$HOME") printf '~\n' ;;
        "$HOME"/*) printf '~%s\n' "${1#"$HOME"}" ;;
        *) printf '%s\n' "$1" ;;
    esac
}

# Print a free name for a backup, as get_backup_path in lib/files.zsh
backup_path() {
    local base candidate n=1
    base="${1%/}.bak-$(date +%Y-%m-%d)"
    candidate="$base"
    while [[ -e "$candidate" || -L "$candidate" ]]; do
        n=$((n + 1))
        candidate="$base-$n"
    done
    printf '%s\n' "$candidate"
}

# Whether git can be used: /usr/bin/git on macOS is only a stub, which opens a
# dialog, until the Xcode Command Line Tools are installed
git_usable() {
    cmd_exists git || return 1
    [[ "$OS_TYPE" == "macos" && "$(command -v git)" == /usr/bin/git ]] || return 0
    xcode-select -p &>/dev/null
}

# A clone has a .git directory, a worktree or a submodule a .git file
is_git_dir() {
    [[ -d "$1/.git" || -f "$1/.git" ]]
}

# Whether a path lies in a git working tree. The place of the path itself counts:
# a link at its end is not followed, those above it are. Works without git.
in_git_repo() {
    local dir
    dir=$(dirname "$1")
    while [[ ! -d "$dir" ]]; do dir=$(dirname "$dir"); done
    dir=$(cd "$dir" 2>/dev/null && pwd -P) || return 1
    while true; do
        is_git_dir "${dir%/}" && return 0
        [[ "$dir" == / ]] && return 1
        dir=$(dirname "$dir")
    done
}

# Abort installation due to missing dependency
abort_missing() {
    local dep="$1"
    print_info "${g}$dep${x} is required to install $ZCONFIG."
    print_error "Cannot continue. Exiting."
    return 1
}

## Sudo wrapper functions - separate authentication from command input
# Recover Linux credentials after cache invalidation without another prompt.

# Initialize sudo in the foreground, before any privileged background command.
# Linux: called after install_sudo. macOS: at the beginning, when a later step
# needs it (macos_needs_sudo).
init_sudo() {
    [[ "$SUDO_INITIALIZED" -eq 1 ]] && return 0

    print_log "Sudo implementation: $(sudo --version 2>/dev/null | head -n 1)"
    print_log "Sudo terminal: $(tty 2>/dev/null)"
    if is_debian; then
        print_info "Sudo password required once; authentication can be restored during installation:"
        read_sudo_password || return 1
        # Ensure the supplied password is really checked even if sudo was used
        # earlier in this terminal. Do not combine -k with -v: cache it normally.
        sudo -k >> "$DEBUGLOG" 2>&1 || return 1
        if ! sudo_validate_password; then
            if [[ "$SUDO_ACCESS_DENIED" -eq 1 ]]; then
                print_warning "sudo is installed, but this user is not authorized; root access is needed to finish configuration"
                bootstrap_sudo || return 1
                sudo_validate_password || { print_error "Cannot authenticate after configuring sudo (see $DEBUGLOG)"; return 1; }
            else
                print_error "Cannot authenticate with sudo (see $DEBUGLOG)"
                return 1
            fi
        fi
    else
        # Keep native macOS authentication, including its PAM/Touch ID setup.
        print_info "Administrator access required (sudo may ask for your password):"
        if ! sudo -v; then
            print_error "Cannot obtain sudo access"
            return 1
        fi
    fi

    SUDO_INITIALIZED=1

    # Check the same background context that spin uses. Some sudo policies
    # cache credentials by parent PID rather than by terminal session.
    if ! spin "Checking cached sudo access in background..." sudo_background_check; then
        print_error "Sudo access is unavailable in background commands"
        print_info "Run from an interactive terminal (SSH: use ssh -t) and check $DEBUGLOG"
        return 1
    fi

    sudo_keepalive_start
    print_success "Sudo access ready; authentication is separate from command stdin"
    return 0
}

# Read from the terminal even when the installer itself receives piped input.
read_sudo_password() {
    if ! IFS= read -r -s -p "[sudo] password for $(whoami): " SUDO_PASS </dev/tty; then
        printf '\n'
        print_error "Cannot read sudo password; run from an interactive terminal"
        return 1
    fi
    printf '\n'
    SUDO_PASSWORD_READY=1
}

# This sudo invocation validates credentials only: it executes no child command.
# Suppress xtrace locally so bash -x cannot print the password expansion.
sudo_validate_password() {
    local tracing=0 status diagnostic diagnostic_start=0
    if [[ "$-" == *x* ]]; then
        tracing=1
        set +x
    fi
    [[ -f "$DEBUGLOG" ]] && diagnostic_start=$(wc -l < "$DEBUGLOG")
    # Keep sudo in the original process context: command substitution would
    # change its parent PID and break caches tied to that parent.
    printf '%s\n' "$SUDO_PASS" | LC_ALL=C sudo -S -p '' -v >> "$DEBUGLOG" 2>&1
    status=$?
    diagnostic=$(tail -n "+$((diagnostic_start + 1))" "$DEBUGLOG")
    SUDO_ACCESS_DENIED=0
    case "$diagnostic" in
        # The last pattern is sudo-rs (default on current Ubuntu)
        *"not in the sudoers"*|*"not allowed to run sudo"*|*"may not run sudo"*|*"not allowed to execute"*|*"afraid I can't do that"*) SUDO_ACCESS_DENIED=1 ;;
    esac
    [[ "$tracing" -eq 1 ]] && set -x
    return "$status"
}

# Refresh a usable cache or restore it from the retained Linux password.
sudo_refresh() {
    local status=0
    sudo -n -v >> "$DEBUGLOG" 2>&1 || status=$?
    [[ "$status" -eq 0 ]] && return 0

    print_log "Sudo cache unavailable (exit: $status, shell PID: ${BASHPID:-$$}, elapsed: $(get_elapsed_time))"
    if is_debian && [[ "$SUDO_PASSWORD_READY" -eq 1 ]]; then
        if sudo_validate_password; then
            print_log "Sudo authentication restored from retained password"
            return 0
        fi
    fi
    return 1
}

# Keep a shell parent alive, as apt_run/do_sudo do inside the spinner.
sudo_background_check() {
    sudo_refresh || return 1
    sudo -n true
    local status=$?
    return "$status"
}

# Check privileges after an external installer may have invalidated its cache.
# This runs in the foreground, before more apt or chsh operations are started.
sudo_checkpoint() {
    local stage="$1" status=0
    [[ "$SUDO_INITIALIZED" -eq 1 ]] || return 0
    sudo_keepalive_stop

    if [[ "$OS_TYPE" == "macos" ]]; then
        # The password was given at the beginning: keep it alive for chsh
        if shell_change_needed && sudo_refresh; then
            sudo_keepalive_start
            return 0
        fi
        # Homebrew can invalidate credentials on exit. Formula installation
        # needs no root access; renew natively only for a later privileged call.
        print_log "Sudo keep-alive stopped after $stage; macOS authentication will be renewed only if a privileged command needs it"
        return 0
    fi

    sudo -n true >> "$DEBUGLOG" 2>&1 || status=$?
    print_log "Sudo checkpoint [$stage]: cached command exit=$status"
    if ! sudo_refresh; then
        print_error "Cannot restore sudo access after $stage (see $DEBUGLOG)"
        return 1
    fi
    if ! spin "Checking sudo access after $stage..." sudo_background_check; then
        print_error "Sudo background check failed after $stage (see $DEBUGLOG)"
        return 1
    fi
    sudo_keepalive_start
    print_success "Sudo access verified after $stage"
    return 0
}

# Preserve the command's stdin; never pipe a password into its input.
do_sudo() {
    # macOS may first need sudo when changing the default shell.
    if [[ "$SUDO_INITIALIZED" -ne 1 ]]; then
        init_sudo || return 1
    fi
    if ! sudo_refresh; then
        if [[ "$OS_TYPE" == "macos" ]]; then
            print_info "Administrator access required for ${1:-command} (sudo may ask for your password):"
            sudo -v || { print_error "Cannot renew sudo access"; return 1; }
        else
            print_error "Cannot authenticate before privileged command: ${1:-unknown} (see $DEBUGLOG)"
            return 1
        fi
    fi
    sudo -n "$@" 2>> "$DEBUGLOG"
    local status=$?
    [[ "$status" -ne 0 ]] && print_log "Privileged command failed: ${1:-unknown}, exit=$status"
    return "$status"
}

# Silent apt-get wrapper (no warnings, no needrestart prompts)
# Another apt may hold the lock, e.g. automatic updates on a fresh system or
# after a clock step; wait up to 10 minutes for it instead of failing.
# Usage: apt_run update | upgrade -y | install -y <pkg>
apt_run() {
    local attempt status log_start
    for ((attempt = 1; attempt <= 60; attempt++)); do
        log_start=$(wc -l < "$DEBUGLOG")
        do_sudo env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a \
            apt-get -qq "$@"
        status=$?
        [[ "$status" -eq 0 ]] && return 0
        tail -n "+$((log_start + 1))" "$DEBUGLOG" | grep -q "Could not get lock" || return "$status"
        print_log "apt is locked by another process, waiting (attempt $attempt)"
        sleep 10
    done
    return "$status"
}

# Convenience wrapper for apt install
apt_install() {
    apt_run install -y "$@"
}

# Stop refresh first, then invalidate this session's cached credentials.
cleanup_sudo() {
    sudo_keepalive_stop
    if [[ "$SUDO_INITIALIZED" -eq 1 ]]; then
        sudo -k 2>/dev/null || true
        SUDO_INITIALIZED=0
    fi
    SUDO_PASS=""
    unset SUDO_PASS
    SUDO_PASSWORD_READY=0
}

# Keep sudo credentials cached while a long non-interactive command runs
# (e.g. Homebrew installer with NONINTERACTIVE=1 only uses `sudo -n`)
sudo_keepalive_start() {
    [[ -n "$SUDO_KEEPALIVE_PID" ]] && return 0
    (
        local sleeper=""
        trap '[[ -n "$sleeper" ]] && kill "$sleeper" 2>/dev/null; exit 0' TERM INT
        while kill -0 "$$" 2>/dev/null; do
            if ! sudo_refresh; then
                print_log "WARNING: Sudo keep-alive cannot restore authentication"
                break
            fi
            sleep 20 &
            sleeper=$!
            wait "$sleeper" || break
            sleeper=""
        done
    ) &>/dev/null &
    SUDO_KEEPALIVE_PID=$!
    print_log "Sudo keep-alive started (PID: $SUDO_KEEPALIVE_PID)"
}

sudo_keepalive_stop() {
    [[ -z "$SUDO_KEEPALIVE_PID" ]] && return 0
    kill "$SUDO_KEEPALIVE_PID" 2>/dev/null || true
    wait "$SUDO_KEEPALIVE_PID" 2>/dev/null || true
    SUDO_KEEPALIVE_PID=""
}

# Run command with spinner
# Usage: spin "message" command [args...]
spin() {
    local msg="$1"
    shift
    local frames='|/-\'
    local delay=0.15
    local i=0
    local monitor_was_enabled=0
    [[ "$-" == *m* ]] && monitor_was_enabled=1

    # Log the command being executed (short form to clean log, full to debug)
    print_log "Executing: ${*%% *}"
    echo "█ Executing: $*" >> "$DEBUGLOG"

    # Disable job control messages (shell-agnostic)
    if [[ -n "$ZSH_VERSION" ]]; then
        setopt LOCAL_OPTIONS NO_MONITOR NO_NOTIFY
    else
        set +m
    fi

    # Run command in background, verbose output to debug log only
    "$@" >> "$DEBUGLOG" 2>&1 &
    local pid=$!
    SPIN_PID=$pid

    # Hide cursor
    printf '\033[?25l'

    # Animate spinner while process is running
    while kill -0 $pid 2>/dev/null; do
        # Use string slicing instead of array (works in both bash and zsh)
        local idx=$((i % 4))
        local frame="${frames:$idx:1}"
        printf "\r\033[K${c}%s${x} %s" "$frame" "$msg"
        ((i++))
        sleep $delay
    done

    # Wait for process and capture exit code
    wait $pid 2>/dev/null
    local exit_code=$?
    SPIN_PID=""

    # Clear line and show cursor
    printf "\r\033[K"
    printf '\033[?25h'

    # Restore the original job-control state (zsh uses LOCAL_OPTIONS).
    if [[ -z "$ZSH_VERSION" && "$monitor_was_enabled" -eq 1 ]]; then
        set -m
    fi

    # Log result to both files
    if [[ $exit_code -eq 0 ]]; then
        print_log "Command completed successfully"
        echo "█ Command completed successfully" >> "$DEBUGLOG"
    else
        print_log "Command FAILED with exit code: $exit_code"
        echo "█ Command FAILED with exit code: $exit_code" >> "$DEBUGLOG"
    fi

    return $exit_code
}

# Track installed/skipped packages
track_install() { INSTALLED+=("$1"); }
track_skip()    { SKIPPED+=("$1"); }

## install_utils - Universal package installer
# Usage: install_utils "Header" tool1 tool2 ...
# Format: "command:brew_package:apt_package[:critical]"
#
# Installation logic:
#   | brew_pkg | apt_pkg | macOS       | Linux           |
#   |----------|---------|-------------|-----------------|
#   | set      | set     | brew        | apt             |
#   | set      | empty   | brew        | brew            |
#   | empty    | set     | skip        | apt             |
#
# Fields:
#   - command: check if installed (or package name for dpkg check)
#   - critical: 1 = fail on error, 0 = warn and continue (default: 0)
#
# Examples:
#   "bat:bat:bat"       # macOS: brew, Linux: apt
#   "gh:gh:"            # Both platforms: brew
#   "unzip::unzip"      # Linux only: apt
#   "zsh:zsh:zsh:1"     # Critical (fail if can't install)
install_utils() {
    local header="$1"
    shift
    local tools=("$@")

    print_header "$header"

    local missing_brew=()
    local missing_apt=()
    local critical_tools=()
    local cmd brew_pkg apt_pkg critical

    # Phase 1: Check what's missing
    for tool in "${tools[@]}"; do
        # Parse format: command:brew_package:apt_package[:critical]
        IFS=':' read -r cmd brew_pkg apt_pkg critical <<< "$tool"
        critical="${critical:-0}"

        # Skip if already installed (check command)
        if cmd_exists "$cmd"; then
            track_skip "$cmd"
            continue
        fi

        # For apt-only packages without a command, check via dpkg
        if [[ "$OS_TYPE" != "macos" && -n "$apt_pkg" && -z "$brew_pkg" ]]; then
            if [[ "$(dpkg-query -W -f='${Status}' "$apt_pkg" 2>/dev/null)" == "install ok installed" ]]; then
                track_skip "$apt_pkg"
                continue
            fi
        fi

        # Track critical tools
        (( critical )) && critical_tools+=("$cmd")

        # Determine installation method
        if [[ "$OS_TYPE" == "macos" ]]; then
            # macOS: use brew (skip if brew_pkg is empty = apt-only)
            if [[ -n "$brew_pkg" ]]; then
                [[ ! " ${missing_brew[*]} " =~ " ${brew_pkg} " ]] && missing_brew+=("$brew_pkg:$cmd")
            fi
        else
            # Linux: prefer apt if available, otherwise brew
            if [[ -n "$apt_pkg" ]]; then
                [[ ! " ${missing_apt[*]} " =~ " ${apt_pkg} " ]] && missing_apt+=("$apt_pkg:$cmd")
            elif [[ -n "$brew_pkg" ]]; then
                [[ ! " ${missing_brew[*]} " =~ " ${brew_pkg} " ]] && missing_brew+=("$brew_pkg:$cmd")
            fi
        fi
    done

    # Nothing to install
    if [[ ${#missing_brew[@]} -eq 0 && ${#missing_apt[@]} -eq 0 ]]; then
        print_success "All utilities available"
        return 0
    fi

    local failed=()
    local pkg pkg_name cmd_name

    # Phase 2: Install via apt (Linux only)
    for pkg in "${missing_apt[@]}"; do
        pkg_name="${pkg%%:*}"
        cmd_name="${pkg#*:}"
        if spin "Installing ${g}$pkg_name${x} via apt..." apt_install "$pkg_name"; then
            print_success "Installed ${g}$pkg_name${x}$(fmt_apt_version "$pkg_name")"
            track_install "$pkg_name"
        else
            print_warning "Failed to install ${g}$pkg_name${x}"
            failed+=("$cmd_name")
            FAILED_TOOLS+=("$cmd_name")
        fi
    done

    # Phase 3: Install via brew
    for pkg in "${missing_brew[@]}"; do
        pkg_name="${pkg%%:*}"
        cmd_name="${pkg#*:}"
        if spin "Installing ${g}$pkg_name${x} via brew..." brew install "$pkg_name"; then
            print_success "Installed ${g}$pkg_name${x}$(fmt_version "$cmd_name")"
            track_install "$pkg_name"
        else
            print_warning "Failed to install ${g}$pkg_name${x}"
            failed+=("$cmd_name")
            FAILED_TOOLS+=("$cmd_name")
        fi
    done

    # Phase 4: Check if any critical tool failed
    for cmd in "${critical_tools[@]}"; do
        if [[ " ${failed[*]} " =~ " ${cmd} " ]]; then
            print_error "Critical package ${g}$cmd${x} failed to install"
            return 1
        fi
    done

    return 0
}

# Print installation header
install_header() {
    print_title "zconfig installer v${SCRIPT_VERSION}"
    print_comment "Date: $(date '+%Y-%m-%d %H:%M:%S %Z %z')"
    print_comment "Log file: $LOGFILE"
    print_comment "Debug log: $DEBUGLOG"
    print_info "This will install $ZCONFIG to ${c}$ZCONFIG_DIR${x}"
    # Note for Linux users (OS_TYPE not set yet, so check directly)
    [[ "$(uname -s)" == "Linux" ]] && print_comment "Note: sudo authenticates once; cached access is kept alive during installation"
}

# Print installation summary
print_summary() {
    if [[ ${#INSTALLED[@]} -gt 0 ]]; then
        print_info "Installed: ${g}${INSTALLED[*]}${x}"
    fi
    if [[ ${#SKIPPED[@]} -gt 0 ]]; then
        print_info "Already present: ${d}${SKIPPED[*]}${x}"
    fi
    if [[ ${#FAILED_TOOLS[@]} -gt 0 ]]; then
        print_warning "Utilities not installed: ${FAILED_TOOLS[*]}"
    fi
}

# Print installation successful message
installation_successful() {
    # Ensure terminal is in a sane state
    stty sane 2>/dev/null || true

    # Ensure TERM is set to a safe value if kitty-terminfo is not available
    if ! infocmp xterm-kitty &>/dev/null; then
        export TERM=xterm-256color
        export COLORTERM=truecolor
    fi

    if [[ ${#FAILED_TOOLS[@]} -gt 0 ]]; then
        print_end_header "Installation finished with missing utilities"
        print_log "Installation result: completed with missing utilities"
    else
        print_end_header "Installation complete!"
        print_log "Installation result: completed successfully"
    fi
    print_summary
    printf "\n"
    print_info "$ZCONFIG installed to: ${c}$ZCONFIG_DIR${x}"
    print_info "Entry point for zsh:  ${c}$ZSHENV_LINK${x}"
    print_info "Your settings:        ${c}$ZCONFDIR${x} (optional, see docs/USER.md)"
    print_info "Installation log:     ${c}$LOGFILE${x}"
    print_info "Debug log:            ${c}$DEBUGLOG${x}"
    printf "\n"
    print_info "On first run, $ZCONFIG will automatically:"
    print_info "  - Download and install required plugins"
    print_info "  - Compile zsh files for faster loading"
    printf "\n"
    print_info "Next step:"
    print_info "  - with a dotfiles repository: ${g}zdotfiles <owner/repo>${x}"
    print_info "  - without one: ${g}zconfig init${x} creates your settings files, if you need them"
    printf "\n"
}

# Prompt to start zsh
prompt_start_zsh() {
    if confirm "Start zsh now?"; then
        print_info "Starting zsh..."
        printf "\n"
        # ZDOTDIR of the calling shell may point to another clone; .zshenv sets its own
        exec env -u ZDOTDIR zsh
    else
        print_info "Run '${g}exec zsh${x}' or open a new terminal to start using $ZCONFIG"
    fi
}

## Requirement checks

check_os() {
    print_header "Checking operating system"

    case "$OS_TYPE" in
        macos)
            print_success "macOS detected"
            return 0
            ;;
        debian)
            print_success "Debian-based Linux detected"
            return 0
            ;;
        linux-other|linux-unknown)
            print_error "Unsupported Linux distribution"
            print_info "$ZCONFIG requires Debian-based Linux (Debian, Ubuntu, Mint, etc.)"
            return 1
            ;;
        *)
            print_error "Unsupported operating system: $(uname -s)"
            print_info "$ZCONFIG supports macOS and Debian-based Linux only"
            return 1
            ;;
    esac
}

# The value ends up in /etc/locale.gen, in sed patterns and in a sourced file.
check_locale() {
    local pattern='^[a-z]{2,3}_[A-Z]{2}\.UTF-8$'
    [[ "$ZCONFIG_LOCALE" =~ $pattern ]] && return 0
    print_error "Invalid ZCONFIG_LOCALE: $ZCONFIG_LOCALE (expected a form like de_DE.UTF-8)"
    return 1
}

install_sudo() {
    is_debian || return 0

    print_header "Installing sudo"

    if cmd_exists sudo; then
        print_success "${g}sudo${x} is available$(fmt_version sudo)"
        track_skip "sudo"
        return 0
    fi

    print_warning "${g}sudo${x} is not installed"
    bootstrap_sudo || return 1
    print_success "${g}sudo${x} installed$(fmt_version sudo)"
    track_install "sudo"
    return 0
}

# Also used when a previous run installed the package but did not grant access.
bootstrap_sudo() {
    print_info "Preparing sudo and configuring sudoers..."
    print_info "Root password required (separate from your user password):"

    # Install sudo AND configure a validated drop-in in one su -c command.
    local username
    username=$(whoami)

    # This name is used in a sudoers entry, filename and root shell command.
    if [[ ! "$username" =~ ^[a-zA-Z_][a-zA-Z0-9_-]*[$]?$ ]]; then
        print_error "Cannot safely create a sudoers entry for user: $username"
        return 1
    fi

    local root_script
    # Avoid a heredoc inside quoted $(...): Bash 3.2 parses apostrophes in
    # that body incorrectly, even on macOS where bootstrap_sudo is not run.
    # read returns 1 at EOF because there is no NUL delimiter; data is retained.
    IFS= read -r -d '' root_script <<'ROOT_SCRIPT' || true
set -e
# su -c may retain the user's PATH, which omits /usr/sbin on Debian.
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
export LC_ALL=C
if ! command -v sudo >/dev/null 2>&1; then
    apt-get -qq -o APT::Update::Error-Mode=any update
    DEBIAN_FRONTEND=noninteractive apt-get -qq install -y sudo
fi
if [ ! -x /usr/sbin/visudo ]; then
    printf 'sudo installation is incomplete: /usr/sbin/visudo is missing\n' >&2
    exit 1
fi
install -d -m 0750 /etc/sudoers.d
sudoers_file="/etc/sudoers.d/zconfig-$username"
if [ -e "$sudoers_file" ] || [ -L "$sudoers_file" ]; then
    printf 'Keeping existing sudoers entry: %s\n' "$sudoers_file"
    /usr/sbin/visudo -c
    exit 0
fi
# The temporary filename contains a dot, so includedir ignores it.
sudoers_temp=$(mktemp /etc/sudoers.d/.zconfig.XXXXXX)
trap 'rm -f "$sudoers_temp"' EXIT
printf '%s ALL=(ALL:ALL) ALL\n' "$username" > "$sudoers_temp"
chmod 0440 "$sudoers_temp"
/usr/sbin/visudo -cf "$sudoers_temp"
mv "$sudoers_temp" "$sudoers_file"
if ! /usr/sbin/visudo -c; then
    rm -f "$sudoers_file"
    exit 1
fi
ROOT_SCRIPT
    root_script="username='$username'"$'\n'"$root_script"

    # Only output is piped: su still reads authentication from the terminal.
    # Capture su's status rather than tee's status, without enabling pipefail.
    local root_status tee_status log_start
    log_start=$(wc -l < "$DEBUGLOG")
    print_log "Executing sudo bootstrap via su"
    su -c "$root_script" 2>&1 | tee -a "$DEBUGLOG"
    local pipeline_status=("${PIPESTATUS[@]}")
    root_status=${pipeline_status[0]}
    tee_status=${pipeline_status[1]}
    if [[ "$root_status" -eq 0 && "$tee_status" -eq 0 ]]; then
        print_info "Sudoers checked for $username via /etc/sudoers.d/zconfig-$username (default timeout)"
        return 0
    else
        print_error "Failed to prepare sudo access (root command exit: $root_status, logging exit: $tee_status; see $DEBUGLOG)"
        # Ubuntu locks the root password by default, so su cannot succeed there
        if tail -n "+$((log_start + 1))" "$DEBUGLOG" | grep -q "Authentication failure"; then
            print_info "The root account may have no password (the default on Ubuntu). An administrator can grant access instead:"
            print_info "  ${g}sudo usermod -aG sudo $username${x}, then log in again and run the installer again"
        fi
        return 1
    fi
}

configure_timezone() {
    if [[ -z "$ZCONFIG_TIMEZONE" ]]; then
        print_info "Keeping the system timezone"
    elif do_sudo timedatectl set-timezone "$ZCONFIG_TIMEZONE"; then
        print_info "Set timezone to ${c}$ZCONFIG_TIMEZONE${x}"
    else
        print_warning "Could not set timezone to $ZCONFIG_TIMEZONE (see $DEBUGLOG)"
    fi
}

# A clock restored with a VM snapshot, or one that drifted, can still be
# reported as synchronized. Restarting the NTP service makes it measure again
# and step the clock, which apt needs to accept current package lists.
sync_clock() {
    if ! do_sudo timedatectl set-ntp true; then
        print_warning "Could not enable network time synchronization (see $DEBUGLOG)"
        return 0
    fi
    local service
    if systemctl is-active --quiet chrony; then
        service=chrony
    elif systemctl is-active --quiet systemd-timesyncd; then
        service=systemd-timesyncd
    else
        print_warning "Neither chrony nor systemd-timesyncd is running; the clock is not checked"
        return 0
    fi
    # SECONDS follows the system clock, so measure the step against uptime
    local before up_before drift
    before=$(date +%s)
    up_before=$(uptime_seconds)
    if spin "Synchronizing the clock with $service..." clock_resync "$service"; then
        drift=$(( $(date +%s) - before - ($(uptime_seconds) - up_before) ))
        if (( drift > 1 || drift < -1 )); then
            print_info "System clock corrected by ${c}${drift}s${x}"
            # Keep the elapsed time of the installation right
            START_TIME=$((START_TIME + drift))
        fi
        print_info "System clock is synchronized"
    else
        print_warning "Could not confirm clock synchronization (see $DEBUGLOG)"
    fi
}

# Whole seconds since boot, unaffected by changes of the system clock (Linux)
uptime_seconds() {
    local up rest
    read -r up rest < /proc/uptime
    printf '%s\n' "${up%%.*}"
}

# Restart the NTP service, then wait up to 30 s for its first fresh answer
# Usage: clock_resync chrony|systemd-timesyncd
clock_resync() {
    do_sudo systemctl restart "$1" || return 1
    if [[ "$1" == chrony ]]; then
        # Remaining correction below 1 s, checked every second
        chronyc waitsync 30 1 0 1
        return
    fi
    # A restarted timesyncd has no NTP message until a server answers, and it
    # steps the clock when handling that answer
    local i
    for ((i = 0; i < 30; i++)); do
        [[ -n "$(timedatectl show-timesync --property=NTPMessage --value 2>/dev/null)" ]] && return 0
        sleep 1
    done
    return 1
}

# Explain the apt failures that have a known cause outside the installer
explain_apt_error() {
    # apt rejects package lists dated later than the local clock
    if grep -q "is not valid yet" "$DEBUGLOG" 2>/dev/null; then
        print_warning "The system clock is behind: package lists are newer than $(date -u '+%Y-%m-%d %H:%M UTC')"
        print_info "Correct the clock and run the installer again (a VM restored from a snapshot with RAM keeps its old time)"
    # Only the last attempt counts: an earlier lock may have been waited out
    elif tail -n 4 "$DEBUGLOG" 2>/dev/null | grep -q "Could not get lock"; then
        print_warning "Another apt process still holds the lock after 10 minutes (probably automatic updates)"
        print_info "Wait until it finishes (${g}pgrep -a apt${x}) and run the installer again"
    fi
}

update_system() {
    is_debian || return 0

    print_header "Updating system packages"

    configure_timezone
    sync_clock
    print_info "Current time: ${c}$(date '+%Y-%m-%d %H:%M:%S %Z')${x}"

    # Treat partial repository download failures as errors as well.
    if ! spin "Updating package lists..." apt_run -o APT::Update::Error-Mode=any update; then
        print_error "Failed to update package lists (see $DEBUGLOG)"
        explain_apt_error
        return 1
    fi
    if ! spin "Upgrading packages..." apt_run upgrade -y; then
        print_error "Failed to upgrade system packages (see $DEBUGLOG)"
        return 1
    fi

    print_success "System packages updated"
    return 0
}

# zconfig uses English messages and regional formats in inc/locales.zsh.
# Generate both before starting zsh: its sudo-based repair cannot run after
# cleanup_sudo has invalidated the installer credentials.
configure_locales() {
    is_debian || return 0
    print_header "Configuring locales"

    if [[ "$(dpkg-query -W -f='${Status}' locales 2>/dev/null)" != "install ok installed" ]]; then
        if ! spin "Installing locales via apt..." apt_install locales; then
            print_error "Failed to install locales (see $DEBUGLOG)"
            return 1
        fi
        track_install "locales"
    fi

    local required=(en_US.UTF-8)
    [[ "$ZCONFIG_LOCALE" != en_US.UTF-8 ]] && required+=("$ZCONFIG_LOCALE")
    local loc available needs_generation=0
    available=$(LC_ALL=C locale -a 2>>"$DEBUGLOG") || return 1
    for loc in "${required[@]}"; do
        if ! printf '%s\n' "$available" | grep -Fqix "${loc/UTF-8/utf8}"; then
            needs_generation=1
        fi
    done

    if [[ "$needs_generation" -eq 1 ]]; then
        # Debian can already have an active entry below a commented template.
        # Do not uncomment that template if the locale is already enabled.
        local locale_pattern commented_pattern
        for loc in "${required[@]}"; do
            locale_pattern="${loc/./\\.}"
            if grep -Eq "^[[:space:]]*${locale_pattern}[[:space:]]+UTF-8[[:space:]]*$" /etc/locale.gen; then
                continue
            fi
            commented_pattern="^[[:space:]]*#[[:space:]]*${locale_pattern}[[:space:]]+UTF-8[[:space:]]*$"
            if grep -Eq "$commented_pattern" /etc/locale.gen; then
                # GNU sed's 0,address range enables only the first matching line.
                if ! do_sudo sed -i -E "0,/${commented_pattern}/s/${commented_pattern}/${loc} UTF-8/" /etc/locale.gen; then
                    print_error "Failed to enable $loc in /etc/locale.gen"
                    return 1
                fi
            elif ! printf '\n%s UTF-8\n' "$loc" | do_sudo tee -a /etc/locale.gen >/dev/null; then
                print_error "Failed to add $loc to /etc/locale.gen"
                return 1
            fi
        done
        if ! spin "Generating ${required[*]}..." do_sudo env LC_ALL=C locale-gen; then
            print_error "Failed to generate required locales (see $DEBUGLOG)"
            return 1
        fi
    fi

    available=$(LC_ALL=C locale -a 2>>"$DEBUGLOG") || return 1
    for loc in "${required[@]}"; do
        if ! printf '%s\n' "$available" | grep -Fqix "${loc/UTF-8/utf8}"; then
            print_error "Required locale $loc is still unavailable (see $DEBUGLOG)"
            return 1
        fi
    done
    export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 LANGUAGE=en_US:en:C
    print_success "Locales available: ${required[*]}"
    return 0
}

install_core_utils() {
    is_debian || return 0

    local utils=(
        "unzip::unzip:1"
        "realpath::coreutils:1" # realpath is part of coreutils
    )
    install_utils "Installing core utilities" "${utils[@]}"
}

install_extra_utils() {
    # Current apt packages provide 7z; Homebrew sevenzip provides 7zz.
    local sevenzip_cmd=7z
    [[ "$OS_TYPE" == "macos" ]] && sevenzip_cmd=7zz
    local utils=(
        "$sevenzip_cmd:sevenzip:7zip" # Official 7-Zip: apt on Linux, Homebrew on macOS
        "bat:bat:"       # cat replacement with syntax highlighting
        "curl::curl"     # URL transfers - used by network.zsh, myip
        "dasel:dasel:"   # data query tool - reads zapp recipes
        "dig::dnsutils"  # DNS lookup - used by network.zsh, mdig, myip
        "eza:eza:"       # ls replacement; Homebrew on both platforms
        "fzf:fzf:"       # fuzzy finder
        "glow:glow:"     # markdown viewer
        "gh:gh:"         # GitHub CLI
        "grep::grep"     # pattern matching - used by cmdinfo, fn.zsh, etc.
        "htop:htop:htop" # interactive process viewer
        "kitty-terminfo::kitty-terminfo" # terminal info for Kitty
        "lsof::lsof"    # list open files - used by network.zsh
        "man::man-db"    # manual pages - used by cmdinfo.zsh
        "sed:gsed:sed"   # stream editor - used by fn.zsh, strings.zsh
        "tldr:tlrc:"     # tldr client written in Rust
        "tmux:tmux:tmux" # terminal multiplexer
        "tput::ncurses-bin" # terminal capabilities - used by print.zsh
        "yazi:yazi:"     # blazing fast terminal file manager written in Rust
        "yq:yq:"         # YAML processor written in Go
        "zoxide:zoxide:" # smarter cd replacement with fuzzy search and frecency
        "zsh:zsh:zsh:1"  # Z shell itself - critical for zconfig
    )
    install_utils "Installing utilities" "${utils[@]}"
}

install_git() {
    print_header "Installing git"

    if cmd_exists git; then
        print_success "${g}git${x} is available$(fmt_version git)"
        track_skip "git"
        return 0
    fi

    print_warning "${g}git${x} is not installed"

    if [[ "$OS_TYPE" == "macos" ]]; then
        # macOS: git comes with Xcode Command Line Tools
        print_info "On macOS, git is installed with Xcode Command Line Tools"
        print_info "Run: ${g}xcode-select --install${x}"
        if confirm "Install Xcode Command Line Tools now?"; then
            xcode-select --install 2>/dev/null
            print_info "Follow the macOS GUI dialog to complete installation, then re-run this script"
        fi
        return 1
    else
        # Linux: install via apt
        if spin "Installing git via apt..." apt_install git; then
            print_success "${g}git${x} installed$(fmt_version git)"
            track_install "git"
            return 0
        else
            print_error "Failed to install ${g}git${x}"
            return 1
        fi
    fi
}

install_omp() {
    print_header "Installing oh-my-posh"

    # The formula itself, not any oh-my-posh in PATH: like git and Homebrew,
    # it is part of zconfig, and zupdate keeps it current through brew
    if brew list --formula oh-my-posh &>/dev/null; then
        print_success "${g}oh-my-posh${x} is available$(fmt_version oh-my-posh)"
        track_skip "oh-my-posh"
    else
        print_warning "${g}oh-my-posh${x} is not installed with Homebrew"
        if spin "Installing oh-my-posh via brew..." brew install oh-my-posh; then
            hash -r
            print_success "${g}oh-my-posh${x} installed$(fmt_version oh-my-posh)"
            track_install "oh-my-posh"
        else
            print_error "Failed to install ${g}oh-my-posh${x} (see ${c}$DEBUGLOG${x})"
            return 1
        fi
    fi

    # A copy from elsewhere, e.g. installed by its own script, is left alone:
    # the bin directory of Homebrew comes first in PATH, so it is not used
    local copy
    while IFS= read -r copy; do
        [[ -n "$copy" && "$copy" != "${HOMEBREW_PREFIX:-/nonexistent}"/* ]] || continue
        print_warning "Another ${g}oh-my-posh${x} is not used and can be removed: ${g}rm $copy${x}"
    done < <(type -ap oh-my-posh)
    return 0
}

minimize_login_info() {
    is_debian || return 0

    print_header "Minimizing login information"

    # Create .hushlogin
    local hushlogin="$HOME/.hushlogin"
    if [[ ! -f "$hushlogin" ]]; then
        touch "$hushlogin"
        print_info "Created ${c}$hushlogin${x}"
    fi

    # Disable MOTD scripts (Ubuntu/Debian only)
    local motd_dir="/etc/update-motd.d"
    if [[ -d "$motd_dir" ]]; then
        local distro=""
        [[ -f /etc/os-release ]] && . /etc/os-release && distro="$ID"

        local scripts=()
        case "$distro" in
            ubuntu) scripts=("00-header" "10-help-text" "50-motd-news") ;;
            debian) scripts=("10-uname") ;;
        esac

        local script
        for script in "${scripts[@]}"; do
            if [[ -f "$motd_dir/$script" ]]; then
                do_sudo chmod -x "$motd_dir/$script" &>/dev/null
                print_info "Disabled MOTD script: ${c}$script${x}"
            fi
        done
    fi

    print_success "Login information minimized"
}

## Installation steps

# A zconfig code directory, which the installer may replace
is_zconfig_dir() {
    [[ -f "$1/.zshenv" && -f "$1/inc/zfiles.zsh" ]]
}

is_empty_dir() {
    [[ -d "$1" && -z "$(ls -A "$1" 2>/dev/null)" ]]
}

# Never replace a directory that is not zconfig, e.g. a mistyped ZCONFIG_DIR
check_target_dir() {
    [[ -e "$ZCONFIG_DIR" || -L "$ZCONFIG_DIR" ]] || return 0
    is_zconfig_dir "$ZCONFIG_DIR" && return 0
    is_empty_dir "$ZCONFIG_DIR" && return 0
    print_error "Not a zconfig directory: $c$ZCONFIG_DIR$x"
    print_info "Choose another ZCONFIG_DIR, or move this directory away first"
    return 1
}

# List what exists only in the old code directory, one item per line: "file" and
# the path, "commit" or "stash" and the hash with the title
list_local_work() {
    is_git_dir "$ZCONFIG_DIR" || return 0
    local files
    if ! files=$(git -C "$ZCONFIG_DIR" -c core.quotePath=false status --porcelain --untracked-files=all --no-renames 2>/dev/null); then
        printf 'unknown git cannot read this repository\n'
        return 0
    fi
    # Porcelain lines are "XY path"
    [[ -n "$files" ]] && printf '%s\n' "$files" | sed 's/^.../file /'
    # Commits that are on no remote
    git -C "$ZCONFIG_DIR" log --format='commit %h %s' HEAD --branches --not --remotes 2>/dev/null
    git -C "$ZCONFIG_DIR" stash list --format='stash %h %s' 2>/dev/null
    return 0
}

# Ask before work that exists only in the old code directory is lost. The
# question ALWAYS appears, even in unattended mode, and only "yes" continues.
ask_local_work() {
    WORK_LIST=$(list_local_work)
    WORK_CHECKED=1
    [[ -z "$WORK_LIST" ]] && return 0

    print_error "Uncommitted changes, unpushed commits or stashes detected!"
    print_warning "The existing installation in $c$ZCONFIG_DIR$x has work that is nowhere else:"
    printf "\n"
    printf '%s\n' "$WORK_LIST" | head -20 | sed 's/^/  /'
    local count
    count=$(printf '%s\n' "$WORK_LIST" | wc -l)
    [[ "$count" -gt 20 ]] && printf '  ... and %d more\n' "$((count - 20))"
    printf "\n"
    print_warning "Continuing will permanently delete it!"

    local response=""
    printf "${r}!${x} Are you sure you want to continue and lose this work? [yes/NO] "
    read -r response
    if [[ "$response" != "yes" ]]; then
        printf "\n"
        print_info "Installation cancelled. Your work is safe."
        print_info "Commit and push it first: ${g}cd $ZCONFIG_DIR && git add -A && git commit && git push${x}"
        return 1
    fi
    print_warning "Proceeding despite local work..."
}

# Just before the replacement: stop when there is work the question did not name
recheck_local_work() {
    local added
    added=$(list_local_work | grep -Fxv -f <(printf '%s\n' "$WORK_LIST"))
    [[ -z "$added" ]] && return 0
    print_error "The existing installation has changed since the installer started:"
    printf '%s\n' "$added" | head -20 | sed 's/^/  /'
    print_info "Nothing was replaced. Save this work, then run the installer again"
    return 1
}

# Describe ZCONFDIR: "none", "empty", "dir", "link <target>", or "other <reason>"
# for what the installer never touches
user_config_state() {
    if [[ -L "$ZCONFDIR" ]]; then
        if in_git_repo "$ZCONFDIR"; then
            printf 'other the link is in a git repository\n'
        else
            printf 'link %s\n' "$(readlink "$ZCONFDIR")"
        fi
    elif [[ ! -e "$ZCONFDIR" ]]; then
        printf 'none\n'
    elif [[ ! -d "$ZCONFDIR" ]]; then
        printf 'other it is a file\n'
    elif is_git_dir "$ZCONFDIR"; then
        printf 'other it is a git repository\n'
    elif is_empty_dir "$ZCONFDIR"; then
        printf 'empty\n'
    elif in_git_repo "$ZCONFDIR"; then
        printf 'other it is in a git repository\n'
    else
        printf 'dir\n'
    fi
}

# Ask what to do with the user's settings; the answer is carried out at the end
# (apply_user_config). Without a terminal they stay.
ask_user_config() {
    local label response=""
    label=$(tilde_path "$ZCONFDIR")
    CONF_STATE=$(user_config_state)
    CONF_ACTION=keep
    case "$CONF_STATE" in
        none|empty) return 0 ;;
        other\ *)
            print_info "Keeping your configuration ${c}$label${x}: ${CONF_STATE#other }"
            return 0
            ;;
    esac
    if ! has_terminal; then
        print_info "Keeping your configuration ${c}$label${x}"
        return 0
    fi
    if [[ "$CONF_STATE" == dir ]]; then
        printf "${y}?${x} Existing user configuration found: ${c}%s${x}. [K]eep, [b]ackup or [d]elete? " "$label"
    else
        printf "${y}?${x} Keep the link ${c}%s${x} → ${c}%s${x}? [Y/n] " "$label" "$(tilde_path "${CONF_STATE#link }")"
    fi
    read -r response || printf "\n"
    response=$(printf '%s' "$response" | tr '[:upper:]' '[:lower:]')
    case "$CONF_STATE:$response" in
        dir:b|dir:backup) CONF_ACTION=backup ;;
        dir:d|dir:delete) CONF_ACTION=delete ;;
        link*:n|link*:no) CONF_ACTION=unlink ;;
    esac
    print_log "User configuration: $label, action: $CONF_ACTION"
    return 0
}

# Carry out the answer of ask_user_config, once the installation has succeeded
apply_user_config() {
    local label backup
    label=$(tilde_path "$ZCONFDIR")
    [[ "$CONF_ACTION" == keep ]] && return 0
    if [[ "$(user_config_state)" != "$CONF_STATE" ]]; then
        print_warning "Your configuration ${c}$label${x} has changed since the question, so it stays as it is"
        return 0
    fi
    case "$CONF_ACTION" in
        backup)
            backup=$(backup_path "$ZCONFDIR")
            if mv "$ZCONFDIR" "$backup"; then
                print_info "Your previous configuration is in ${c}$(tilde_path "$backup")${x}"
            else
                print_warning "Could not move ${c}$label${x}: it stays as it is"
            fi
            ;;
        delete)
            if rm -rf "$ZCONFDIR"; then
                print_info "Removed your previous configuration ${c}$label${x}"
            else
                print_warning "Could not remove ${c}$label${x} completely"
            fi
            ;;
        unlink)
            if rm "$ZCONFDIR"; then
                print_info "Removed the link ${c}$label${x}; its target stays"
            else
                print_warning "Could not remove the link ${c}$label${x}"
            fi
            ;;
    esac
    return 0
}

# Whether ~/.zshenv is a link to a zconfig, here or in another clone
is_zconfig_link() {
    [[ -L "$1" ]] || return 1
    local target
    target=$(readlink "$1")
    [[ "$target" == /* ]] || target="$(dirname "$1")/$target"
    [[ "$target" == "$ZCONFIG_DIR/.zshenv" ]] && return 0
    [[ "$(basename "$target")" == .zshenv ]] && is_zconfig_dir "$(dirname "$target")"
}

# Set the existing installation aside. Nothing is removed before the end of the
# installation (finish_installation), so a failure can bring it back.
handle_existing() {
    print_header "Checking for existing installation"

    check_target_dir || return 1
    if [[ ! -e "$ZCONFIG_DIR" && ! -L "$ZCONFIG_DIR" && ! -e "$ZSHENV_LINK" && ! -L "$ZSHENV_LINK" ]]; then
        print_success "No existing installation found"
        return 0
    fi
    [[ -e "$ZCONFIG_DIR" ]] && print_warning "Directory exists: $c$ZCONFIG_DIR$x"
    [[ -e "$ZSHENV_LINK" || -L "$ZSHENV_LINK" ]] && print_warning "File exists: $c$ZSHENV_LINK$x"

    # Without git at the beginning, the question comes only now
    if [[ "$WORK_CHECKED" -eq 1 ]]; then
        recheck_local_work || return 1
    else
        ask_local_work || return 1
    fi

    # Ask if user wants backup (default: no)
    local backup_suffix="" zshenv_backup=""
    if confirm_no "Do you want to create backups?"; then
        backup_suffix=".bak.$(date +%Y%m%d_%H%M%S)"
        zshenv_backup="$ZSHENV_LINK$backup_suffix"
    elif [[ -e "$ZSHENV_LINK" || -L "$ZSHENV_LINK" ]] && ! is_zconfig_link "$ZSHENV_LINK"; then
        # A file of the user, not of zconfig, is always kept
        zshenv_backup=$(backup_path "$ZSHENV_LINK")
    fi

    # The variables come first: after an interruption, the rollback looks whether
    # the file is there
    if is_empty_dir "$ZCONFIG_DIR"; then
        rm -f "$ZCONFIG_DIR" 2>/dev/null || rmdir "$ZCONFIG_DIR" || return 1
    elif [[ -e "$ZCONFIG_DIR" ]]; then
        OLD_CODE="$ZCONFIG_TMP/old"
        [[ -n "$backup_suffix" ]] && OLD_CODE_BACKUP="$ZCONFIG_DIR$backup_suffix"
        if ! mv "$ZCONFIG_DIR" "$OLD_CODE"; then
            print_error "Cannot move $c$ZCONFIG_DIR$x aside"
            return 1
        fi
    fi
    if [[ -e "$ZSHENV_LINK" || -L "$ZSHENV_LINK" ]]; then
        OLD_ZSHENV="${zshenv_backup:-$ZCONFIG_TMP/zshenv}"
        if ! mv "$ZSHENV_LINK" "$OLD_ZSHENV"; then
            print_error "Cannot move $c$ZSHENV_LINK$x aside"
            return 1
        fi
        [[ -n "$zshenv_backup" ]] && print_info "Your previous ${c}$(tilde_path "$ZSHENV_LINK")${x} is in ${c}$(tilde_path "$zshenv_backup")${x}"
    fi
    print_info "Existing installation set aside until the end"
    return 0
}

# Remove the own temporary directory, never with an old installation in it
remove_temp_dir() {
    [[ -n "$ZCONFIG_TMP" && -d "$ZCONFIG_TMP" ]] || return 0
    if [[ -e "$ZCONFIG_TMP/old" || -L "$ZCONFIG_TMP/old" || -e "$ZCONFIG_TMP/zshenv" || -L "$ZCONFIG_TMP/zshenv" ]]; then
        print_warning "Your previous installation is in ${c}$ZCONFIG_TMP${x}"
        return 0
    fi
    rm -rf "$ZCONFIG_TMP"
    ZCONFIG_TMP=""
}

# After an error or an interruption: bring back the old code and ~/.zshenv.
# Without an old installation the new code stays.
rollback_installation() {
    if [[ "$CLONING" -eq 1 && -n "$SPIN_PID" ]]; then
        kill "$SPIN_PID" 2>/dev/null
        wait "$SPIN_PID" 2>/dev/null
    fi
    local restored=0
    if [[ -n "$OLD_CODE" && ( -e "$OLD_CODE" || -L "$OLD_CODE" ) ]]; then
        # What is in its place now can only be the new clone
        if [[ ! -e "$ZCONFIG_DIR" ]] || mv "$ZCONFIG_DIR" "$ZCONFIG_TMP/failed"; then
            mv "$OLD_CODE" "$ZCONFIG_DIR" && restored=1
        fi
        [[ "$restored" -eq 1 ]] || print_error "Cannot restore the previous installation: it is in $OLD_CODE"
    fi
    # The link made by this run: replaced by the old file, or dropped with the new code
    if [[ "$NEW_LINK" -eq 1 && -L "$ZSHENV_LINK" ]] && [[ -n "$OLD_ZSHENV" || "$restored" -eq 1 ]]; then
        rm -f "$ZSHENV_LINK"
    fi
    if [[ -n "$OLD_ZSHENV" && ( -e "$OLD_ZSHENV" || -L "$OLD_ZSHENV" ) ]]; then
        if [[ ! -e "$ZSHENV_LINK" && ! -L "$ZSHENV_LINK" ]] && mv "$OLD_ZSHENV" "$ZSHENV_LINK"; then
            restored=1
        else
            print_error "Cannot restore $ZSHENV_LINK: the previous one is in $OLD_ZSHENV"
        fi
    fi
    [[ "$restored" -eq 1 ]] && print_info "The previous installation is back in place"
    remove_temp_dir
}

# All required steps have succeeded: the old installation is not needed any more
finish_installation() {
    INSTALL_DONE=1
    if [[ -n "$OLD_CODE" && -n "$OLD_CODE_BACKUP" ]]; then
        if mv "$OLD_CODE" "$OLD_CODE_BACKUP"; then
            print_info "The previous installation is in ${c}$OLD_CODE_BACKUP${x}"
        fi
    elif [[ -n "$OLD_CODE" ]]; then
        rm -rf "$OLD_CODE"
        print_info "The previous installation is removed"
    fi
    [[ -n "$ZCONFIG_TMP" ]] && rm -f "$ZCONFIG_TMP/zshenv"
    remove_temp_dir
}

clone_repository() {
    print_header "Cloning $ZCONFIG repository"

    # Clone to an own temporary directory next to the final one: an existing
    # installation is touched only after the new one is available. The whole
    # history, which is small: with the tags, git describe gives the version
    # (v2.1.0-12-g...), not a hash
    local parent status=0
    parent=$(dirname "$ZCONFIG_DIR")
    if ! mkdir -p "$parent" || ! ZCONFIG_TMP=$(mktemp -d "$parent/.zconfig-install.XXXXXX"); then
        print_error "Cannot create a temporary directory in $c$parent$x"
        return 1
    fi
    CLONING=1
    spin "Cloning from $c$ZCONFIG_REPO$x..." git clone --quiet "$ZCONFIG_REPO" "$ZCONFIG_TMP/new" || status=$?
    CLONING=0
    if [[ "$status" -ne 0 ]]; then
        print_error "Failed to clone repository"
        return 1
    fi
    print_success "Repository cloned"
}

# Move the new clone to its final location
activate_repository() {
    if [[ ! -e "$ZCONFIG_DIR" ]] && mv "$ZCONFIG_TMP/new" "$ZCONFIG_DIR"; then
        print_success "Installed to $c$ZCONFIG_DIR$x"
        return 0
    fi
    print_error "Failed to move the new clone to $c$ZCONFIG_DIR$x"
    return 1
}

# Shells started later must know the choice too, so it goes to the user's
# zconfig.zsh. It is created only where the user never had a configuration: what
# was kept, moved or removed at the user's wish stays so, and then the installer
# prints the line to add.
save_locale() {
    [[ "$ZCONFIG_LOCALE" == "$DEFAULT_LOCALE" ]] && return 0
    local file="$ZCONFDIR/zconfig.zsh"
    local line="export ZSH_LOCALE=\${ZSH_LOCALE:-$ZCONFIG_LOCALE}"
    if grep -v '^[[:space:]]*#' "$file" 2>/dev/null | grep -qF -- "$ZCONFIG_LOCALE"; then
        print_info "Locale ${c}$ZCONFIG_LOCALE${x} is already set in ${c}$file${x}"
        return 0
    fi
    if [[ "$CONF_STATE" == none && "$(user_config_state)" == none ]] && ! in_git_repo "$ZCONFDIR"; then
        if mkdir -p "$ZCONFDIR" && printf '%s\n' "$line" > "$file"; then
            print_info "Saved locale ${c}$ZCONFIG_LOCALE${x} in ${c}$file${x}"
        else
            print_warning "Could not save locale $ZCONFIG_LOCALE; set ZSH_LOCALE by hand"
        fi
        return 0
    fi
    print_warning "Locale $ZCONFIG_LOCALE is not saved"
    print_info "Add this line to ${c}$file${x}: ${g}$line${x}"
}

create_symlink() {
    print_header "Creating .zshenv symlink"

    local source_file="$ZCONFIG_DIR/.zshenv"

    # Check if source exists
    if [[ ! -f "$source_file" ]]; then
        print_error "Source file not found: $c$source_file$x"
        return 1
    fi

    # Create symlink
    if ln -s "$source_file" "$ZSHENV_LINK"; then
        NEW_LINK=1
        print_success "Created symlink: $c$ZSHENV_LINK$x -> $c$source_file$x"
        return 0
    else
        print_error "Failed to create symlink"
        return 1
    fi
}

# Print the path of an installed brew
find_brew() {
    local brew_path
    local brew_paths=(
        "/opt/homebrew/bin/brew"               # macOS Apple Silicon
        "/usr/local/bin/brew"                  # macOS Intel
        "/home/linuxbrew/.linuxbrew/bin/brew"  # Linux
        "$HOME/.linuxbrew/bin/brew"            # Linux (user install)
    )
    for brew_path in "${brew_paths[@]}"; do
        [[ -x "$brew_path" ]] && printf '%s\n' "$brew_path" && return 0
    done
    return 1
}

init_brew_shellenv() {
    local brew_path brew_env
    brew_path=$(find_brew) || return 1
    brew_env=$("$brew_path" shellenv) || return 1
    eval "$brew_env" || return 1
    cmd_exists brew
}

install_homebrew() {
    print_header "Installing Homebrew"

    if find_brew >/dev/null; then
        init_brew_shellenv || { print_error "Failed to initialize Homebrew environment"; return 1; }
        print_success "${g}Homebrew${x} is available$(fmt_version brew)"
        track_skip "Homebrew"
        brew analytics off &>/dev/null
        sudo_checkpoint "Homebrew detection" || return 1
        return 0
    fi

    # Homebrew not found - ask to install
    print_warning "${g}Homebrew${x} is not installed"

    if ! confirm "Install Homebrew now?"; then
        abort_missing "Homebrew"
        return 1
    fi

    # Fix for Linux: ensure /home/linuxbrew exists with correct permissions
    if is_debian; then
        do_sudo mkdir -p /home/linuxbrew/ || return 1
        do_sudo chmod 755 /home/linuxbrew/ || return 1
    fi

    # macOS: Homebrew installer in NONINTERACTIVE mode never prompts for
    # a password, it only checks `sudo -n` and aborts without cached
    # credentials. They were asked for at the beginning, and are kept alive
    # while the installer runs in the background.
    if [[ "$OS_TYPE" == "macos" ]]; then
        init_sudo || return 1
    fi

    # Download Homebrew installer to a temp file (keeps the debug log short
    # and catches download errors instead of running an empty script)
    local brew_installer brew_status=0
    brew_installer=$(mktemp "${TMPDIR:-/tmp}/brew-install.XXXXXX") || return 1
    if ! curl -fsSL "$URL_HOMEBREW" -o "$brew_installer"; then
        rm -f "$brew_installer"
        print_error "Failed to download ${g}Homebrew${x} installer"
        return 1
    fi

    # Run Homebrew installer with spinner
    spin "Installing Homebrew (this may take a while)..." env NONINTERACTIVE=1 /bin/bash "$brew_installer" || brew_status=$?
    rm -f "$brew_installer"

    if [[ $brew_status -eq 0 ]]; then
        init_brew_shellenv || { print_error "Failed to initialize Homebrew environment"; return 1; }
        sudo_checkpoint "Homebrew installation" || return 1
        print_success "${g}Homebrew${x} installed$(fmt_version brew)"
        track_install "Homebrew"
        brew analytics off &>/dev/null
        return 0
    else
        print_error "${g}Homebrew${x} installation failed (see ${c}$DEBUGLOG${x})"
        return 1
    fi
}

shell_change_needed() {
    [[ "${SHELL##*/}" != "zsh" ]]
}

# Whether a later step will need the administrator password on macOS
macos_needs_sudo() {
    [[ "$OS_TYPE" == "macos" ]] || return 1
    ! find_brew >/dev/null || shell_change_needed
}

set_default_shell() {
    print_header "Setting default shell"

    local zsh_path
    zsh_path=$(command -v zsh) || { print_error "Cannot find zsh"; return 1; }
    local current_shell="${SHELL##*/}"

    if ! shell_change_needed; then
        print_success "${g}zsh${x} is already the default shell"
        return 0
    fi

    print_info "Current default shell: ${g}$current_shell${x}"

    if ! confirm "Change default shell to ${g}zsh${x}?"; then
        print_info "Skipping default shell change"
        print_info "You can change it later with: ${g}chsh -s ${c}$zsh_path${x}"
        return 0
    fi

    # Ensure zsh is in /etc/shells
    if ! grep -Fqx "$zsh_path" /etc/shells 2>/dev/null; then
        print_info "Adding ${c}$zsh_path${x} to ${c}/etc/shells${x}"
        if ! do_sudo sh -c 'printf "%s\n" "$1" >> /etc/shells' sh "$zsh_path"; then
            print_error "Failed to add zsh to /etc/shells"
            return 1
        fi
    fi

    # Change default shell (use do_sudo to avoid extra password prompt)
    if do_sudo chsh -s "$zsh_path" "$USER"; then
        print_success "Default shell changed to ${g}zsh${x}"
        return 0
    else
        print_error "Failed to change default shell"
        print_info "You can change it manually with: ${g}chsh -s ${c}$zsh_path${x}"
        return 1
    fi
}

post_install_fixes() {
    print_header "Performing post-installation fixes"

    # Create symlink for bat if batcat exists (common on Debian-based Linux)
    if is_debian && [[ -x /usr/bin/batcat ]]; then
        if do_sudo ln -sf /usr/bin/batcat /usr/local/bin/bat; then
            print_info "Created symlink for bat: ${c}bat${x} -> ${c}batcat${x}"
        else
            print_warning "Failed to create bat symlink"
        fi
    else
        print_success "No fixes needed"
    fi
}

## Main installation flow

main() {
    # The current directory may be the installation directory, which gets replaced
    cd "$HOME" || return 1

    # Detect OS first (sets TOTAL_STEPS for correct counter display)
    detect_os

    # Print header
    install_header

    # Requirement checks
    check_os || return 1
    check_locale || return 1
    check_target_dir || return 1

    # Every question, before the first change in the system
    if git_usable; then
        ask_local_work || return 1
    fi
    ask_user_config
    install_sudo || return 1
    if is_debian || macos_needs_sudo; then
        init_sudo || return 1
    fi
    update_system || return 1
    configure_locales || return 1

    # Installation steps
    install_core_utils || return 1
    install_git || return 1
    install_homebrew || return 1
    install_extra_utils || return 1
    install_omp || return 1

    # Cloning zconfig repository
    clone_repository || return 1

    # Handle existing installation
    handle_existing || return 1

    # Moving the clone to its final location
    activate_repository || return 1

    # Creating .zshenv symlink
    create_symlink || return 1

    # Minimize login info on Linux
    minimize_login_info

    # Set default shell to zsh
    set_default_shell || return 1

    # Post-installation fixes
    post_install_fixes

    # Everything required is in place: remove the old code, then do what the
    # user answered about the settings
    finish_installation
    apply_user_config
    save_locale

    # Stop keep-alive and clear cached credentials before exec zsh.
    cleanup_sudo

    # Success message
    installation_successful

    # Prompt to start zsh
    prompt_start_zsh
}

# Always clean up on success, failure, Ctrl+C or termination.
installer_exit() {
    local exit_code=$?
    # A second Ctrl+C must not stop the rollback
    trap '' INT TERM HUP
    [[ "$INSTALL_DONE" -eq 1 ]] || rollback_installation
    cleanup_sudo
    [[ -t 1 ]] && printf '\033[?25h'
    if [[ "$exit_code" -ne 0 ]]; then
        print_error "Installation stopped (exit code: $exit_code)"
        print_info "Installation log: $LOGFILE"
        print_info "Debug log: $DEBUGLOG"
    fi
    return "$exit_code"
}

trap installer_exit EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

# Run main function
main
