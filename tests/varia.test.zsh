# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for lib/varia.zsh, except race_first and run_timeout (race.test.zsh)

local tmp=$(mktemp -d)

## source_zsh_dir follows symlinks to .zsh files
mkdir -p $tmp/src $tmp/real
print 'SRC_REAL=1' > $tmp/real/one.zsh
ln -s $tmp/real/one.zsh $tmp/src/linked.zsh
unset SRC_REAL
source_zsh_dir $tmp/src
assert_eq "${SRC_REAL:-}" 1 "symlinked file sourced"

## concatenate_zsh_dir keeps blank lines in here-documents, ignores here-strings
mkdir -p $tmp/cat
print -rl -- 'x=$(cat <<EOF' 'line1' '' 'line3' 'EOF' ')' '# comment' '' 'y=$(cat <<< word)' '# dropped' > $tmp/cat/a.zsh
concatenate_zsh_dir $tmp/cat $tmp/out.zsh >/dev/null
local -a got=("${(@f)$(<$tmp/out.zsh)}")
assert_eq "${got[(I)line1]}" "$(( ${got[(I)line3]} - 2 ))" "blank line inside here-document kept"
assert_eq "${got[(I)\# dropped]}" 0 "comment after here-string removed"

## autoload_dir: the order in fpath, and which files become functions
mkdir -p $tmp/first $tmp/second
print 'print first' > $tmp/first/cmd_a
print 'print second' > $tmp/second/cmd_a
print x > $tmp/second/_private
( autoload_dir $tmp/first
  autoload_dir -a $tmp/first $tmp/second
  assert_eq "${fpath[1]}|${fpath[2]}" "$tmp/first|$tmp/second" "autoload_dir -a"
  assert_eq "$(cmd_a) ${+functions[_private]}" "first 0" "the first directory wins"
  (( T_FAIL == 0 )) ) || assert_eq failed ok "autoload_dir"
assert_ok autoload_dir $tmp/none

## Commands: is_installed and utype
assert_ok is_installed ls cat
assert_fail is_installed ls no_such_command
assert_rc 2 is_installed
assert_out builtin utype print
assert_out keyword utype if
assert_out file utype ls
assert_out function utype utype
assert_out notfound utype no_such_command
assert_eq "$(alias ls='ls -l'; utype ls)" alias "utype: an alias comes first"

## Timing: the status of the command, and numbers in REPLY and reply
assert_rc 3 etime sh -c 'exit 3'
etime true >/dev/null
assert_ok eval '[[ $REPLY == <->.<-> ]]'
bench 3 true >/dev/null
assert_ok eval '(( ${#reply} == 3 && reply[2] <= reply[1] && reply[1] <= reply[3] ))'
assert_fail bench 2 false
assert_rc 2 bench 0 true

## retry: until the first success, or the status of the last attempt
_test_third() { print >> $tmp/count; (( $(wc -l < $tmp/count) >= 3 )) }
assert_ok retry 5 0 -- _test_third
assert_eq "$(( $(wc -l < $tmp/count) ))" 3 "retry stops after a success"
_test_seven() { return 7 }
assert_rc 7 retry 2 0 -- _test_seven
assert_rc 2 retry 0 true
unfunction _test_third _test_seven

## backup_file, is_debug, confirm and argsinfo
print content > $tmp/save
backup_file $tmp/save >/dev/null
assert_eq "$(cat $REPLY)" content "backup_file"
assert_rc 127 backup_file $tmp/none
assert_fail is_debug
assert_eq "$(ZSH_DEBUG=1; is_debug && print on)" on "is_debug"
assert_eq "$(confirm "Sure?" </dev/null &>/dev/null; print $status)" 1 "confirm without an answer is no"
assert_eq "${${(f)"$(argsinfo a 'b c')"}[-1]}" "#2: b c" "argsinfo"
assert_rc 2 argsinfo

rm -rf -- $tmp
