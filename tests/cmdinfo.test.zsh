# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for lib/cmdinfo.zsh, and for zwhat, zver and zwhere, which are built on it

local tmp=$(mktemp -d)
tmp=${tmp:A}
mkdir -p $tmp/bin $tmp/libexec $tmp/share/man/man1
print -r -- '#!/bin/sh
test "$1" = --version && echo "tool version 3.2.1 (build 7)"' > $tmp/libexec/tool
print -r -- "#!/bin/sh
exec \"$tmp/libexec/tool\" \"\$@\"" > $tmp/bin/tool
# Only -V, and no version at all
print -r -- '#!/bin/sh
test "$1" = -V && echo "old 1.5" && exit 0
exit 1' > $tmp/bin/old
print -r -- '#!/bin/sh
exit 1' > $tmp/bin/mute
chmod +x $tmp/bin/* $tmp/libexec/*
path=($tmp/bin $path)
fpath=($REPO_DIR/functions $fpath)
autoload -Uz zwhat zver zwhere zapp

## The version, whatever option shows it, and of a command of zconfig
assert_out 3.2.1 get_cmd_version tool
assert_out 1.5 get_cmd_version old
assert_out unknown get_cmd_version mute
assert_fail get_cmd_version mute
assert_fail get_cmd_version no_such_command
assert_ok eval '[[ $(get_cmd_version zapp) == <->.<->.<-> ]]'
assert_rc 2 get_cmd_version

## The place: a wrapper leads to its program, an alias to its command
assert_out $tmp/libexec/tool get_cmd_path tool
assert_out $tmp/bin/old get_cmd_path old
assert_eq "$(alias short='old -x'; get_cmd_path short)" $tmp/bin/old "get_cmd_path of an alias"
assert_out builtin get_cmd_path print
assert_out "reserved word" get_cmd_path if
assert_out $REPO_DIR/functions/zapp get_cmd_path zapp
assert_fail get_cmd_path no_such_command

## Aliases: through all of them to the command that runs
# Usage: _al <command> <alias definition>...   Prints the command and the aliases
_al() {
    unalias -m '*'
    builtin alias -- "${@:2}"
    _cmd_unalias $1
    print -r -- "$REPLY|$reply"
}
assert_eq "$(_al old)" "old|" "not an alias"
assert_eq "$(_al a a=old)" "old|a" "an alias of one word"
assert_eq "$(_al a a='old -x')" "old|a" "an alias with an option"
assert_eq "$(_al a a='b -x' b=c c='old -y')" "old|a b c" "an alias of an alias"
assert_eq "$(_al old old='old -x')" "old|old" "an alias with its own name"
assert_eq "$(_al a a=b b=a)" "a|a b" "aliases in a circle"
assert_eq "$(_al a a='X=1 Y="2 3" b' b=old)" "old|a b" "assignments"
assert_eq "$(_al a a='sudo X=1 old' old='mute')" "old|a" "an alias is not expanded after sudo"
assert_eq "$(_al a a='sudo -u root old')" "sudo|a" "sudo with an option"
assert_eq "$(_al a a='old; mute')" "old|a" "two commands"
assert_eq "$(_al a a='~/x')" "$HOME/x|a" "the home directory"
assert_eq "$(_al a a='')" "a|a" "an empty alias"
unfunction _al
assert_eq "$(alias a=old; get_cmd_path a; get_cmd_version a)" "$tmp/bin/old"$'\n1.5' "path and version of an alias of one word"
assert_eq "$(alias a='zapp list'; get_cmd_path a)" $REPO_DIR/functions/zapp "an alias of a function"
assert_eq "$(alias a=$tmp/bin/old; get_cmd_path a; get_cmd_version a)" "$tmp/bin/old"$'\n1.5' "an alias of a path"
assert_eq "$(alias a=no_such_command; get_cmd_path a || print failed)" failed "an alias of a missing command"
# The type is that of the command that runs: a builtin or a function hides a file
print -r -- '#!/bin/sh' > $tmp/bin/which
chmod +x $tmp/bin/which
rehash
assert_out builtin get_cmd_path which
assert_eq "$(old() { : }; get_cmd_version old)" unknown "a function that hides a program"
rm $tmp/bin/which
rehash

## The size and the description
_test_size() { print hi }
assert_ok eval '[[ $(get_func_size _test_size) == <1-> ]]'
assert_ok eval '[[ $(get_cmd_size old) == <1-> ]]'
assert_fail get_func_size no_such_function
assert_ok eval '[[ $(get_cmd_info zapp local) == *[a-z]* ]]'
unfunction _test_size

## The user's commands and functions: like those of zconfig, but marked
() {
    local ZCONFDIR=$tmp/user out
    mkdir -p $ZCONFDIR/{functions,lib}
    print -r -- "# A comment
local -A _fn=([info]=\"Mine with info\" [version]=\"4.5.6\")
local -A opts=() args=()
_fn_init \"\$@\" || return \$REPLY" > $ZCONFDIR/functions/ucmd
    print -r -- "# uplain: only a comment" > $ZCONFDIR/functions/uplain
    print -r -- ": nothing" > $ZCONFDIR/functions/ubare
    print -r -- "# My helper
ulib() { print hi }" > $ZCONFDIR/lib/u.zsh
    fpath+=($ZCONFDIR/functions)
    autoload -Uz ucmd uplain ubare zman
    source $ZCONFDIR/lib/u.zsh
    assert_eq "$(get_cmd_info ucmd local; print $reply)" $'Mine with info\nyours' "info of a user command"
    assert_out 4.5.6 get_cmd_version ucmd
    assert_out "only a comment" get_cmd_info uplain local
    assert_eq "$(get_cmd_info ulib local; print $reply)" $'My helper\nyours' "info of a user function"
    assert_fail get_command_file_info $ZCONFDIR/functions/ubare
    assert_rc 2 get_command_file_info
    out=$(zwhat ucmd)
    assert_ok eval '[[ $out == "Mine with info"*"--help"*"4.5.6"*"is a function in"* ]]'
    # Hidden by a function of lib/: the one that runs is described
    print -r -- "# Not used" > $ZCONFDIR/functions/format_size
    assert_eq "$(get_cmd_info format_size local; print $reply[1])" "$(ZCONFDIR=; get_cmd_info format_size local; print $reply[1])" "a hidden command"
    assert_fail eval '[[ $(zwhat format_size) == *"Not used"* ]]'
    rm $ZCONFDIR/functions/format_size
    # Its version is not that of zconfig
    ucmd --help >/dev/null
    assert_eq "$(ucmd --version)" "ucmd 4.5.6" "--version of a user command"
    assert_ok eval '[[ $(zwhat --version) == *"(zconfig "* ]]'
    assert_fail eval '[[ $(ucmd --help) == *"Part of"* ]]'

    # zman
    print -r -- "# Hidden" > $ZCONFDIR/functions/zapp
    out=$(ZDOTDIR=$REPO_DIR ZSH_FUNCS_DIR=$REPO_DIR/functions; zman -y)
    assert_ok eval '[[ $out == *ucmd*"functions (yours)"*"Mine with info"* && $out == *ulib*"u.zsh (yours)"*"My helper"* ]]'
    assert_ok eval '[[ $out == *zapp*"functions (yours, hidden)"* && $out == *"Total: 5 functions" ]]'
    out=$(ZDOTDIR=$REPO_DIR; zman -g ucmd)
    assert_ok eval '[[ $out == *"functions (yours) (1)"*ucmd* ]]'
    fpath=(${fpath:#$ZCONFDIR/functions})
    unfunction ucmd uplain ubare ulib
}

## The manual page, and the description from tldr, Homebrew and apt, in this order
print x > $tmp/share/man/man1/tool.1
print -r -- '#!/bin/sh
test "$2" = tool && printf "%s\n" "$MAN_PAGE"' > $tmp/bin/man
print -r -- '#!/bin/sh
test "$1" = tool && printf "\n  tool\n\n  From tldr.\n"' > $tmp/bin/tldr
print -r -- '#!/bin/sh
printf "==> tool: stable 3.2.1\nFrom brew\n"' > $tmp/bin/brew
print -r -- '#!/bin/sh
printf "Package: tool\nDescription: from apt\n"' > $tmp/bin/apt
chmod +x $tmp/bin/*
rehash
assert_eq "$(export MAN_PAGE=$tmp/share/man/man1/tool.1; get_cmd_manpath tool)" $tmp/share/man/man1/tool.1 "get_cmd_manpath"
assert_fail get_cmd_manpath mute
assert_eq "$(get_cmd_info tool; print $reply)" $'From tldr\ntldr' "get_cmd_info: tldr"
mkdir -p $tmp/brew/Cellar/keg/1.0
print x > $tmp/brew/Cellar/keg/1.0/kegtool
chmod +x $tmp/brew/Cellar/keg/1.0/kegtool
ln -s $tmp/brew/Cellar/keg/1.0/kegtool $tmp/bin/kegtool
# Without a tldr of this system
local -a system_path=($path)
path=($tmp/bin /usr/bin /bin)
print -r -- '#!/bin/sh
exit 1' > $tmp/bin/tldr
chmod +x $tmp/bin/tldr
rehash
assert_eq "$(HOMEBREW_PREFIX=$tmp/brew; get_cmd_info kegtool; print $reply)" $'From brew\nbrew' "get_cmd_info: Homebrew"
assert_eq "$(is_debian_based() { return 0 }; get_cmd_info mute; print $reply)" $'From apt\napt' "get_cmd_info: apt"
assert_out "No description available" get_cmd_info mute
path=($system_path)
rehash

## zver and zwhere print one value, and with --quiet only set REPLY
assert_out 3.2.1 zver tool
assert_out $tmp/libexec/tool zwhere tool
REPLY=""
zver -q tool > $tmp/out
assert_eq "${REPLY}[$(cat $tmp/out)]" "3.2.1[]" "zver --quiet"
assert_fail zwhere no_such_command
assert_rc 2 zver
assert_ok eval '[[ $(zwhat -s tool) == *"tool 3.2.1 is installed in"* ]]'


## zwhat and zwhere show each alias with its definition, then the command
() {
    local ZDOTDIR=$tmp/z ZCONFDIR=$tmp/zuser out r="" g="" y="" b="" p="" c="" w="" x="" d=""
    mkdir -p $ZDOTDIR/{inc,functions} $ZCONFDIR
    print -r -- "# Aliases
alias one='two -l' # First
alias two='mycmd'
alias prog='tool --fast'" > $ZDOTDIR/inc/aliases.zsh
    print -r -- "alias lost='no_such_command'" > $ZCONFDIR/zshrc.zsh
    print -r -- '# mycmd: does it all
# _fn_init' > $ZDOTDIR/functions/mycmd
    fpath=($ZDOTDIR/functions $fpath)
    autoload -Uz mycmd
    alias one='two -l' two=mycmd prog='tool --fast' lost=no_such_command here=print
    out=$(zwhat one)
    assert_eq "${out% \(*}" "one is an alias for 'two -l' in $ZDOTDIR/inc/aliases.zsh:2
two is an alias for 'mycmd' in $ZDOTDIR/inc/aliases.zsh:3
does it all
Use: mycmd --help for usage information.
mycmd is a function in $ZDOTDIR/functions/mycmd" "zwhat: aliases of a function"
    assert_ok eval '[[ $(zwhat prog) == "prog is an alias for "*"tool 3.2.1 is installed in $tmp/libexec/tool ("* ]]'
    assert_out "tool 3.2.1 is installed in $tmp/libexec/tool" zwhat -s prog
    assert_out $tmp/libexec/tool zwhat -p prog
    assert_out 3.2.1 zver prog
    assert_out "here is an alias for 'print'"$'\nprint is a builtin' zwhat here
    assert_out "lost is an alias for 'no_such_command' in $ZCONFDIR/zshrc.zsh:1"$'\nno_such_command not found' zwhat lost
    assert_fail zwhat lost
    assert_out "alias: two -l ($ZDOTDIR/inc/aliases.zsh:2)
alias: mycmd ($ZDOTDIR/inc/aliases.zsh:3)
$ZDOTDIR/functions/mycmd" zwhere one
    assert_out $'alias: print\nbuiltin' zwhere here
    assert_fail zwhere lost
    zwhere -q prog > $tmp/out
    assert_eq "${REPLY}[$(cat $tmp/out)]" "$tmp/libexec/tool[]" "zwhere --quiet"
    assert_eq "$reply[4]" "$ZDOTDIR/inc/aliases.zsh:4" "reply has the definition of the alias"
    unalias one two prog lost here
    unfunction mycmd
}

rm -rf -- $tmp
