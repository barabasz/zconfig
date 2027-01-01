# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for functions/zhelp: the version line, the update note from the last
# fetch, and descriptions that are those of the commands themselves

setopt extendedglob

fpath=($REPO_DIR/functions $fpath)
autoload -Uz zhelp
ZDOTDIR=$REPO_DIR

# Usage: _zh_has <text> <pattern>
# Succeeds when a line of the text matches the pattern
_zh_has() { (( ${${(@f)1}[(I)$~2]} )) }

local out
local -a lines rows
out=$(zhelp 2>&1)
assert_eq "$status" 0 "zhelp succeeds"
out=${out//$'\e'\[[0-9;]#m/}
lines=("${(@f)out}")

## The first line: the version, as zinfo has it
get_git_version $REPO_DIR >/dev/null
assert_eq "${lines[1]}" "zconfig ${reply[1]}${reply[2]:+ (${reply[2]})}" "zhelp starts with the version"
assert_fail _zh_has "$out" "Zsh-Config Help"
# No summary of sysinfo or logininfo
local line
for line in $lines; do
    [[ $line == ("This is "|"Logged in as ")* ]] && assert_eq "$line" "" "zhelp: no sysinfo or logininfo"
done

## Each command listed exists, and its description is its own [info]
rows=(${(f)${${out#*$'\nUseful Commands\n\n'}%%$'\n\n'*}})
assert_eq "$(( ${#rows} >= 10 ))" "1" "zhelp lists the useful commands"
local name desc file info
for line in $rows; do
    name=${${line##[[:space:]]#}%%[[:space:]]*}
    desc=${line##[[:space:]]#${name}[[:space:]]#}
    file=$REPO_DIR/functions/$name
    assert_ok test -f $file
    info=""
    [[ "$(cat $file)" =~ '\[info\]="([^"]+)"' ]] && info=$match[1]
    assert_eq "$desc" "$info" "zhelp: description of $name is its [info]"
    assert_fail test -z "$desc"
done
for name in myip sslinfo; do
    assert_eq "${#${(@M)rows:#  $name *}}" "0" "zhelp does not list $name"
done
assert_eq "${#${(@M)rows:#  zwhat *}}" "1" "zhelp lists zwhat"

## Plugin management: functions of lib/plugins.zsh, with the first line of their header
rows=(${(f)${${out#*$'\nPlugin Management\n\n'}%%$'\n\n'*}})
assert_eq "${(j: :)${(@)${(@)rows##[[:space:]]#}%%[[:space:]]*}}" "list_plugins install_plugin update_plugins" "zhelp: plugin functions"
for line in $rows; do
    name=${${line##[[:space:]]#}%%[[:space:]]*}
    desc=${line##[[:space:]]#${name}[[:space:]]#}
    assert_eq "${functions_source[$name]:t}" "plugins.zsh" "$name is in lib/plugins.zsh"
    lines=("${(@f)$(cat $REPO_DIR/lib/plugins.zsh)}")
    local head="$name() {"
    integer at=${lines[(ie)$head]}
    assert_eq "$(( at <= ${#lines} ))" "1" "$name: its definition found"
    integer top=at-1
    while (( top > 1 )) && [[ ${lines[top-1]} == \#* ]]; do
        (( top-- ))
    done
    assert_eq "$desc" "${lines[top]#\# }" "zhelp: description of $name is its header"
done

## The end: one line with zman, zalias, zdoc and zinfo, and no Documentation section
assert_eq "${${(f)out}[-1]}" "All functions: zman · aliases: zalias · documentation: zdoc · state: zinfo" "zhelp ends with the line of zman, zalias, zdoc and zinfo"
assert_fail _zh_has "$out" "Documentation*"

## The update note: only when the last fetch found commits that are not here
local tmp=$(mktemp -d)
git init -q --bare $tmp/remote.git
git clone -q $tmp/remote.git $tmp/clone 2>/dev/null
git -C $tmp/clone -c user.name=t -c user.email=t@t commit -q --allow-empty -m one
git -C $tmp/clone push -q origin HEAD 2>/dev/null
out=$(ZDOTDIR=$tmp/clone zhelp 2>&1)
out=${out//$'\e'\[[0-9;]#m/}
assert_fail _zh_has "$out" "*Update available*"
git clone -q $tmp/remote.git $tmp/other
git -C $tmp/other -c user.name=t -c user.email=t@t commit -q --allow-empty -m two
git -C $tmp/other -c user.name=t -c user.email=t@t commit -q --allow-empty -m three
git -C $tmp/other push -q origin HEAD 2>/dev/null
# Not fetched yet: zhelp does not know
out=$(ZDOTDIR=$tmp/clone zhelp 2>&1)
assert_fail _zh_has "${out//$'\e'\[[0-9;]#m/}" "*Update available*"
git -C $tmp/clone fetch -q
out=$(ZDOTDIR=$tmp/clone zhelp 2>&1)
out=${out//$'\e'\[[0-9;]#m/}
assert_eq "${${${(f)out}[2]}##*([[:space:]]|i)Update}" " available (2 commits), run zupdate." "zhelp: an update found by the last fetch"
rm -rf $tmp
