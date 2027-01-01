# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for lib/compile.zsh

local tmp=$(mktemp -d)

## clean_dir removes hidden .zwc files (e.g. .zshrc.zwc)
mkdir -p $tmp/zwc
: > $tmp/zwc/.zshrc.zwc
: > $tmp/zwc/a.zsh.zwc
clean_dir $tmp/zwc >/dev/null
local -a left=($tmp/zwc/*(ND))
assert_eq "${#left}" 0 "hidden .zwc removed"

## source_cached_init (lib/compile.zsh)
local sci_dir=$(mktemp -d)
local sci_dep=$sci_dir/dep
local sci_cache=$sci_dir/sub/init.zsh
local sci_count=$sci_dir/count
print "dep1" > $sci_dep
print 0 > $sci_count
_sci_gen() {
    local -i n=$(cat $sci_count)
    print $(( n + 1 )) > $sci_count
    print "SCI_VAL=v$(( n + 1 ))"
}
# First run generates, compiles and sources
assert_ok source_cached_init "$sci_cache" "$sci_dep" -- _sci_gen
assert_eq "$SCI_VAL" "v1" "source_cached_init: first run sources generated code"
assert_ok test -f "${sci_cache}.zwc"
assert_eq "$(cat $sci_count)" "1" "source_cached_init: ran generator once"
# Second run uses cache without calling generator
SCI_VAL=""
assert_ok source_cached_init "$sci_cache" "$sci_dep" -- _sci_gen
assert_eq "$SCI_VAL" "v1" "source_cached_init: second run reuses cache"
assert_eq "$(cat $sci_count)" "1" "source_cached_init: generator not re-run when fresh"
# Missing .zwc is rebuilt without re-running generator
rm -f "${sci_cache}.zwc"
assert_ok source_cached_init "$sci_cache" "$sci_dep" -- _sci_gen
assert_ok test -f "${sci_cache}.zwc"
assert_eq "$(cat $sci_count)" "1" "source_cached_init: missing .zwc recompiled without regenerating"
# Newer dependency triggers rebuild
touch -t 202001010000 "$sci_cache"
assert_ok source_cached_init "$sci_cache" "$sci_dep" -- _sci_gen
assert_eq "$SCI_VAL" "v2" "source_cached_init: newer dep triggers rebuild"
assert_eq "$(cat $sci_count)" "2" "source_cached_init: generator ran again"
# Swapped symlink to an older-mtime binary (Homebrew upgrade) triggers rebuild
local sci_v1=$sci_dir/bin_v1 sci_v2=$sci_dir/bin_v2 sci_link=$sci_dir/tool
print "v1" > $sci_v1
print "v2" > $sci_v2
touch -t 202001010000 "$sci_v1" "$sci_v2"
ln -s "$sci_v1" "$sci_link"
local sci_sym_cache=$sci_dir/sym_init.zsh
assert_ok source_cached_init "$sci_sym_cache" "$sci_link" -- _sci_gen
assert_eq "$SCI_VAL" "v3" "source_cached_init: initial symlink build"
ln -sf "$sci_v2" "$sci_link"
assert_ok source_cached_init "$sci_sym_cache" "$sci_link" -- _sci_gen
assert_eq "$SCI_VAL" "v4" "source_cached_init: swapped symlink with older target triggers rebuild"
# Failed rebuild keeps and still loads previous working cache
SCI_VAL=""
touch -t 202001010000 "$sci_cache"
assert_ok source_cached_init "$sci_cache" "$sci_dep" -- false
assert_eq "$SCI_VAL" "v2" "source_cached_init: failed rebuild still loads previous cache"
assert_eq "${${(@f)$(cat $sci_cache)}[-1]}" "SCI_VAL=v2" "source_cached_init: failed rebuild keeps previous cache content"
# Failed initial build (no previous cache) returns 1
assert_fail source_cached_init "$sci_dir/missing_init.zsh" "$sci_dep" -- false
assert_rc 2 source_cached_init "$sci_cache" "$sci_dep"
rm -rf $sci_dir
unset SCI_VAL
unfunction _sci_gen

## needs_compile, compile_file and compile_dir
mkdir -p $tmp/dir
print 'DIR_A=1' > $tmp/dir/a.zsh
print 'broken () { (' > $tmp/dir/bad.zsh
assert_ok needs_compile $tmp/dir/a.zsh
assert_ok compile_file $tmp/dir/a.zsh
assert_fail needs_compile $tmp/dir/a.zsh
touch -t 203001010000 $tmp/dir/a.zsh
assert_ok needs_compile $tmp/dir/a.zsh
assert_fail compile_file $tmp/dir/none.zsh
assert_fail compile_dir $tmp/dir 1
assert_ok test -f $tmp/dir/a.zsh.zwc
rm $tmp/dir/bad.zsh
assert_ok compile_dir $tmp/dir 1

## compile_functions_dir: a removed function leaves the digest
mkdir $tmp/funcs
print 'print one' > $tmp/funcs/one
print 'print two' > $tmp/funcs/two
assert_ok compile_functions_dir $tmp/funcs 1
assert_ok zcompile -t $tmp/funcs.zwc two
# The digest is newer than the files left, but older than the removal
touch -t 202001010000 $tmp/funcs/one
touch -t 202101010000 $tmp/funcs.zwc
rm $tmp/funcs/two
assert_ok compile_functions_dir $tmp/funcs 1
assert_ok zcompile -t $tmp/funcs.zwc one
assert_fail zcompile -t $tmp/funcs.zwc two

## The whole configuration: compiled, and then cleaned with every .zwc
local zroot=$tmp/zroot
mkdir -p $zroot/{lib,inc,apps,functions}
print 'A=1' | tee $zroot/lib/a.zsh $zroot/inc/b.zsh $zroot/apps/c.zsh $zroot/.zshrc >/dev/null
print 'print hi' > $zroot/functions/hi
# Usage: _in_zroot <command>
_in_zroot() {
    ( ZDOTDIR=$zroot ZSH_LIB_DIR=$zroot/lib ZSH_INC_DIR=$zroot/inc ZSH_APPS_DIR=$zroot/apps ZSH_FUNCS_DIR=$zroot/functions
      "$@" )
}
assert_ok _in_zroot compile_zsh_config -q
local -a compiled=($zroot/**/*.zwc(DN))
assert_eq "${(j: :)${(@o)compiled#$zroot/}}" ".zshrc.zwc apps/c.zsh.zwc functions.zwc inc/b.zsh.zwc lib/a.zsh.zwc" "compile_zsh_config"
assert_ok eval '[[ $(_in_zroot compile_zsh_config) == *"zconfig is already compiled." ]]'
assert_ok _in_zroot clean_zsh_config
assert_ok eval '[[ $(_in_zroot compile_zsh_config) == *"zconfig compiled: 5 files." ]]'
assert_ok _in_zroot clean_zsh_config
compiled=($zroot/**/*.zwc(DN))
assert_eq "${#compiled}" 0 "clean_zsh_config"
assert_ok test -f $zroot/.zshrc
unfunction _in_zroot

rm -rf -- $tmp
