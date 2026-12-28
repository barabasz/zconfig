# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for lib/path.zsh

local tmp=$(mktemp -d)
mkdir $tmp/dir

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

## fpath, manpath and cdpath
tmp=$(mktemp -d)
fpath_prepend $tmp
assert_eq "${fpath[1]}" $tmp "fpath_prepend"
fpath_remove $tmp
assert_eq "${fpath[(Ie)$tmp]}" 0 "fpath_remove"
manpath=(/usr)
manpath_append $tmp
manpath_prepend /bin
assert_eq "$manpath" "/bin /usr $tmp" "manpath_append and manpath_prepend"
manpath_remove /usr
assert_eq "$manpath" "/bin $tmp" "manpath_remove"
cdpath=()
cdpath_append $tmp
cdpath_prepend /usr
assert_eq "$cdpath" "/usr $tmp" "cdpath_append and cdpath_prepend"
cdpath_remove /usr
assert_eq "$cdpath" $tmp "cdpath_remove"

## path_clean removes directories that do not exist, and keeps the empty element of
## MANPATH, which stands for the default directories
path=($tmp/none $tmp $saved_path)
cdpath=($tmp/none $tmp)
MANPATH=:$tmp/none:$tmp
path_clean
assert_eq "${path[1]} ${path[(Ie)$tmp/none]}" "$tmp 0" "path_clean: PATH"
assert_eq "$cdpath" $tmp "path_clean: CDPATH"
assert_eq "$MANPATH" ":$tmp" "path_clean: MANPATH"
path=($saved_path)
command rm -r -- $tmp
