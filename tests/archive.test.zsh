# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for lib/archive.zsh

local tmp=$(mktemp -d)

## compress keeps the name of a symlinked source
mkdir -p $tmp/arch/target
print hi > $tmp/arch/target/f
ln -s $tmp/arch/target $tmp/arch/latest
( cd $tmp/arch && compress out latest >/dev/null )
local -a entries=("${(@f)$(tar -tzf $tmp/arch/out.tar.gz)}")
assert_eq "${#${(@)entries:#latest/*}}" 0 "archive entries use the symlink name"
assert_eq "$(( ${entries[(Ie)latest/f]} > 0 ))" 1 "archive contains latest/f"
mkdir -p $tmp/arch/y && tar -xzf $tmp/arch/out.tar.gz -C $tmp/arch/y
assert_fail test -L $tmp/arch/y/latest
assert_eq "$(cat $tmp/arch/y/latest/f)" hi "top-level directory symlink is followed"
ln -s $tmp/arch/target/f $tmp/arch/flink
( cd $tmp/arch && compress out2 flink >/dev/null )
mkdir -p $tmp/arch/x && tar -xzf $tmp/arch/out2.tar.gz -C $tmp/arch/x
assert_fail test -L $tmp/arch/x/flink
assert_eq "$(cat $tmp/arch/x/flink)" hi "top-level file symlink stores contents"

## extract and list_archive undo compress and zip_folder
local out=""
mkdir -p "$tmp/pack/a b" $tmp/pack/.git
print one > "$tmp/pack/a b/f 1"
print junk > $tmp/pack/.DS_Store
( cd $tmp && compress t pack && tar -cf plain.tar pack && gzip -c "pack/a b/f 1" > single.gz ) >/dev/null
local file
for file in t.tar.gz plain.tar; do
    assert_ok extract $tmp/$file $tmp/x-$file
    assert_eq "$(cat "$tmp/x-$file/pack/a b/f 1")" one "extract $file to a new directory"
    out=$(list_archive $tmp/$file)
    assert_ok eval '[[ $out == *"pack/a b/f 1"* ]]'
done
assert_ok extract $tmp/single.gz $tmp/x-gz
assert_eq "$(cat $tmp/x-gz/single)" one "extract a single compressed file"
assert_ok test -f $tmp/single.gz
# A file that exists: kept without a terminal, and also when the archive is damaged
print mine > $tmp/x-gz/single
assert_fail extract $tmp/single.gz $tmp/x-gz
assert_eq "$(cat $tmp/x-gz/single)" mine "extract does not replace a file without a question"
print broken > $tmp/bad.gz
assert_eq "$(extract $tmp/bad.gz $tmp/x-gz &>/dev/null || print failed)" failed "a damaged .gz"
assert_eq "${(j: :)${(@f)$(ls -A $tmp/x-gz)}}" single "a damaged .gz leaves no file"
# With a terminal the answer decides
zmodload zsh/zpty
# Usage: _extract_answer <answer>
_extract_answer() {
    local line
    zpty -b ex "zsh -fc 'source ${(q)REPO_DIR}/tests/run.zsh --lib-only; extract ${(q)tmp}/\$0.gz ${(q)tmp}/x-gz; print done' $2"
    zpty -r ex line '*y/N*' && zpty -w -n ex $1
    zpty -r ex line '*done*'
    zpty -d ex
}
_extract_answer n single
assert_eq "$(cat $tmp/x-gz/single)" mine "extract: the answer no"
print mine > $tmp/x-gz/bad
_extract_answer y bad
assert_eq "$(cat $tmp/x-gz/bad)" mine "a damaged .gz keeps the old file"
_extract_answer y single
assert_eq "$(cat $tmp/x-gz/single)" one "extract: the answer yes"
unfunction _extract_answer
if (( ${+commands[zip]} && ${+commands[unzip]} )); then
    ( cd $tmp && zip_folder z pack ) >/dev/null
    out=$(list_archive $tmp/z.zip)
    assert_ok eval '[[ $out == *"pack/a b/f 1"* && $out != *DS_Store* ]]'
    # Zipped again, it holds no file that is gone from the folder
    print gone > $tmp/pack/gone
    ( cd $tmp && zip_folder z pack && rm pack/gone && zip_folder z pack ) >/dev/null
    assert_eq "${(M)${(f)"$(list_archive $tmp/z.zip)"}:#*gone}" "" "zip_folder replaces an archive"
    assert_eq "$(print -l $tmp/*.part*(N))" "" "zip_folder leaves no partial file"
    assert_ok extract $tmp/z.zip $tmp/x-zip
    assert_eq "$(cat "$tmp/x-zip/pack/a b/f 1")" one "extract a zip"
fi

## Errors: no such file, an unknown format, a damaged archive, a missing tool
print text > $tmp/a.txt
print broken > $tmp/broken.tar.gz
assert_fail extract $tmp/none.zip
assert_fail extract $tmp/a.txt
assert_fail list_archive $tmp/a.txt
assert_ok eval '[[ $(extract $tmp/none.zip 2>&1) == *"does not exist." && $(extract $tmp 2>&1) == *"is not a file." ]]'
assert_eq "$(extract $tmp/broken.tar.gz $tmp/x-broken &>/dev/null || print failed)" failed "a damaged archive"
assert_fail compress $tmp/no $tmp/none
assert_fail zip_folder $tmp/no $tmp/a.txt
assert_eq "$(path=(/nonexistent); extract $tmp/t.tar.gz &>/dev/null; print $status)" 127 "extract without tar"
assert_rc 2 extract

rm -rf -- $tmp
