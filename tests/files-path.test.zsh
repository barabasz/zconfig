# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for lib/files.zsh and lib/path.zsh

local tmp=$(mktemp -d)
print -n x > $tmp/one
: > $tmp/empty
ln -s $tmp/one $tmp/link
mkdir $tmp/dir

## files
assert_ok is_file $tmp/one
assert_ok is_dir $tmp/dir
assert_ok is_link $tmp/link
assert_ok is_empty_file $tmp/empty
assert_fail is_empty_file $tmp/one
assert_ok is_empty_dir $tmp/dir
assert_ok is_same_file $tmp/link $tmp/one
assert_eq "$(get_file_size $tmp/one)" 1 "get_file_size"
assert_eq "$(get_extension archive.tar.gz)" gz "get_extension"
assert_eq "$(get_filename_no_ext /a/b/report.pdf)" report "get_filename_no_ext"
assert_rc 2 get_file_size

## get_file_mode keeps special bits (audit bug #22)
chmod 4755 $tmp/one
assert_eq "$(get_file_mode $tmp/one)" 4755 "setuid bit"
chmod 600 $tmp/one
assert_eq "$(get_file_mode $tmp/one)" 600 "plain mode"

## path arrays (the original PATH is restored before running external commands;
## on macOS rm and mkdir live in /bin, which these tests remove)
local -a saved_path=($path)
path=(/usr/bin /bin)
path_prepend /bin/
assert_eq "${path[*]}" "/bin /usr/bin" "prepend moves existing entry, trims slash"
path_append /usr/bin
assert_eq "${path[*]}" "/bin /usr/bin" "append keeps unique"
assert_fail path_append $tmp/nonexistent
path_remove /bin
assert_eq "${path[*]}" "/usr/bin" "remove"
fpath_append $tmp/dir
assert_eq "${fpath[-1]}" "$tmp/dir" "fpath_append"
assert_rc 2 path_print nosuch
path=($saved_path)

command rm -r -- $tmp

## glob characters in directory names are matched literally
## (${arr:#$var} does not treat $var as a pattern; only ${arr:#$~var} would)
tmp=$(mktemp -d)
mkdir $tmp/a $tmp/b $tmp/'[ab]'
path=($tmp/a $tmp/b)
path_prepend "$tmp/[ab]"
assert_eq "${path[*]}" "$tmp/[ab] $tmp/a $tmp/b" "prepend with [ab] keeps a and b"
path_remove "$tmp/[ab]"
assert_eq "${path[*]}" "$tmp/a $tmp/b" "remove with [ab] is exact"
path=($saved_path)
command rm -r -- $tmp

## get_image_type looks at the content, not at the name
local img=$(mktemp)
local -A heads=(
    jpg $'\xff\xd8\xff\xe0\0\x10JFIF\0\x01'  png $'\x89PNG\r\n\x1a\n\0\0\0\rIHDR'
    gif 'GIF89a123456'  webp $'RIFF\x24\xff\0\0WEBPVP8 '  avif $'\0\0\0\x20ftypavif\0\0'
)
local kind
for kind in ${(k)heads}; do
    print -rn -- "$heads[$kind]" > $img
    assert_eq "$(get_image_type $img)" $kind "get_image_type: $kind"
done
print -n "text" > $img
assert_rc 1 get_image_type $img
: > $img
assert_rc 1 get_image_type $img
rm -f $img
assert_rc 1 get_image_type $img
assert_rc 2 get_image_type

## get_backup_path: the first free name of the day, for files, folders and links
local day backup_dir=$(mktemp -d)
strftime -s day "%Y-%m-%d" $EPOCHSECONDS
mkdir $backup_dir/conf
assert_eq "$(get_backup_path $backup_dir/conf)" "$backup_dir/conf.bak-$day" "get_backup_path first"
assert_eq "$(get_backup_path $backup_dir/conf/)" "$backup_dir/conf.bak-$day" "get_backup_path without the trailing slash"
mkdir $backup_dir/conf.bak-$day
ln -s $backup_dir/nowhere $backup_dir/conf.bak-$day-2
get_backup_path $backup_dir/conf >/dev/null
assert_eq "$REPLY" "$backup_dir/conf.bak-$day-3" "get_backup_path skips taken names and broken links"
assert_rc 2 get_backup_path
assert_rc 2 get_backup_path ""
rm -rf $backup_dir
