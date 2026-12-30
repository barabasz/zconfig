# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for lib/files.zsh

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

## get_file_mode keeps special bits
chmod 4755 $tmp/one
assert_eq "$(get_file_mode $tmp/one)" 4755 "setuid bit"
chmod 600 $tmp/one
assert_eq "$(get_file_mode $tmp/one)" 600 "plain mode"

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

## permissions, owner and links
tmp=$(mktemp -d)
print x > $tmp/a.txt
ln $tmp/a.txt $tmp/hard
ln -s a.txt $tmp/ln
ln -s nowhere $tmp/broken
mkdir $tmp/sub $tmp/.hidden
touch -t 202001010000 $tmp/old
assert_ok is_hardlink $tmp/hard
assert_fail is_hardlink $tmp/old
assert_fail is_executable $tmp/a.txt
assert_ok is_executable $tmp/sub
assert_ok is_readable $tmp/a.txt
assert_ok is_writable $tmp/a.txt
assert_fail is_readable $tmp/none
assert_ok has_visible_files $tmp
: > $tmp/sub/.only-hidden
assert_fail has_visible_files $tmp/sub
assert_out $(id -un) get_file_owner $tmp/a.txt
assert_ok get_file_group $tmp/a.txt
assert_out a.txt resolve_link $tmp/ln
assert_out nowhere resolve_link $tmp/broken
assert_fail resolve_link $tmp/a.txt
assert_out ${tmp:A}/a.txt get_realpath $tmp/ln
assert_fail get_realpath $tmp/broken

## times (the runner sets TZ=UTC)
assert_out 1577836800 get_file_mtime $tmp/old
assert_ok is_newer $tmp/a.txt $tmp/old
assert_fail is_newer $tmp/old $tmp/a.txt
assert_fail is_newer $tmp/a.txt $tmp/none
assert_ok get_file_atime $tmp/old
assert_ok get_file_ctime $tmp/old
assert_ok eval '(( $(file_age $tmp/old) > 86400 && $(file_age $tmp/a.txt) < 600 ))'
assert_fail file_age $tmp/none

## names, counts and creation
assert_out file.txt get_filename /path/to/file.txt
assert_out /path/to get_dirname /path/to/file.txt
assert_out 3 count_files $tmp
assert_out 1 count_files $tmp "*.txt"
assert_out 1 count_dirs $tmp
assert_fail count_files $tmp/none
assert_eq "$(mkcd "$tmp/n e/w" && pwd -P)" "${tmp:A}/n e/w" "mkcd"
assert_ok mkfile "$tmp/m k/f"
assert_ok test -f "$tmp/m k/f"
assert_out "11.77 MiB" format_size 12345678

rm -rf -- $tmp
