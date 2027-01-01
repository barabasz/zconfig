#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start ${0:A}

##
# Settings of zconfig that concern the whole system: ZSH_TIMEZONE and ZSH_LOCALE
# On Debian-based systems they are compared with the system and put in place by the
# commands that bring new settings (zdotfiles, zconfig, zsync, zupdate -a), never at the
# start of a shell. On macOS nothing is changed or reported.
# Depends on: system.zsh (is_debian_based, get_system_timezone), files.zsh, print.zsh
##

# Read the settings as a new shell would get them: this shell has exported the old
# values, so a separate one reads the user's file and then the defaults
# Usage: _system_settings_read
# Sets: reply to (locale timezone), or REPLY to what is wrong with the user's file
# Returns: 0 success, 1 the user's file cannot be used
_system_settings_read() {
    reply=() REPLY=""
    local file=${ZCONFDIR:-}/zconfig.zsh label output
    [[ -n ${ZCONFDIR:-} ]] || { REPLY="ZCONFDIR is not set"; return 1 }
    get_tilde_path $file >/dev/null
    label=$REPLY
    if [[ -L $ZCONFDIR && ! -e $ZCONFDIR ]] || [[ -L $file && ! -e $file ]]; then
        REPLY="$label is behind a broken link"
        return 1
    elif [[ ! -e $file ]]; then
        # No file is fine: the defaults
        file=""
    elif [[ ! -f $file || ! -r $file ]]; then
        REPLY="$label cannot be read"
        return 1
    elif ! zsh -fn $file &>/dev/null; then
        REPLY="$label has a syntax error"
        return 1
    fi
    # The output of the user's file is dropped; the values follow a marker, so
    # that a file which ends the shell is not taken for one without settings
    output=$(env -u ZSH_LOCALE -u ZSH_TIMEZONE zsh -fc '
        source $1/inc/zfiles.zsh
        [[ -n $2 ]] && source $2 >/dev/null
        source $1/inc/zconfig.zsh >/dev/null
        print -r -- "settings:$ZSH_LOCALE:$ZSH_TIMEZONE"
    ' zsh $ZDOTDIR "$file" 2>/dev/null </dev/null)
    output=${output##*$'\n'}
    if [[ $output != settings:*:* ]]; then
        REPLY="$label could not be loaded"
        return 1
    fi
    output=${output#settings:}
    reply=("${output%%:*}" "${output#*:}")
}

# Check whether a locale is generated; names differ in case and dashes
# Usage: _system_locale_available <locale>
# Returns: 0 yes, 1 no, 2 it cannot be told
_system_locale_available() {
    local list
    list=$(LC_ALL=C locale -a 2>/dev/null) || return 2
    local -a names=(${(L)${(f)list}//-/})
    (( ${names[(Ie)${(L)1//-/}]} ))
}

# Check whether a locale can be generated on this system
# Usage: _system_locale_supported <locale>
# Returns: 0 yes, 1 no, 2 the list is missing (the package locales brings it)
_system_locale_supported() {
    local list=$_SYSTEM_ROOT/usr/share/i18n/SUPPORTED
    [[ -r $list ]] || return 2
    grep -Fqx -- "$1 UTF-8" $list
}

# Check whether a name is a time zone of this system
# Usage: _system_timezone_valid <name>
# Returns: 0 yes, 1 no
_system_timezone_valid() {
    local file=$_SYSTEM_ROOT/usr/share/zoneinfo/$1 magic=""
    # No dots and no leading slash, so the path cannot leave the directory
    [[ $1 =~ '^[A-Za-z0-9][A-Za-z0-9_+/-]*$' && -f $file && -r $file ]] || return 1
    magic=$(LC_ALL=C head -c 4 -- $file 2>/dev/null)
    [[ $magic == TZif ]]
}

# Compare the settings with the system
# Usage: _system_settings_diff
# Sets: reply to four elements for each difference: kind (timezone, locale, or
# problem for a setting that cannot be used), current value, wanted value, message
# Returns: 0 everything agrees, or this is not a Debian-based system, 1 otherwise
_system_settings_diff() {
    reply=()
    is_debian_based || return 0
    if ! _system_settings_read; then
        reply=(problem "" "" "System settings are not checked: $REPLY.")
        return 1
    fi
    local loc=${reply[1]} zone=${reply[2]} current
    local -a found=()
    local -i rc

    # An empty value keeps the zone of the system
    if [[ -n $zone ]]; then
        if ! _system_timezone_valid $zone; then
            found+=(problem "" $zone "ZSH_TIMEZONE is not a time zone of this system: ${(V)zone}")
        # By contents, because one zone has several names, e.g. UTC and Etc/UTC
        elif ! cmp -s $_SYSTEM_ROOT/etc/localtime $_SYSTEM_ROOT/usr/share/zoneinfo/$zone; then
            get_system_timezone >/dev/null && current=$REPLY || current=unknown
            found+=(timezone $current $zone "The system timezone is $current, your settings have $zone.")
        fi
    fi

    if [[ ! $loc =~ '^[a-z]{2,3}_[A-Z]{2}\.UTF-8$' ]]; then
        found+=(problem "" $loc "ZSH_LOCALE is not a locale like de_DE.UTF-8: ${(V)loc}")
    else
        _system_locale_available $loc
        rc=$status
        if (( rc == 2 )); then
            found+=(problem "" $loc "The locales of the system cannot be listed.")
        elif (( rc == 1 )); then
            _system_locale_supported $loc
            if (( status == 1 )); then
                found+=(problem "" $loc "ZSH_LOCALE is not a locale of this system: $loc")
            else
                found+=(locale "" $loc "The locale $loc from your settings is not generated.")
            fi
        fi
    fi
    reply=("${found[@]}")
    (( ! ${#reply} ))
}

# Run a command as root, quietly; without a terminal sudo must not ask
# Usage: _system_run <command> [args...]
# Sets: REPLY to the last line of its output, for a message about a failure
# Returns: exit code of the command
_system_run() {
    local -a prefix=()
    if (( EUID != 0 )); then
        [[ -t 0 ]] && prefix=(sudo) || prefix=(sudo -n)
        if (( ! ${+commands[sudo]} )); then
            REPLY="sudo is not installed"
            return 1
        fi
    fi
    local output rc
    # sudo asks on /dev/tty, so its question is seen all the same
    output=$("${prefix[@]}" "$@" 2>&1)
    rc=$status
    REPLY=${${output##*$'\n'}:-exit code $rc}
    return $rc
}

# Set the timezone of the system
# Usage: _system_set_timezone <current> <wanted>
# Returns: 0 success, 1 failure (reported)
_system_set_timezone() {
    # Checked first, so that nobody types a password for nothing, e.g. in a container
    if (( ! ${+commands[timedatectl]} )) || [[ ! -d $_SYSTEM_ROOT/run/systemd/system ]]; then
        printw "Cannot set the timezone $2: this system does not run systemd (timedatectl)."
        return 1
    fi
    printi "Setting timezone: $1 → $2"
    _system_run timedatectl set-timezone $2 && return 0
    printw "Cannot set the timezone $2: $REPLY"
    return 1
}

# Generate a locale; the default locale of the system is not changed
# Usage: _system_generate_locale <locale>
# Returns: 0 success, 1 failure (reported)
_system_generate_locale() {
    local list=$_SYSTEM_ROOT/etc/locale.gen entry="$1 UTF-8"
    local failed="Cannot generate the locale $1"
    printi "Generating locale: $1"
    if [[ "$(dpkg-query -W -f='${Status}' locales 2>/dev/null)" != "install ok installed" ]]; then
        if ! _system_run env DEBIAN_FRONTEND=noninteractive apt-get install -qq -y locales; then
            printw "$failed: the package locales is not installed ($REPLY)"
            return 1
        fi
    fi
    if ! _system_locale_supported $1; then
        printw "ZSH_LOCALE is not a locale of this system: $1"
        return 1
    fi
    if ! grep -Eqs "^[[:space:]]*${1//./\\.}[[:space:]]+UTF-8[[:space:]]*$" $list; then
        # In a line of its own, also when the last one has no end
        if ! _system_run sh -c 'printf "\n%s\n" "$1" >> "$2"' sh $entry $list; then
            printw "$failed: $REPLY"
            return 1
        fi
    fi
    if ! _system_run env LC_ALL=C locale-gen; then
        printw "$failed: $REPLY"
        return 1
    fi
    _system_locale_available $1 && return 0
    printw "$failed: locale-gen did not create it."
    return 1
}

# Put ZSH_TIMEZONE and ZSH_LOCALE in place in the system, where they differ
# Prints nothing when everything agrees; a failure is a warning only
# Usage: _apply_system_settings
# Returns: 0 always, so that the calling command keeps its own result
_apply_system_settings() {
    _system_settings_diff && return 0
    local kind current wanted message
    for kind current wanted message in "${reply[@]}"; do
        case $kind in
            timezone) _system_set_timezone $current $wanted ;;
            locale)   _system_generate_locale $wanted ;;
            *)        printw "$message" ;;
        esac
    done
    return 0
}

# Get the differences between the settings and the system as messages, without
# changing anything
# Usage: _check_system_settings
# Sets: reply to the messages
# Returns: 0 everything agrees, 1 there are differences
_check_system_settings() {
    _system_settings_diff && return 0
    local kind current wanted message
    local -a messages=()
    for kind current wanted message in "${reply[@]}"; do
        messages+=("$message")
    done
    reply=("${messages[@]}")
    return 1
}

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
