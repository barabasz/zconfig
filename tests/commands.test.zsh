# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for the commands in functions/ that have no test file of their own

## rmln

# A local variable named path used to empty PATH, so rm was not found
fpath=($REPO_DIR/functions $fpath)
autoload -Uz rmln
local rmln_dir=$(mktemp -d)
ln -s /etc/hosts $rmln_dir/link
assert_ok rmln $rmln_dir/link
assert_eq "$(print -r -- $rmln_dir/link(N@))" "" "rmln removes the symlink"
# Several at once, and none when one of them is no symlink
ln -s /etc/hosts $rmln_dir/one
ln -s none "$rmln_dir/two words"
: > $rmln_dir/file
assert_rc 1 rmln $rmln_dir/one $rmln_dir/file
assert_rc 0 rmln $rmln_dir/one "$rmln_dir/two words"
assert_eq "$(print -r -- $rmln_dir/*(N:t))" "file" "rmln with several symlinks"
rm -rf $rmln_dir

## lns never overwrites an earlier backup, and replaces a link that only ends at the source
autoload -Uz lns rename-fonts zupdate urlinfo
local keep=$(mktemp -d)
print src > $keep/src
for content in first second third; do
    rm -f $keep/target
    print $content > $keep/target
    lns $keep/src $keep/target >/dev/null
done
assert_eq "$(cat $keep/target.bak)" first "first backup keeps its name"
assert_eq "${(j: :)${(o)${(f)"$(cat $keep/target.bak*(N))"}}}" "first second third" "all backups are kept"
assert_ok test -L $keep/target
# An existing backup directory must not swallow the new one
mkdir -p $keep/dir.bak $keep/dir
lns $keep/src $keep/dir >/dev/null
assert_eq "$(print -rl -- $keep/dir.bak/*(N))" "" "backup directory stays as it was"
assert_ok test -L $keep/dir
# A link that reaches the source another way is not the one asked for
mkdir -p $keep/real
print x > $keep/real/f
ln -s $keep/real $keep/via
ln -s $keep/real/f $keep/direct
lns $keep/via/f $keep/direct >/dev/null
assert_eq "$(readlink $keep/direct)" "$keep/via/f" "a direct link is replaced by one through a symlink"

## rename-fonts skips a name that is taken
mkdir -p $keep/bin $keep/fonts
print -l '#!/bin/sh' 'case "$*" in *same*) echo "FontName: Same";; *) echo "FontName: Other";; esac' > $keep/bin/exiftool
chmod +x $keep/bin/exiftool
print one > $keep/fonts/same1.ttf
print two > $keep/fonts/same2.ttf
print three > $keep/fonts/x.otf
local fonts_out
fonts_out=$(path=($keep/bin $path); cd $keep/fonts && rename-fonts 2>&1)
assert_eq "$status" 1 "skipped font is reported by the status"
assert_eq "${${(M)fonts_out:#*"2 files renamed"*}:+ok}" ok "only real renames are counted"
assert_eq "$(cat $keep/fonts/Same.ttf) $(cat $keep/fonts/same2.ttf) $(cat $keep/fonts/Other.otf)" "one two three" "no font is lost"

# A broken symlink is also a taken name
print four > $keep/fonts/same3.woff.ttf
rm -f $keep/fonts/Same.ttf
ln -s $keep/missing $keep/fonts/Same.ttf
( path=($keep/bin $path); cd $keep/fonts && rename-fonts ) >/dev/null 2>&1
assert_ok test -L $keep/fonts/Same.ttf

## urlinfo skips certificate checks only with --insecure
print -l '#!/bin/sh' 'echo "$*" >> $CURL_LOG' 'while test -n "$1"; do test "$1" = -D && : > "$2"; shift; done' \
    'echo "200|192.0.2.1|443|192.0.2.2|1|0|0|text/html|https://example.com/|0|0|0|0|0|0|0|HTTPS|2"' > $keep/bin/curl
chmod +x $keep/bin/curl
# Usage: _urlinfo_run [option]   Prints the number of curl calls and of those with -k
_urlinfo_run() {
    local log=$keep/curl.log
    : > $log
    ( path=($keep/bin $path); export CURL_LOG=$log; rehash; urlinfo -m "$@" example.com ) >/dev/null 2>&1
    local -a calls=("${(@f)$(cat $log)}")
    REPLY="${#calls} ${#${(@M)calls:#* -k *}}"
}
_urlinfo_run
assert_eq "$REPLY" "2 0" "urlinfo checks certificates"
_urlinfo_run -f
assert_eq "$REPLY" "2 2" "urlinfo --insecure"
rm -rf $keep
unfunction _urlinfo_run

## Every command: help with its description, and an unknown option is refused before
## anything is done. No program that changes the system can be reached here
local box=$(mktemp -d)
box=${box:A}
mkdir -p $box/bin
print -r -- '#!/bin/sh
printf "%s\n" "${0##*/} $*" >> "$CALLS"' > $box/bin/pmset
chmod +x $box/bin/pmset
local name
for name in sudo systemctl brew apt apt-get chsh; do
    cp $box/bin/pmset $box/bin/$name
done
export CALLS=$box/calls
: > $CALLS
path=($box/bin $path)
rehash
local -a names=($REPO_DIR/functions/*(.N:t))
names=(${names:#*.zwc})
autoload -Uz $names
local out line
for name in $names; do
    out=$($name --help </dev/null 2>&1)
    assert_eq "$status" 0 "$name --help"
    line=${${(M)${(f)"$(cat $REPO_DIR/functions/$name)"}:#*\[info\]=*}[1]}
    line=${${line#*\"}%\"*}
    assert_ok eval '[[ $out == *"$line"* ]]'
    ( $name --no-such-option </dev/null &>/dev/null )
    assert_eq "$status" 2 "$name --no-such-option"
done
assert_eq "$(cat $CALLS)" "" "help and errors change nothing"

## ftype
mkfifo $box/pipe
ln -s $box $box/link-dir
ln -s $box/bin/sudo $box/link-file
ln -s $box/none $box/link-broken
local entry
for entry in $box:dir $box/bin/sudo:file $box/pipe:pipe /dev/null:char \
             $box/link-dir:link_dir $box/link-file:link_file $box/link-broken:link_broken; do
    assert_out ${entry##*:} ftype ${entry%:*}
done
assert_out not_found ftype $box/none
assert_fail ftype $box/none
assert_ok eval '[[ $(ftype -l $box/link-broken) == *"broken symbolic link"*"$box/none" ]]'
assert_rc 2 ftype

## j2y and y2j: the stub of yq shows its options, and fails on "bad"
print -r -- '#!/bin/sh
for last in "$@"; do :; done
if test -f "$last"; then input=$(cat "$last"); else input=$(cat); fi
test "$input" = bad && exit 1
printf "%s\n" "$1 $2|$input"' > $box/bin/yq
chmod +x $box/bin/yq
rehash
print data > $box/in
print bad > $box/bad
assert_out "-P -oy|data" j2y $box/in
assert_eq "$(j2y < $box/in)" "-P -oy|data" "j2y from stdin"
assert_out "-oj -P|data" y2j $box/in
assert_ok eval '[[ $(y2j -c $box/in) == "-oj "*"|data" ]]'
for name in j2y y2j; do
    assert_fail $name $box/none
    print old > $box/out
    ( $name $box/in $box/out </dev/null &>/dev/null )
    assert_eq "$status:$(cat $box/out)" "1:old" "$name asks before it overwrites"
    ( $name -f $box/bad $box/out &>/dev/null )
    assert_eq "$status:$(cat $box/out)" "1:old" "$name: a failure keeps the file"
    assert_ok $name -f $box/in $box/out
    assert_ok eval '[[ $(cat $box/out) == *"|data" ]]'
    rm $box/out
    $name - $box/out < $box/in &>/dev/null
    assert_ok eval '[[ $(cat $box/out) == *"|data" ]]'
    out=$($name $box/in $box/none/out 2>/dev/null)
    assert_eq "$status:$out" "1:" "$name: a failed write"
done
# The same file as input and output
cp $box/in $box/same
j2y -f $box/same $box/same >/dev/null
assert_eq "$(cat $box/same)" "-P -oy|data" "j2y in place"

# A file is written byte for byte, also with newlines at the end
print -r -- '#!/bin/sh
for last in "$@"; do :; done
cat "$last"' > $box/bin/yq
for content in $'line\n\n\n' 'no newline.' $'dot.\n'; do
    print -rn -- $content > $box/raw
    for name in j2y y2j; do
        $name -f $box/raw $box/out &>/dev/null
        assert_ok cmp $box/raw $box/out
    done
done

## mdig: sorted by time, the first address, and servers that do not answer
print -r -- '#!/bin/sh
case "$1" in
    @1.1.1.1) printf "x. 60 IN A 192.0.2.1\nx. 60 IN A 192.0.2.2\n;; Query time: 40 msec\n" ;;
    @2.2.2.2) printf "x. 60 IN CNAME y.\n;; Query time: 9 msec\n" ;;
esac' > $box/bin/dig
chmod +x $box/bin/dig
rehash
typeset -gA MDIG_SERVERS=(Slow 1.1.1.1 Fast 2.2.2.2 Dead 3.3.3.3)
local -a lines=("${(@f)$(mdig example.com)}")
local -a rows=()
for line in $lines[-3,-1]; do
    rows+=("${(j: :)${=line}}")
done
assert_eq "${(j:|:)rows}" \
    "Fast (2.2.2.2) 9 (no A record)|Slow (1.1.1.1) 40 192.0.2.1|Dead (3.3.3.3) -- (no A record)" "mdig"
unset MDIG_SERVERS

## ttfb: https unless the address says otherwise
print -r -- '#!/bin/sh
for url in "$@"; do :; done
printf "%s\n" "$url" >> "$CALLS"
printf "%s" "$TTFB"' > $box/bin/curl
chmod +x $box/bin/curl
rehash
: > $CALLS
assert_eq "$(export TTFB=0.123456; ttfb httpbin.org; ttfb http://example.com)" $'123.46 ms\n123.46 ms' "ttfb"
assert_eq "$(cat $CALLS)" $'https://httpbin.org\nhttp://example.com' "ttfb: the address"
assert_eq "$(export TTFB=0.000000; ttfb example.com 2>/dev/null; print $status)" 1 "ttfb without a connection"

## The commands that change the system: files in a directory, and stubs
_SYSTEM_ROOT=$box/root
mkdir -p $_SYSTEM_ROOT/etc/{update-motd.d,needrestart} $box/home
print -r -- '#!/bin/sh
printf "%s\n" "sudo $*" >> "$CALLS"
test -n "$SUDO_FAIL" && exit 1
exec "$@"' > $box/bin/sudo
# sed -i of GNU, also on macOS
print -r -- '#!/bin/sh
test "$1" = -i || exec /usr/bin/sed "$@"
shift
for file in "$@"; do :; done
/usr/bin/sed "$@" > "$file.new" && cat "$file.new" > "$file" && rm "$file.new"' > $box/bin/sed
[[ -x /usr/bin/sed ]] || rm $box/bin/sed
chmod +x $box/bin/*
rehash
local OSTYPE=linux-gnu
local -A saved_release=("${(@kv)ZSH_OS_RELEASE}")
ZSH_OS_RELEASE=(ID ubuntu)

# needrestart: any earlier value, and the rest of the file stays
local conf=$_SYSTEM_ROOT/etc/needrestart/needrestart.conf before
for before in "#\$nrconf{restart} = 'i';" "\$nrconf{restart} = 'l';" "\$nrconf{restart} = 'a';"; do
    print -rl -- "# top" "$before" "\$nrconf{other} = 1;" > $conf
    assert_ok needrestart -d
    assert_eq "$(cat $conf)" "# top"$'\n'"\$nrconf{restart} = 'a';"$'\n'"\$nrconf{other} = 1;" "needrestart -d: $before"
done
assert_ok needrestart -e
assert_eq "${${(f)"$(cat $conf)"}[2]}" "#\$nrconf{restart} = 'i';" "needrestart -e"
assert_eq "$(export SUDO_FAIL=1; needrestart -d &>/dev/null; print $status)" 1 "needrestart without sudo"
print "# no such line" > $conf
assert_fail needrestart -d
assert_rc 2 needrestart
ZSH_OS_RELEASE=(ID debian)
assert_fail needrestart -d

# mli: --dry-run changes nothing, --restore undoes it, and no variable is left
ZSH_OS_RELEASE=(ID ubuntu)
local motd=$_SYSTEM_ROOT/etc/update-motd.d
for name in 00-header 10-help-text 50-motd-news 90-other; do
    print x > $motd/$name
    chmod 755 $motd/$name
done
# Usage: _mli <args>   Then the scripts that may run, and whether ~/.hushlogin exists
_mli() {
    ( HOME=$box/home; mli "$@" &>/dev/null; print -r -- "$status ${(j: :)$(print -r -- $motd/*(N*:t))} ${$(print -r -- $box/home/.hush*(N:t)):-none}" )
}
assert_eq "$(_mli -n)" "0 00-header 10-help-text 50-motd-news 90-other none" "mli --dry-run"
assert_eq "$(_mli)" "0 90-other .hushlogin" "mli"
print x > $box/motd
assert_eq "$(_mli -m $box/motd; readlink $motd/05-header)" "0 90-other .hushlogin"$'\n'"$box/motd" "mli --motd"
assert_eq "$(_mli -r)" "0 00-header 10-help-text 50-motd-news 90-other none" "mli --restore"
assert_fail test -L $motd/05-header
# A wrong path is found before anything changes
assert_eq "$(_mli -m $box/none)" "1 00-header 10-help-text 50-motd-news 90-other none" "mli --motd without the file"
# Without sudo it is no success, and a second run has nothing to do
out=$(export SUDO_FAIL=1; HOME=$box/home; mli 2>&1)
assert_eq "$status" 1 "mli without sudo"
assert_ok eval '[[ $out == *"3 changes failed"* && $out != *"Login information minimized"* ]]'
assert_eq "$(_mli)" "0 90-other .hushlogin" "mli after a failure"
out=$(HOME=$box/home; mli 2>&1)
assert_ok eval '[[ $out == *"already minimized"* && $out != *Disabling* ]]'

# sleepme: the program of the system
: > $CALLS
sleepme 2>/dev/null
OSTYPE=darwin27.0
sleepme
assert_eq "$(cat $CALLS)" "pmset sleepnow" "sleepme on macOS, and nothing on an unknown Linux"
OSTYPE=linux-gnu
( is_debian_based() { return 0 }; sleepme )
assert_eq "${"$(cat $CALLS)"##*$'\n'}" "systemctl suspend" "sleepme on Debian"

## Information about the system, from the files in $_SYSTEM_ROOT
mkdir -p $_SYSTEM_ROOT/proc
print -rl -- $'model name\t: Test CPU' > $_SYSTEM_ROOT/proc/cpuinfo
print -rl -- "MemTotal: 1000 kB" "MemAvailable: 250 kB" > $_SYSTEM_ROOT/proc/meminfo
print "0.42 0.30 0.20" > $_SYSTEM_ROOT/proc/loadavg
out=$(cpuinfo)
assert_ok eval '[[ $out == *"Model: Test CPU"*"0.42"* ]]'
out=$(meminfo)
assert_ok eval '[[ $out == *"(75%)"*"(25%)"* ]]'
# Missing or zero values: one message, and never a division by zero
for content in "" "MemTotal: 0 kB"$'\n'"MemAvailable: 0 kB" "MemTotal: 1000 kB" "MemAvailable: 250 kB"; do
    print -r -- $content > $_SYSTEM_ROOT/proc/meminfo
    out=$(meminfo 2>&1)
    assert_eq "$status:$(( $(print -r -- $out | wc -l) ))" "1:1" "meminfo with '$content'"
    assert_ok eval '[[ $out == *"Cannot read the memory usage."* ]]'
done
_SYSTEM_ROOT=""
ZSH_OS_RELEASE=("${(@kv)saved_release}")
out=$(diskinfo $box)
assert_ok eval '[[ $out == *Total:*Used:*%*Free:*%* ]]'
assert_fail diskinfo $box/none
# A directory named like an option, a file system name with spaces, and one of size 0
mkdir -p $box/dirs/-x
out=$(builtin cd -q $box/dirs && diskinfo -- -x)
assert_ok eval '[[ $out == *"Disk Info: "[^[:space:]]* ]]'
print -r -- '#!/bin/sh
printf "%s\n" "Filesystem 1024-blocks Used Available Capacity Mounted on" "$DF_LINE"' > $box/bin/df
chmod +x $box/bin/df
rehash
out=$(DF_LINE="map auto home 10 4 6 40% /home" diskinfo /home)
assert_ok eval '[[ $out == *"Disk Info: map auto home"*"(40%)"*"(60%)"* ]]'
out=$(DF_LINE="devfs 0 0 0 - /dev" diskinfo /dev 2>&1)
assert_eq "$status" 1 "diskinfo: size 0"
assert_ok eval '[[ $out == *"Invalid path: /dev"* ]]'
rm $box/bin/df
rehash

## zdoc: by name, by number, from the list, and an unknown one
print -r -- '#!/bin/sh
for file in "$@"; do :; done
printf "%s\n" "glow $file"' > $box/bin/glow
chmod +x $box/bin/glow
rehash
assert_out "glow $REPO_DIR/docs/STRUCTURE.md" zdoc struct
assert_out "glow $REPO_DIR/README.md" zdoc 1
assert_fail zdoc nothing
assert_eq "${"$(print 1 | zdoc)"##*$'\n'}" "Type a file number [1-11] to open, or q to quit: glow $REPO_DIR/README.md" "zdoc from the list"
assert_eq "$(print q | zdoc >/dev/null; print $status)" 0 "zdoc: quit"
assert_eq "$(print 99 | zdoc &>/dev/null; print $status)" 1 "zdoc: a wrong number"

# Without glow: plain text, and nothing is installed without a question
: > $CALLS
out=$(path=($box/bin /usr/bin /bin); mv $box/bin/glow $box/glow; rehash; zdoc struct 2>/dev/null </dev/null)
assert_ok eval '[[ $out == "# "* ]]'
assert_eq "$(cat $CALLS)" "" "zdoc installs nothing by itself"
mv $box/glow $box/bin/glow

## zman: all functions, or those with a keyword
out=$(ZDOTDIR=$REPO_DIR; zman array_count)
assert_ok eval '[[ $out == *array_count* && $out != *array_shift* && $out == *"Total: 1 function" ]]'
out=$(ZDOTDIR=$REPO_DIR; zman no-such-thing 2>&1)
assert_eq "$status" 1 "zman: nothing found"
assert_ok eval '[[ $out == *"No functions match: no-such-thing" ]]'

## The rest only has to run
assert_ok fntest a 2
assert_ok zdemo
out=$(HOME=$box/home ZDOTDIR=$box/home zspeed -c 1 2>&1)
assert_eq "$status" 0 "zspeed"
assert_ok eval '[[ $out == *"Interactive Login"* ]]'

rm -rf -- $box
unfunction _mli

## y2j: options after "-" work, and a flag with a value never overwrites a file
autoload -Uz y2j
local y2j_dir=$(mktemp -d)
mkdir $y2j_dir/bin $y2j_dir/work
print -l '#!/bin/sh' "echo ran >> $y2j_dir/log" 'echo "$*"' > $y2j_dir/bin/yq
chmod +x $y2j_dir/bin/yq
print old > $y2j_dir/work/out
print 'a: 1' > $y2j_dir/work/false
_y2j() { ( path=($y2j_dir/bin $path); cd $y2j_dir/work && y2j "$@" </dev/null 2>/dev/null ) }
assert_out "-oj" _y2j - -c
assert_out "-oj" _y2j - --compact
assert_out "-oj" _y2j -c -
assert_eq "${(j: :)${(f)"$(print -rl -- $y2j_dir/work/*(N:t))"}}" "false out" "y2j - -c creates no file"
rm -f $y2j_dir/log
assert_rc 2 _y2j --force=false out
assert_eq "$(cat $y2j_dir/work/out)" old "y2j --force=false changes nothing"
assert_fail test -e $y2j_dir/log
unfunction _y2j
rm -rf $y2j_dir
