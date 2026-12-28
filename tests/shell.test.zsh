# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for lib/shell.zsh, except reload_zconfig (reload.test.zsh) and
# get_startup_time (zfiles.test.zsh)

local tmp=$(mktemp -d)

## terminal_program: TERM_PROGRAM first, then what kitty, iTerm2 over ssh and others leave
_tp() { env -u TERM_PROGRAM -u TERM_PROGRAM_VERSION -u LC_TERMINAL -u LC_TERMINAL_VERSION \
            -u KITTY_WINDOW_ID -u ALACRITTY_WINDOW_ID -u WT_SESSION TERM=dumb "$@" \
            zsh -fc "source ${(q)REPO_DIR}/tests/run.zsh --lib-only; terminal_program; print rc=\$status" }
assert_eq "$(_tp TERM_PROGRAM=iTerm.app TERM_PROGRAM_VERSION=3.5 KITTY_WINDOW_ID=1)" $'iTerm.app 3.5\nrc=0' "terminal_program: TERM_PROGRAM wins"
assert_eq "$(_tp LC_TERMINAL=iTerm2)" $'iTerm2\nrc=0' "terminal_program: LC_TERMINAL over ssh"
assert_eq "$(_tp TERM=xterm-kitty)" $'kitty\nrc=0' "terminal_program: kitty from TERM"
assert_eq "$(_tp KITTY_WINDOW_ID=3)" $'kitty\nrc=0' "terminal_program: kitty from KITTY_WINDOW_ID"
assert_eq "$(_tp)" $'unknown\nrc=1' "terminal_program: unknown"
assert_rc 2 terminal_program extra
unfunction _tp

## get_shell_options: as setopt lists them, sorted, read in this shell
assert_eq "$(zsh -fc "source ${(q)REPO_DIR}/tests/run.zsh --lib-only; setopt globdots noclobber; unsetopt nomatch
    get_shell_options >/dev/null; print -r -- \${(j: :)\${(M)reply:#(globdots|noclobber|nonomatch|nomatch)}}
    [[ \${(j: :)reply} == \${(j: :)\${(o)reply}} ]] && print sorted")" $'globdots noclobber nonomatch\nsorted' "get_shell_options: changed options, sorted"
assert_rc 2 get_shell_options extra
# The temporary file is under TMPPREFIX, so a missing TMPDIR does not matter,
# and none is left behind
mkdir -p $tmp/tmpprefix
out=$(TMPDIR=$tmp/nowhere TMPPREFIX=$tmp/tmpprefix/zsh zsh -fc "source ${(q)REPO_DIR}/tests/run.zsh --lib-only
    setopt globdots; get_shell_options; print rc=\$status; print -l -- \${(o)\${(f)\"\$(setopt)\"}}" 2>&1)
lines=("${(@f)out}")
integer at=${lines[(i)rc=*]}
assert_eq "${lines[at]}" "rc=0" "get_shell_options without TMPDIR succeeds"
assert_eq "${(j: :)lines[1,at-1]}" "${(j: :)lines[at+1,-1]}" "get_shell_options: full list without TMPDIR"
assert_eq "${lines[(r)globdots]}" "globdots" "get_shell_options: globdots listed"
assert_eq "$(print -l $tmp/tmpprefix/*(DN))" "" "get_shell_options leaves no temporary file"

## Startup files in the home directory are never read; each has a user file
local orphan_home=$(mktemp -d)
assert_eq "$(HOME=$orphan_home ZDOTDIR=$REPO_DIR get_orphaned_startup_files; print $status)" "1" "no orphaned startup files"
touch $orphan_home/.zshrc $orphan_home/.zprofile $orphan_home/.zshenv
assert_eq "$(HOME=$orphan_home ZDOTDIR=$REPO_DIR get_orphaned_startup_files)" \
    "$orphan_home/.zprofile"$'\n'"$orphan_home/.zshrc" "orphaned startup files (~/.zshenv is the entry point)"
assert_eq "$(HOME=$orphan_home ZDOTDIR=$orphan_home get_orphaned_startup_files; print $status)" "1" "ZDOTDIR=\$HOME has no orphans"
rm -rf $orphan_home
assert_eq "$(ZCONFDIR=/u get_user_startup_file ~/.zprofile)" "/u/zshenv.zsh" "user file for .zprofile"
assert_eq "$(ZCONFDIR=/u get_user_startup_file .zshrc)" "/u/zshrc.zsh" "user file for .zshrc"
assert_rc 1 get_user_startup_file .bashrc

## The shell and its state
# Usage: _in_shell <options of zsh> <code>   A new shell with lib/
_in_shell() { zsh ${=1} "source ${(q)REPO_DIR}/tests/run.zsh --lib-only; $2" 2>/dev/null }
assert_out $ZSH_VERSION shell_version
assert_out zsh shell_name
assert_eq "$(SHELL=/bin/any shell_path)" /bin/any "shell_path"
assert_ok eval '[[ $(shell_level) == <1-> ]]'
assert_eq "$(_in_shell -fc parent_process | wc -l | tr -d ' ')" 1 "parent_process"
assert_eq "$(_in_shell -fc 'is_interactive; print $status')" 1 "is_interactive: no"
assert_eq "$(_in_shell -fic 'is_interactive; print $status')" 0 "is_interactive: yes"
assert_eq "$(_in_shell -fc 'is_login_shell; print $status')" 1 "is_login_shell: no"
assert_eq "$(_in_shell -flc 'is_login_shell; print $status')" 0 "is_login_shell: yes"
assert_eq "$(_in_shell -fc 'is_subshell; print $status; (is_subshell; print $status)')" $'1\n0' "is_subshell"
print is_sourced > $tmp/sourced
assert_eq "$(_in_shell -fc "is_sourced; print \$status; source $tmp/sourced; print \$status")" $'1\n0' "is_sourced"
assert_rc $(( EUID != 0 )) is_root
assert_eq "$(TMUX=x STY=x SSH_TTY=x; is_tmux && is_screen && is_ssh && print yes)" yes "tmux, screen, ssh"
assert_eq "$(unset TMUX STY SSH_TTY SSH_CLIENT SSH_CONNECTION; is_tmux || is_screen || is_ssh || print no)" no "none of them"

## Terminal: documented defaults without one
assert_eq "$(TERM=xterm terminal_type)" xterm "terminal_type"
assert_eq "$(COLUMNS=0 LINES=0; terminal_columns; terminal_lines)" $'80\n24' "size without a terminal"
assert_eq "$(COLUMNS=120 LINES=50; terminal_columns; terminal_lines)" $'120\n50' "size of a terminal"
assert_eq "$(is_color_terminal; print $status)" 1 "is_color_terminal: stdout is not a terminal"

## The default shell: from the system, and changed only to one in /etc/shells
local bin=$tmp/shell-bin
mkdir -p $bin $tmp/root/etc
print -r -- '#!/bin/sh
printf "%s\n" "UserShell: /bin/from-dscl"' > $bin/dscl
print -r -- '#!/bin/sh
printf "%s\n" "$2:x:1:1::/home/$2:/bin/from-getent"' > $bin/getent
print -r -- '#!/bin/sh
printf "%s\n" "chsh $*" >> "$LOG"
test ! -e "$LOG.fail"' > $bin/chsh
print -r -- '#!/bin/sh
printf "%s\n" "new shell $*"' > $bin/zsh
print -rl -- '#!/bin/sh' > $bin/other
chmod +x $bin/*
print -rl -- '# comment' '' /bin/zsh $bin/zsh > $tmp/root/etc/shells
# Usage: _on <OSTYPE> <command>...   With the stubs, and the files in $tmp/root
_on() { ( OSTYPE=$1 _SYSTEM_ROOT=$tmp/root; export LOG=$tmp/log; path=($bin $path); rehash; shift; "$@" ) }
assert_eq "$(USER=me _on darwin27 get_default_shell)" /bin/from-dscl "get_default_shell: macOS"
assert_eq "$(USER=me _on linux-gnu get_default_shell)" /bin/from-getent "get_default_shell: Linux"
assert_eq "$(_on linux-gnu get_available_shells)" "/bin/zsh"$'\n'"$bin/zsh" "get_available_shells"
assert_rc 1 _on linux-gnu set_default_shell $tmp/none
assert_rc 1 _on linux-gnu set_default_shell $bin/other
assert_fail test -e $tmp/log
assert_rc 0 _on linux-gnu set_default_shell $bin/zsh
assert_eq "$(cat $tmp/log)" "chsh -s $bin/zsh" "set_default_shell calls chsh"
: > $tmp/log.fail
assert_rc 1 _on linux-gnu set_default_shell $bin/zsh

## reload_shell: refused while there are jobs, unless forced
assert_eq "$(_on linux-gnu eval 'sleep 5 & reload_shell >/dev/null 2>&1; print $status; kill $!')" 1 "reload_shell with a job"
assert_ok eval '[[ $(_on linux-gnu reload_shell --force) == *"new shell -l" ]]'
unfunction _in_shell _on

rm -rf -- $tmp
