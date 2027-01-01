#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start ${0:A}

##
# Archive and compression helper functions
# Depends on: print.zsh (output, yesno)
##

## Internal helpers

# Check that all required commands exist (internal)
# Usage: _archive_need <command>...
# Returns: 0 all found, 127 at least one missing (error printed)
_archive_need() {
    local cmd
    for cmd in "$@"; do
        if (( ! ${+commands[$cmd]} )); then
            printe "'$cmd' is required but not installed."
            return 127
        fi
    done
}

## Extraction

# Write the output of a decompressor to a file (internal)
# The file appears only when it is complete, so a damaged archive never harms
# an existing one. That one is replaced after a question, and never without a
# terminal to ask it.
# Usage: _extract_single <file> <command> [args...]
# Returns: 0 success, 1 failure or not replaced
_extract_single() {
    local out=$1 part=$1.$$.part
    shift
    if [[ -d $out ]]; then
        printe "Cannot write '$out': it is a directory."
        return 1
    fi
    if [[ -e $out || -L $out ]]; then
        if [[ ! -t 0 ]]; then
            printe "'$out' already exists."
            return 1
        fi
        yesno "'$out' already exists. Replace it?" || return 1
    fi
    {
        "$@" >| "$part" && command mv -f -- "$part" "$out"
    } always {
        command rm -f -- "$part"
    }
}

# Check that an archive can be read, and say why not (internal)
# Usage: _archive_is_file <file>
# Returns: 0 yes, 1 no
_archive_is_file() {
    [[ -f $1 ]] && return 0
    if [[ -e $1 ]]; then
        printe "'$1' is not a file."
    else
        printe "'$1' does not exist."
    fi
    return 1
}

# Extract an archive based on its extension
# An archive of a single file (such as .gz) asks before it replaces a file
# Usage: extract <archive> [target_dir]   (default: current directory)
# Returns: 0 success, 1 failure, 2 invalid usage, 127 required tool missing
extract() {
    (( ARGC >= 1 && ARGC <= 2 )) || { _lib_usage "extract <archive> [target_dir]"; return }
    local file=$1 dest=${2:-.}

    _archive_is_file "$file" || return 1
    if [[ ! -d $dest ]]; then
        command mkdir -p -- "$dest" || return 1
    fi
    # Single-file decompressors write next to the source; use an absolute path
    # so the result can be placed in the target directory
    local abs=${file:A} out="$dest/${${file:t}%.*}"

    # :l lowercases, so the match is case-insensitive
    case ${file:l} in
        *.tar.bz2|*.tbz|*.tbz2)  _archive_need tar   && tar -xjf "$abs" -C "$dest" ;;
        *.tar.gz|*.tgz)          _archive_need tar   && tar -xzf "$abs" -C "$dest" ;;
        *.tar.xz|*.txz)          _archive_need tar   && tar -xJf "$abs" -C "$dest" ;;
        *.tar.zst|*.tzst)        _archive_need tar   && tar --zstd -xf "$abs" -C "$dest" ;;
        *.tar.lz4)               _archive_need tar lz4 && lz4 -dc "$abs" | tar -xf - -C "$dest" ;;
        *.tar)                   _archive_need tar   && tar -xf "$abs" -C "$dest" ;;
        *.bz2)                   _archive_need bzip2 && _extract_single "$out" bzip2 -dc "$abs" ;;
        *.gz)                    _archive_need gzip  && _extract_single "$out" gzip -dc "$abs" ;;
        *.xz)                    _archive_need xz    && _extract_single "$out" xz -dc "$abs" ;;
        *.lzma)                  _archive_need xz    && _extract_single "$out" xz --format=lzma -dc "$abs" ;;
        *.zst)                   _archive_need zstd  && _extract_single "$out" zstd -qdc "$abs" ;;
        *.lz4)                   _archive_need lz4   && _extract_single "$out" lz4 -qdc "$abs" ;;
        *.z)                     _archive_need uncompress && _extract_single "$out" uncompress -c "$abs" ;;
        *.zip|*.jar)             _archive_need unzip && unzip -q "$abs" -d "$dest" ;;
        *.rar)                   _archive_need unrar && unrar x -inul "$abs" "$dest/" ;;
        *.7z)                    _archive_need 7z    && 7z x -bd -y "-o$dest" "$abs" >/dev/null ;;
        *.dmg)                   _archive_need hdiutil && hdiutil mount "$abs" ;;
        *)
            printe "'$file' cannot be extracted (unknown format)."
            return 1
            ;;
    esac
}

# List the contents of an archive without extracting it
# Usage: list_archive <archive>
# Output: file list (stdout)
# Returns: 0 success, 1 failure, 2 invalid usage, 127 required tool missing
list_archive() {
    (( ARGC == 1 )) || { _lib_usage "list_archive <archive>"; return }
    local file=$1
    _archive_is_file "$file" || return 1
    case ${file:l} in
        *.tar.lz4)                         _archive_need tar lz4 && lz4 -dc "$file" | tar -tf - ;;
        *.tar.zst|*.tzst)                  _archive_need tar && tar --zstd -tf "$file" ;;
        *.tar|*.tar.*|*.tgz|*.tbz|*.tbz2|*.txz) _archive_need tar && tar -tf "$file" ;;
        *.zip|*.jar)                       _archive_need unzip && unzip -Z1 "$file" ;;
        *.rar)                             _archive_need unrar && unrar lb "$file" ;;
        *.7z)                              _archive_need 7z && 7z l -ba "$file" ;;
        *)
            printe "'$file' cannot be listed (unknown format)."
            return 1
            ;;
    esac
}

## Compression

# Compress a file or directory into a .tar.gz (uses pigz if available)
# Usage: compress <archive_name> <source>
# Returns: 0 success, 1 failure, 2 invalid usage, 127 tar not found
compress() {
    (( ARGC == 2 )) || { _lib_usage "compress <archive_name> <source>"; return }
    local target=$1 source=$2
    [[ $target == *.tar.gz ]] || target+=.tar.gz

    if [[ ! -e $source ]]; then
        printe "Source '$source' does not exist."
        return 1
    fi
    _archive_need tar || return

    # -C parent: store a relative path in the archive.
    # :a (not :A) keeps a symlink's own name. A top-level symlink is followed
    # (its contents are archived, not the link), nested symlinks stay links:
    # for a directory link its children are listed as "link/child" (the OS
    # resolves the link, tar keeps the names); a file link or an empty
    # directory link uses tar -h, which has no nested links to affect.
    local -a tar_opts=() entry=("${source:a:t}")
    if [[ -L $source ]]; then
        local -a children=("${source:a}"/*(DN))
        if [[ -d $source ]] && (( ${#children} )); then
            entry=("${source:a:t}/${^children:t}")
        else
            tar_opts=(-h)
        fi
    fi
    local tool=gzip
    if (( ${+commands[pigz]} )); then
        tool=pigz
        tar $tar_opts -cf - -C "${source:a:h}" $entry | pigz > "$target"
        # pipestatus: fail if either tar or pigz failed
        (( ${pipestatus[1]} == 0 && ${pipestatus[2]} == 0 ))
    else
        tar $tar_opts -czf "$target" -C "${source:a:h}" $entry
    fi || {
        printe "Failed to compress '$source'."
        command rm -f -- "$target"
        return 1
    }
    prints "Compressed '${source:t}' to '$target' using $tool."
}

# Create a zip archive of a folder (ignoring common junk files)
# An existing archive is replaced, as with compress, once the new one is complete
# Usage: zip_folder <archive_name> <folder>
# Returns: 0 success, 1 failure, 2 invalid usage, 127 zip not found
zip_folder() {
    (( ARGC == 2 )) || { _lib_usage "zip_folder <archive_name> <folder>"; return }
    local target=$1 source=$2
    [[ $target == *.zip ]] || target+=.zip

    if [[ ! -d $source ]]; then
        printe "Directory '$source' does not exist."
        return 1
    fi
    _archive_need zip || return

    # Run from the parent directory, so the archive holds a relative path;
    # target is made absolute first because the subshell changes directory
    target=${target:a}
    # zip updates an archive that exists and keeps the old files in it, so it
    # writes to a new one
    local part=${target:r}.$$.part.zip
    {
        if ! ( builtin cd -q -- "${source:a:h}" &&
               zip -r -9 -q "$part" "${source:a:t}" -x "*.DS_Store" "*/.git/*" "*/.svn/*" ) ||
           ! command mv -f -- "$part" "$target"; then
            printe "Failed to zip '$source'."
            return 1
        fi
    } always {
        command rm -f -- "$part"
    }
    prints "Zipped '$source' to '$target'."
}

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
