#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start ${0:A}

##
# Filesystem helper functions
# Depends on: zsh/stat (zstat), zsh/system (sysread), zsh/datetime (strftime), math.zsh (format_bytes, used by format_size),
#             print.zsh and varia.zsh (output and confirm, used by _yq_convert)
# Getters print the result and also set REPLY (use REPLY to avoid subshells)
##

## Type and permission checks

# Check if path exists and is a regular file
# Usage: is_file <path>
# Returns: 0 true, 1 false, 2 invalid usage
is_file() {
    (( ARGC == 1 )) || return 2
    [[ -f $1 ]]
}

# Check if path exists and is a directory
# Usage: is_dir <path>
# Returns: 0 true, 1 false, 2 invalid usage
is_dir() {
    (( ARGC == 1 )) || return 2
    [[ -d $1 ]]
}
# Alias: is_folder
functions[is_folder]=$functions[is_dir]

# Check if path is a symbolic link (also a broken one)
# Usage: is_link <path>
# Returns: 0 true, 1 false, 2 invalid usage
is_link() {
    (( ARGC == 1 )) || return 2
    [[ -L $1 ]]
}
# Alias: is_symlink
functions[is_symlink]=$functions[is_link]

# Check if file is a hard link (link count > 1)
# Usage: is_hardlink <file>
# Returns: 0 true, 1 false, 2 invalid usage
is_hardlink() {
    (( ARGC == 1 )) || return 2
    [[ -f $1 ]] || return 1
    local -a stats
    zstat -A stats +nlink -- "$1" 2>/dev/null || return 1
    (( stats[1] > 1 ))
}

# Check if file is executable
# Usage: is_executable <path>
# Returns: 0 true, 1 false, 2 invalid usage
is_executable() {
    (( ARGC == 1 )) || return 2
    [[ -x $1 ]]
}

# Check if file/dir is writable
# Usage: is_writable <path>
# Returns: 0 true, 1 false, 2 invalid usage
is_writable() {
    (( ARGC == 1 )) || return 2
    [[ -w $1 ]]
}

# Check if file/dir is readable
# Usage: is_readable <path>
# Returns: 0 true, 1 false, 2 invalid usage
is_readable() {
    (( ARGC == 1 )) || return 2
    [[ -r $1 ]]
}

# Check if directory is empty (hidden files count as content)
# Usage: is_empty_dir <dir>
# Returns: 0 true, 1 false (or not a directory), 2 invalid usage
is_empty_dir() {
    (( ARGC == 1 )) || return 2
    [[ -d $1 ]] || return 1
    # D: dotfiles, N: nullglob, [1]: stop after first match (fast)
    local -a files=("$1"/*(DN[1]))
    (( ${#files} == 0 ))
}

# Check if regular file is empty (size 0)
# Usage: is_empty_file <file>
# Returns: 0 true, 1 false (or not a regular file), 2 invalid usage
is_empty_file() {
    (( ARGC == 1 )) || return 2
    [[ -f $1 && ! -s $1 ]]
}

# Check if directory has at least one non-hidden entry
# Usage: has_visible_files <dir>
# Returns: 0 true, 1 false (or not a directory), 2 invalid usage
has_visible_files() {
    (( ARGC == 1 )) || return 2
    [[ -d $1 ]] || return 1
    local -a files=("$1"/*(N[1]))
    (( ${#files} > 0 ))
}

# Check if first file is newer than second (by modification time)
# Usage: is_newer <file1> <file2>
# Returns: 0 true, 1 false (also if either file is missing), 2 invalid usage
is_newer() {
    (( ARGC == 2 )) || return 2
    [[ $1 -nt $2 ]]
}

# Check if two paths point to the same file (same device and inode)
# Usage: is_same_file <path1> <path2>
# Returns: 0 true, 1 false, 2 invalid usage
is_same_file() {
    (( ARGC == 2 )) || return 2
    [[ $1 -ef $2 ]]
}

## Statistics and info (zstat, no subshells)

# Get file size in bytes
# Usage: get_file_size <file>
# Output: size in bytes (stdout); also sets REPLY
# Returns: 0 success, 1 not a regular file, 2 invalid usage
get_file_size() {
    (( ARGC == 1 )) || return 2
    [[ -f $1 ]] || return 1
    local -a stats
    zstat -A stats +size -- "$1" 2>/dev/null || return 1
    REPLY=$stats[1]
    print -r -- "$REPLY"
}

# Get the type of an image from its first bytes, whatever its name says
# Usage: get_image_type <file>
# Example: get_image_type photo.png -> webp
# Output: jpg, png, gif, webp or avif (stdout); also sets REPLY
# Returns: 0 success, 1 not a readable file or another type, 2 invalid usage
get_image_type() {
    (( ARGC == 1 )) || return 2
    REPLY=""
    [[ -f $1 && -r $1 ]] || return 1
    # Bytes, not characters
    local LC_ALL=C head=""
    sysread -s 12 head < "$1"
    case $head in
        $'\xff\xd8\xff'*) REPLY=jpg ;;
        $'\x89PNG\r\n\x1a\n'*) REPLY=png ;;
        GIF8[79]a*) REPLY=gif ;;
        RIFF????WEBP) REPLY=webp ;;
        ????ftypavi[fs]) REPLY=avif ;;
        *) return 1 ;;
    esac
    print -r -- "$REPLY"
}

# Get file permissions in octal format (special bits included when set)
# Usage: get_file_mode <path>
# Example: get_file_mode /etc/hosts -> 644, get_file_mode /usr/bin/sudo -> 4755
# Output: octal mode (stdout); also sets REPLY
# Returns: 0 success, 1 not found, 2 invalid usage
get_file_mode() {
    (( ARGC == 1 )) || return 2
    [[ -e $1 || -L $1 ]] || return 1
    local -a mode
    zstat -A mode +mode -- "$1" 2>/dev/null || return 1
    # Keep permission and special bits (setuid/setgid/sticky), drop file type
    local -i perm=$(( mode[1] & 8#7777 ))
    local oct=$(( [##8] perm ))
    # (l:3::0:) would truncate 4-digit modes, so pad only when shorter
    REPLY=$oct
    (( ${#oct} < 3 )) && REPLY=${(l:3::0:)oct}
    print -r -- "$REPLY"
}

# Get file owner (user name)
# Usage: get_file_owner <path>
# Output: user name (stdout); also sets REPLY
# Returns: 0 success, 1 not found, 2 invalid usage
get_file_owner() {
    (( ARGC == 1 )) || return 2
    [[ -e $1 || -L $1 ]] || return 1
    local -a stats
    # -s: return names instead of numeric ids
    zstat -s -A stats +uid -- "$1" 2>/dev/null || return 1
    REPLY=$stats[1]
    print -r -- "$REPLY"
}

# Get file group (group name)
# Usage: get_file_group <path>
# Output: group name (stdout); also sets REPLY
# Returns: 0 success, 1 not found, 2 invalid usage
get_file_group() {
    (( ARGC == 1 )) || return 2
    [[ -e $1 || -L $1 ]] || return 1
    local -a stats
    zstat -s -A stats +gid -- "$1" 2>/dev/null || return 1
    REPLY=$stats[1]
    print -r -- "$REPLY"
}

# Resolve symbolic link target, one level (readlink equivalent)
# Usage: resolve_link <symlink>
# Output: target path (stdout); also sets REPLY
# Returns: 0 success, 1 not a symlink, 2 invalid usage
resolve_link() {
    (( ARGC == 1 )) || return 2
    [[ -L $1 ]] || return 1
    local -a stats
    zstat -A stats +link -- "$1" 2>/dev/null || return 1
    REPLY=$stats[1]
    print -r -- "$REPLY"
}

# Get absolute path with all symlinks resolved (realpath equivalent)
# Usage: get_realpath <path>
# Output: absolute path (stdout); also sets REPLY
# Returns: 0 success, 1 not found, 2 invalid usage
get_realpath() {
    (( ARGC == 1 )) || return 2
    [[ -e $1 ]] || return 1
    REPLY=${1:A}
    print -r -- "$REPLY"
}

# Get modification time (epoch)
# Usage: get_file_mtime <path>
# Output: seconds since epoch (stdout); also sets REPLY
# Returns: 0 success, 1 not found, 2 invalid usage
get_file_mtime() {
    (( ARGC == 1 )) || return 2
    [[ -e $1 ]] || return 1
    local -a stats
    zstat -A stats +mtime -- "$1" 2>/dev/null || return 1
    REPLY=$stats[1]
    print -r -- "$REPLY"
}

# Get last access time (epoch)
# Usage: get_file_atime <path>
# Output: seconds since epoch (stdout); also sets REPLY
# Returns: 0 success, 1 not found, 2 invalid usage
get_file_atime() {
    (( ARGC == 1 )) || return 2
    [[ -e $1 ]] || return 1
    local -a stats
    zstat -A stats +atime -- "$1" 2>/dev/null || return 1
    REPLY=$stats[1]
    print -r -- "$REPLY"
}

# Get inode change time (epoch)
# Usage: get_file_ctime <path>
# Output: seconds since epoch (stdout); also sets REPLY
# Returns: 0 success, 1 not found, 2 invalid usage
get_file_ctime() {
    (( ARGC == 1 )) || return 2
    [[ -e $1 ]] || return 1
    local -a stats
    zstat -A stats +ctime -- "$1" 2>/dev/null || return 1
    REPLY=$stats[1]
    print -r -- "$REPLY"
}

# Get file age in seconds (time since last modification)
# Usage: file_age <path>
# Output: seconds (stdout); also sets REPLY
# Returns: 0 success, 1 not found, 2 invalid usage
file_age() {
    (( ARGC == 1 )) || return 2
    get_file_mtime "$1" >/dev/null || return
    REPLY=$(( EPOCHSECONDS - REPLY ))
    print -r -- "$REPLY"
}

## Path manipulation (wrappers around zsh modifiers)
# In loops use the modifiers directly (${var:t}), or REPLY instead of $(...)

# Get filename from path (basename equivalent)
# Usage: get_filename <path>
# Example: get_filename "/path/to/file.txt" -> file.txt
# Output: filename (stdout); also sets REPLY
# Returns: 0 success, 2 invalid usage
get_filename() {
    (( ARGC == 1 )) || return 2
    REPLY="${1:t}"
    print -r -- "$REPLY"
}

# Get directory from path (dirname equivalent)
# Usage: get_dirname <path>
# Example: get_dirname "/path/to/file.txt" -> /path/to
# Output: directory (stdout); also sets REPLY
# Returns: 0 success, 2 invalid usage
get_dirname() {
    (( ARGC == 1 )) || return 2
    REPLY="${1:h}"
    print -r -- "$REPLY"
}

# Get file extension (without dot)
# Usage: get_extension <path>
# Example: get_extension "image.jpg" -> jpg
# Output: extension (stdout); also sets REPLY
# Returns: 0 success, 2 invalid usage
get_extension() {
    (( ARGC == 1 )) || return 2
    REPLY="${1:e}"
    print -r -- "$REPLY"
}

# Get filename without extension
# Usage: get_filename_no_ext <path>
# Example: get_filename_no_ext "/tmp/image.jpg" -> image
# Output: filename (stdout); also sets REPLY
# Returns: 0 success, 2 invalid usage
get_filename_no_ext() {
    (( ARGC == 1 )) || return 2
    REPLY="${1:t:r}"
    print -r -- "$REPLY"
}

# Get a path with the home directory shown as ~
# Unlike ${(D)path}, never uses named directories such as ~zconf, which mean
# nothing to someone who has not defined them. A resolved path (:A) is shortened
# too when the home directory is reached through a symlink.
# Usage: get_tilde_path <path>
# Example: get_tilde_path "$HOME/.config/zconfig" -> ~/.config/zconfig
# Output: the path (stdout); also sets REPLY
# Returns: 0 success, 2 invalid usage
get_tilde_path() {
    (( ARGC == 1 )) || return 2
    REPLY=$1
    local home
    for home in ${HOME:-} ${HOME:+${HOME:A}}; do
        if [[ $1 == "$home" || $1 == "$home"/* ]]; then
            REPLY="~${1#"$home"}"
            break
        fi
    done
    print -r -- "$REPLY"
}

# Get a text with every path under the home directory shown as ~, e.g. a line
# that names several paths; like get_tilde_path, without named directories.
# /home/al in /home/alice is left alone: only a whole home path is replaced.
# Usage: get_tilde_text <text>
# Example: get_tilde_text "$HOME/a -> $HOME/b" -> ~/a -> ~/b
# Output: the text (stdout); also sets REPLY
# Returns: 0 success, 2 invalid usage
get_tilde_text() {
    (( ARGC == 1 )) || return 2
    setopt local_options extended_glob
    local home
    REPLY=$1
    for home in ${HOME:+${HOME:A}} ${HOME:-}; do
        [[ $home == / ]] && continue
        REPLY=${REPLY//(#b)${(b)home}([^[:alnum:]_.-]|(#e))/\~${match[1]}}
    done
    print -r -- "$REPLY"
}

# Find a free name for a backup next to a file or directory
# Usage: get_backup_path <path>
# Example: get_backup_path ~/.config/zconfig -> ~/.config/zconfig.bak-2026-12-27 (then -2, -3...)
# Output: the path (stdout); also sets REPLY
# Returns: 0 success, 2 invalid usage
get_backup_path() {
    (( ARGC == 1 )) && [[ -n $1 ]] || return 2
    local base
    strftime -s base "%Y-%m-%d" $EPOCHSECONDS
    base="${1%/}.bak-$base"
    REPLY=$base
    local -i n=1
    while [[ -e $REPLY || -L $REPLY ]]; do
        REPLY="$base-$(( ++n ))"
    done
    print -r -- "$REPLY"
}

## Utilities

# Count regular files in directory (non-recursive)
# Usage: count_files [dir] [pattern]   (defaults: current dir, *)
# Output: number of files (stdout); also sets REPLY
# Returns: 0 success, 1 not a directory, 2 invalid usage
count_files() {
    (( ARGC <= 2 )) || return 2
    local dir=${1:-.}
    local pattern=${2:-*}
    [[ -d $dir ]] || return 1
    # (.): regular files only, (N): nullglob
    local -a files=($dir/$~pattern(N.))
    REPLY=${#files}
    print -r -- "$REPLY"
}

# Count directories in directory (non-recursive)
# Usage: count_dirs [dir] [pattern]   (defaults: current dir, *)
# Output: number of directories (stdout); also sets REPLY
# Returns: 0 success, 1 not a directory, 2 invalid usage
count_dirs() {
    (( ARGC <= 2 )) || return 2
    local dir=${1:-.}
    local pattern=${2:-*}
    [[ -d $dir ]] || return 1
    # (/): directories only, (N): nullglob
    local -a dirs=($dir/$~pattern(N/))
    REPLY=${#dirs}
    print -r -- "$REPLY"
}

# Create directory (with parents) and change into it
# Usage: mkcd <dir>
# Returns: 0 success, 1 mkdir/cd failure, 2 invalid usage
mkcd() {
    (( ARGC == 1 )) || return 2
    mkdir -p -- "$1" && cd -- "$1"
}

# Create a file and its parent directories if they don't exist
# Usage: mkfile <path>
# Returns: 0 success, 1 failure, 2 invalid usage
mkfile() {
    (( ARGC == 1 )) || return 2
    local dir=${1:h}
    [[ -d $dir ]] || mkdir -p -- "$dir" || return 1
    touch -- "$1"
}

# Format bytes into human readable size (alias for format_bytes, IEC units)
# Usage: format_size <bytes>
# Example: format_size 12345678 -> 11.77 MiB
# Output: formatted size (stdout); also sets REPLY
# Returns: 0 success, 2 invalid usage
format_size() {
    (( ARGC == 1 )) || return 2
    format_bytes "$1"
}

# Convert a file or stdin with yq, for j2y and y2j (internal)
# Asks before it overwrites a file, unless <force> is 1. The file is written only after
# a successful conversion, also when it is the input too.
# Usage: _yq_convert <input> <output> <force> <yq option>...   (input - is stdin, output "" is stdout)
# Returns: 0 success, 1 no input, not confirmed, or a failed conversion or write; to stdout, that of yq
_yq_convert() {
    local input=$1 output=$2 converted
    local -i force=$3
    shift 3
    local -a source=()
    if [[ $input != - ]]; then
        if [[ ! -f $input ]]; then
            printe "Input file not found: ${c}$input${x}"
            return 1
        fi
        source=("$input")
    fi
    if [[ -f $output ]] && (( ! force )); then
        confirm "File ${c}$output${x} exists. Overwrite?" || return 1
    fi
    if [[ -z $output ]]; then
        yq "$@" $source
        return
    fi
    # The dot keeps the newlines at the end, which $(...) would remove
    converted=$(yq "$@" $source && print -n .) || return 1
    print -rn -- "${converted%.}" >| "$output" || return 1
    prints "Converted: ${c}$input${x} -> ${c}$output${x}"
}

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
