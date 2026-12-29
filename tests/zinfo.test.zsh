# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for functions/zinfo: the summary, every section, the options that choose
# them, --raw and its privacy. Runs with a throw-away HOME.

setopt extendedglob

local sandbox=$(mktemp -d)
fpath=($REPO_DIR/functions $fpath)
autoload -Uz zinfo zconfig sysinfo logininfo
ZDOTDIR=$REPO_DIR ZSH_FUNCS_DIR=$REPO_DIR/functions ZSH_LIB_DIR=${functions_source[printe]:h}
typeset -gA ZFILES ZFILES_TIME ZFILES_START
# Exported by the shell of whoever runs the tests, with plugins of their own
unset ZSH_PLUGINS_DATA_DIR

# Usage: _zc_reset [<ZCONFDIR>]
# A new empty HOME, and $ZCONFDIR in it unless another one is given
_zc_reset() {
    rm -rf $sandbox/home
    mkdir -p $sandbox/home/.config
    HOME=$sandbox/home ZCONFDIR=${1:-$sandbox/home/.config/zconfig}
}

# Usage: _has <text> <substring>...
# Succeeds when the text contains every substring, taken literally
_has() {
    local text=$1 part
    shift
    for part; do
        [[ $text == *"$part"* ]] || return 1
    done
}

# Usage: _zi_sections <output>
# Prints the section titles of the output without colors: the lines after an
# empty line, or the first one, that are not indented
_zi_sections() {
    local -a out=("${(@f)${1//$'\e'\[[0-9;]#m/}}") titles=()
    integer i
    for (( i = 1; i <= ${#out}; i++ )); do
        [[ -n ${out[i]} && ${out[i]} != [[:space:]]* ]] || continue
        (( i == 1 )) || [[ -z ${out[i-1]} ]] && titles+=("${out[i]}")
    done
    print -r -- "${(j:|:)titles}"
}

## A branch without upstream in a repository that never fetched: no time to show
if (( ${+commands[git]} )); then
    _zc_reset
    git init -q $sandbox/fresh
    git -C $sandbox/fresh -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
    assert_ok _has "$(ZDOTDIR=$sandbox/fresh zinfo -rz 2>&1)" "update: unknown (no upstream branch), never fetched"
fi

# zinfo shows the summary of sysinfo and logininfo only on a terminal:
# _zi_tty runs it in a pseudo-terminal
zmodload zsh/zpty
print -r -- "source ${(q)REPO_DIR}/tests/run.zsh --lib-only
fpath=(${(q)REPO_DIR}/functions \$fpath)
autoload -Uz zinfo sysinfo logininfo
typeset -gA ZFILES ZFILES_TIME ZFILES_START
zinfo \"\$@\"
print -r -- \"rc=\$status\"" > $sandbox/run-zinfo

# Usage: _zi_tty <args>
# Runs zinfo on a terminal and prints its output without colors or carriage
# returns, then its status
_zi_tty() {
    local out="" chunk
    integer i
    zpty zi "HOME=${(q)HOME} ZCONFDIR=${(q)ZCONFDIR} zsh -f ${(q)sandbox}/run-zinfo ${(j: :)${(q)@}}"
    for (( i = 0; i < 200; i++ )); do
        while zpty -rt zi chunk 2>/dev/null; do
            out+=$chunk
        done
        [[ $out == *rc=<->* ]] && break
        zselect -t 5
    done
    zpty -d zi
    out=${out//$'\r'/}
    print -r -- "${out//$'\e'\[[0-9;]#m/}"
}

local out line
local -a lines

## -r and -f: only the data of zconfig, as plain text when not on a terminal
_zc_reset
mkdir -p $ZCONFDIR/lib
print -r -- "# mine" > $ZCONFDIR/zshrc.zsh
out=$(SECRET_TOKEN=s3cr3t ZSH_LOAD_KEYS=1 ZSH_LOAD_ALIASES=0 ICO_INFO=$'\e[0;36mi\e[0m' \
      r=$'\e[0;31m' g=$'\e[0;32m' y=$'\e[0;33m' c=$'\e[0;36m' x=$'\e[0m' zinfo -r 2>&1)
assert_eq "$status" 0 "zinfo -r succeeds"
lines=(${(M)${(f)out}:#\[*\]})
assert_eq "${(j: :)lines}" "[zconfig] [system] [locale] [dirs] [environment] [settings] [user] [plugins] [options] [modules]" "zinfo -r sections"
assert_fail _has "$out" $'\e'
assert_fail _has "$out" SECRET_TOKEN
assert_fail _has "$out" s3cr3t
assert_fail _has "$out" "Logged in as" "This is "
assert_ok _has "$out" $'\nversion: ' $'\nupdate: ' $'\nzsh: ' $'\nLANG: ' "ZCONFDIR: ~/.config/zconfig"$'\n'
assert_ok _has "$out" $'\nZSH_LOAD_KEYS: 1\n' $'\nZSH_LOAD_ALIASES: 0 (default: 1)\n'
assert_ok _has "$out" $'\nzshrc.zsh: ' $'\nlib/: empty\n' $'\nfunctions/: not created\n'
lines=(${(f)${${out#*\[settings\]$'\n'}%%$'\n\n'*}})
get_zconfig_settings >/dev/null
assert_eq "${(j: :)${lines%%:*}}" "${(j: :)${reply%%|*}}" "zinfo -r lists every setting"
# Numbers are formatted with LC_NUMERIC=C, but the locale section shows the user's value
out=$(LANG=en_US.UTF-8 LC_NUMERIC=pl_PL.UTF-8 zinfo -r 2>&1)
assert_ok _has "$out" $'\nLC_NUMERIC: pl_PL.UTF-8\n'
out=$(LANG=en_US.UTF-8 LC_NUMERIC= zinfo -r 2>&1)
assert_fail _has "$out" $'\nLC_NUMERIC: '
out=$(LANG=en_US.UTF-8 LC_ALL=de_DE.UTF-8 zinfo -r 2>&1)
assert_ok _has "$out" $'\nLC_ALL: de_DE.UTF-8\n'
# ZSH_LOCALE is a setting, shown in that section only
lines=(${(M)${(f)${${out#*\[locale\]$'\n'}%%$'\n\n'*}}:#ZSH_LOCALE*})
assert_eq "${#lines}" "0" "ZSH_LOCALE is not in the locale section"
assert_ok _has "${${out#*\[settings\]}%%$'\n\n'*}" $'\nZSH_LOCALE: '
out=$(ZSH_LOCALE=en_US.UTF-8 ZSH_TIMEZONE= zinfo -r 2>&1)
assert_ok _has "$out" $'\nZSH_LOCALE: en_US.UTF-8\n' $'\nZSH_TIMEZONE: empty\n'
out=$(ZSH_TIMEZONE=Asia/Tokyo zinfo -r 2>&1)
assert_ok _has "$out" $'\nZSH_TIMEZONE: Asia/Tokyo (default: empty)\n'

## The timezone is that of the system, not of TZ; unknown when it cannot be told
_SYSTEM_ROOT=$sandbox/root
mkdir -p $_SYSTEM_ROOT/etc
out=$(TZ=Asia/Tokyo zinfo -rs 2>&1)
assert_ok _has "$out" $'\ntimezone: unknown\n'
ln -s /usr/share/zoneinfo/Europe/Warsaw $_SYSTEM_ROOT/etc/localtime
out=$(TZ=Asia/Tokyo zinfo -rs 2>&1)
assert_ok _has "$out" $'\ntimezone: Europe/Warsaw\n'
ln -sf /var/db/timezone/zoneinfo/America/Argentina/Ushuaia $_SYSTEM_ROOT/etc/localtime
out=$(zinfo -rs 2>&1)
assert_ok _has "$out" $'\ntimezone: America/Argentina/Ushuaia\n'
# A copy instead of a link: Debian has the name in another file
ln -sf ../etc/other $_SYSTEM_ROOT/etc/localtime
out=$(zinfo -rs 2>&1)
assert_ok _has "$out" $'\ntimezone: unknown\n'
mkdir -p $sandbox/root2/etc
_SYSTEM_ROOT=$sandbox/root2
print x > $_SYSTEM_ROOT/etc/localtime
print Etc/UTC > $_SYSTEM_ROOT/etc/timezone
out=$(zinfo -rs 2>&1)
assert_ok _has "$out" $'\ntimezone: Etc/UTC\n'
_SYSTEM_ROOT=""
# On a terminal, LC_* with one value take a line, with the others as exceptions;
# --raw keeps one line each
local -a lc_env=(LANG=en_US.UTF-8 LC_ALL= LC_CTYPE=pl_PL.UTF-8 LC_NUMERIC=pl_PL.UTF-8 LC_TIME=pl_PL.UTF-8
                 LC_COLLATE=C LC_MONETARY= LC_MESSAGES= LC_PAPER= LC_NAME= LC_ADDRESS=
                 LC_TELEPHONE= LC_MEASUREMENT= LC_IDENTIFICATION=)
out=$(export $lc_env; zinfo -f 2>&1)
lines=(${${(M)${(f)out}:#  LC_*}:#  LC_ALL *})
assert_eq "${(j:|:)${(@)lines//  ##/ }}" " LC_* pl_PL.UTF-8 (except LC_COLLATE, LC_MONETARY, LC_MESSAGES, LC_PAPER, LC_NAME, LC_ADDRESS, LC_TELEPHONE, LC_MEASUREMENT, LC_IDENTIFICATION)| LC_COLLATE C" "info: shared LC_* values on one line"
out=$(export $lc_env; zinfo -r 2>&1)
lines=(${(M)${(f)out}:#LC_*})
assert_eq "${(j:|:)lines}" "LC_ALL: unset|LC_CTYPE: pl_PL.UTF-8|LC_NUMERIC: pl_PL.UTF-8|LC_TIME: pl_PL.UTF-8|LC_COLLATE: C" "zinfo -r: one line per LC_*"
# --raw names no user, host or IP address, wherever they could come from
local real_host=${HOST%%.*}
local -a ips=(${(f)"$(get_local_ip 2>/dev/null)"})
mkdir -p $sandbox/zcuserq/.config
out=$(HOME=$sandbox/zcuserq USER=zcuserq LOGNAME=zcuserq HOST=zchostq.example.org \
      SSH_CONNECTION="203.0.113.7 51234 198.51.100.9 22" path=($sandbox/zcuserq/bin $path) \
      ZCONFDIR=$sandbox/zcuserq/.config/zconfig zinfo -r 2>&1)
assert_ok _has "$out" $'\n[environment]\n' $'\npath:\n  ~/bin (missing)\n'
assert_fail _has "$out" zcuserq
assert_fail _has "$out" zchostq
(( ${#real_host} >= 6 )) && assert_fail _has "$out" $real_host
for line in $ips; do
    [[ -n $line ]] && assert_fail _has "$out" $line
done
lines=(${(M)${(f)out}:#*[0-9]##.[0-9]##.[0-9]##.[0-9]##*})
assert_eq "${(j:|:)lines}" "" "zinfo -r: no IPv4 address"
out=$(unset ZSH_SYS_INFO; zinfo -r 2>&1)
assert_ok _has "$out" $'\nZSH_SYS_INFO: unset (default: 0)\n'
# environment: path and fpath one per line, with marks; ssh only as yes or no
mkdir -p $HOME/bin
out=$(path=($path $HOME/bin $HOME/nowhere /bin $HOME/bin) fpath=($fpath $HOME/bin)
      SSH_CONNECTION="203.0.113.7 51234 198.51.100.9 22" SSH_CLIENT="203.0.113.7 51234 22" \
      HOMEBREW_PREFIX= TMPDIR=$HOME/tmp zinfo -r 2>&1)
assert_ok _has "$out" $'\n[environment]\npath:\n  ' $'\n  ~/bin\n' $'\n  ~/bin (duplicate)\n' \
    $'\n  /bin (duplicate)\n' $'\nfpath:\n  ' $'\nssh: yes\n' $'\ntmux: ' $'\nSHLVL: ' \
    $'\nTMPDIR: ~/tmp\n' $'\numask: ' $'\nHOMEBREW_PREFIX: unset\n'
lines=(${(M)${(f)out}:#  *nowhere*})
assert_eq "$lines" "  ~/nowhere (missing)" "a missing directory in path is marked"
# TMPDIR does not exist here: the options are read all the same
assert_ok _has "$out" $'\noptions: ' "extendedglob"
assert_fail _has "$out" mktemp
assert_fail _has "$out" 203.0.113.7
assert_fail _has "$out" 198.51.100.9
assert_fail _has "$out" 51234
assert_fail _has "$out" "$HOME"
assert_fail _has "$out" "${HOME:A}"
out=$(HOMEBREW_PREFIX=/opt/brew zinfo -r 2>&1)
lines=(${(M)${(f)out}:#HOMEBREW_PREFIX: *})
assert_eq "$lines" "HOMEBREW_PREFIX: /opt/brew" "HOMEBREW_PREFIX only once, in system"
# A run of three or more directories in one parent takes one line on a terminal;
# --raw, and marked or other directories, keep their own lines
mkdir -p $HOME/fn/{a,b,c,d} $HOME/two/{x,y}
local -a fn_dirs=($HOME/fn/a $HOME/fn/b $HOME/fn/c $HOME/fn/d $HOME/two/x $HOME/two/y
                  $HOME/fn/vendor $HOME/fn/a)
# (zconfig itself must stay loadable: functions/ comes first)
out=$(fpath=($REPO_DIR/functions $fn_dirs); zinfo -f 2>&1)
# The indent follows the longest key of the section, which differs by system
lines=(${${(f)out}##[[:space:]]##})
for line in "~/fn/* (4 dirs)" "~/two/x" "~/two/y" "~/fn/vendor (missing)" "~/fn/a (duplicate)"; do
    assert_eq "$(( ${lines[(Ie)$line]} > 0 ))" "1" "fpath on a terminal: $line"
done
# Debian: a tree with subdirectories takes one line, from the first of them
# (vendor-completions, a neighbor in the parent above, stays apart)
local deb=$HOME/usr/share/zsh
local -a deb_sub=(Calendar Chpwd Completion/Base Completion/Unix Completion/Zsh Misc
                  VCS_Info VCS_Info/Backends Zftp Zle)
mkdir -p $deb/vendor-completions $deb/functions/$^deb_sub
out=$(fpath=($REPO_DIR/functions $deb/vendor-functions $deb/vendor-completions $deb/functions/$^deb_sub)
      zinfo -f 2>&1)
lines=(${${(f)out}##[[:space:]]##})
for line in "~/usr/share/zsh/vendor-functions (missing)" "~/usr/share/zsh/vendor-completions" \
            "~/usr/share/zsh/functions/** (10 dirs)"; do
    assert_eq "$(( ${lines[(Ie)$line]} > 0 ))" "1" "fpath on Debian: $line"
done
local -a tree=(${(M)lines:#*/functions/*})
assert_eq "${(j:|:)tree}" "~/usr/share/zsh/functions/** (10 dirs)" "fpath on Debian: the tree takes one line"
# path is never folded: its order matters most
out=$(path=($path $HOME/fn/a $HOME/fn/b $HOME/fn/c); zinfo -f 2>&1)
lines=(${${(f)out}##[[:space:]]##})
assert_eq "$(( ${lines[(Ie)~/fn/a]} && ${lines[(Ie)~/fn/c]} ))" "1" "path keeps every directory"
out=$(fpath=($REPO_DIR/functions $fn_dirs); zinfo -r 2>&1)
assert_ok _has "$out" $'/functions\n  ~/fn/a\n  ~/fn/b\n  ~/fn/c\n  ~/fn/d\n  ~/two/x\n'
assert_fail _has "$out" "dirs)"
# arch: the same name as sysinfo
get_cpu_arch >/dev/null
assert_ok _has "$(zinfo -r 2>&1)" $'\narch: '"$REPLY"$'\n'

# No full home path in any mode, e.g. for a value with a path in the middle
out=$(path=($HOME/bin $path) zinfo -f 2>&1; path=($HOME/bin $path) zinfo -r 2>&1)
assert_fail _has "$out" "$HOME"
assert_fail _has "$out" "${HOME:A}"
assert_ok _has "$out" "~/bin"

# options: those of the calling shell, never the local ones of a function
out=$(setopt globdots; zinfo -r 2>&1)
assert_ok _has "$out" $'\noptions: ' $'\nmodules: ' " globdots" "extendedglob" " zsh/parameter"
lines=(${=${${(M)${(f)out}:#options: *}#options: }})
assert_eq "${lines}" "${(o)lines}" "options are sorted"
lines=(${=${${(M)${(f)out}:#modules: *}#modules: }})
assert_eq "${lines}" "${(o)lines}" "modules are sorted"
out=$(zinfo -r 2>&1; print -r -- "loaded: ${(j: :)${(@o)${(@k)modules[(R)loaded]}}}")
lines=(${(M)${(f)out}:#(modules|loaded): *})
assert_eq "${lines[1]#*: }" "${lines[2]#*: }" "modules: the loaded ones only"
_zc_localopt() { setopt localoptions globstarshort; }
out=$(_zc_localopt; zinfo -r 2>&1)
assert_fail _has "$out" "globstarshort"
_zc_localopt() { setopt localoptions globstarshort; zinfo -r }
out=$(_zc_localopt 2>&1)
assert_ok _has "$out" " globstarshort"
unfunction _zc_localopt
# A local option set in zinfo itself, after _fn_init, is not listed
mkdir -p $sandbox/localopt
lines=("${(@f)$(cat $REPO_DIR/functions/zinfo)}")
integer at=${lines[(i)_fn_init *]}
assert_eq "${lines[at]%% *}" "_fn_init" "test copy: _fn_init found"
lines[at]+=$'\nsetopt localoptions globstarshort'
print -rl -- $lines > $sandbox/localopt/zinfo
out=$(unfunction zinfo; fpath=($sandbox/localopt $fpath); autoload -Uz zinfo; zinfo -r 2>&1)
assert_ok _has "$out" $'\noptions: ' " extendedglob"
assert_fail _has "$out" "globstarshort"
# Without --raw, but redirected: no colors, and no icon of printi either
out=$(ICO_INFO=$'\e[0;36mi\e[0m' r=$'\e[0;31m' g=$'\e[0;32m' y=$'\e[0;33m' c=$'\e[0;36m' x=$'\e[0m' zinfo -f 2>&1)
assert_eq "$status" 0 "zinfo -f succeeds"
assert_fail _has "$out" $'\e'
assert_ok _has "$out" $'\nSystem\n' $'\nUser configuration\n' "  version  " "run zupdate -c."
assert_fail _has "$out" "Logged in as" "This is "
# On a terminal, -f starts with the summary of sysinfo and logininfo
out=$(_zi_tty -f)
assert_ok _has "$out" "This is " "Logged in as " $'\n\nzconfig\n' "rc=0"
assert_eq "${${(f)out}[1]%% *}" "This" "zinfo -f starts with sysinfo"
# A linked $ZCONFDIR shows its target
mkdir -p $sandbox/home/real
mv $ZCONFDIR/zshrc.zsh $sandbox/home/real/
rm -rf $ZCONFDIR
ln -s $sandbox/home/real $ZCONFDIR
out=$(zinfo -r 2>&1)
assert_ok _has "$out" $'\nZCONFDIR: ~/.config/zconfig -> ~/real\n'
rm -f $ZCONFDIR
out=$(zinfo -r 2>&1)
assert_ok _has "$out" $'\nZCONFDIR: ~/.config/zconfig (not created)\n' "not created (zconfig init creates it)"
# DOTSDIR: a directory, a link with its target, and nothing there
DOTSDIR=$sandbox/home/.dotfiles
out=$(zinfo -r 2>&1)
assert_ok _has "$out" $'\nDOTSDIR: ~/.dotfiles (missing)\n'
mkdir $DOTSDIR
out=$(zinfo -r 2>&1)
assert_ok _has "$out" $'\nDOTSDIR: ~/.dotfiles\n'
rmdir $DOTSDIR
ln -s $sandbox/home/real $DOTSDIR
out=$(zinfo -r 2>&1)
assert_ok _has "$out" $'\nDOTSDIR: ~/.dotfiles -> ~/real\n'
rm $DOTSDIR
ln -s $sandbox/home/gone $DOTSDIR
out=$(zinfo -r 2>&1)
assert_ok _has "$out" $'\nDOTSDIR: ~/.dotfiles -> ~/gone (missing)\n'
rm $DOTSDIR
out=$(zinfo extra 2>&1)
assert_eq "$status" 2 "zinfo takes no arguments"

## Without options: the zconfig section and a line each for the user and the plugins
_zc_reset
mkdir -p $ZCONFDIR/lib
print -r -- "# mine" > $ZCONFDIR/zshrc.zsh
out=$(zinfo 2>&1)
assert_eq "$status" 0 "zinfo succeeds"
assert_eq "$(_zi_sections "$out")" "zconfig|zinfo -f for everything, zcheck for health." "zinfo: only the zconfig section, then the hint"
lines=(${${(M)${(f)out}:#  [a-z]*}##  })
assert_eq "${(j: :)${(@)lines%% *}}" "version date commit branch update check startup user plugins" "zinfo: the rows of the summary"
# Not tracked here, so not loaded: named, as plugins not loaded are
assert_ok _has "$out" "  user     0 files and 0 directories loaded, not loaded: zshrc.zsh"$'\n'
assert_ok _has "$out" "  plugins  none"$'\n'
assert_fail _has "$out" "System" "Locale" "LANG"
out=$(ZFILES[$ZCONFDIR/zshrc.zsh]=1; zinfo 2>&1)
assert_ok _has "$out" "  user     1 file and 0 directories loaded"$'\n'
out=$(ZCONFDIR=$sandbox/none zinfo 2>&1)
assert_ok _has "$out" "  user     not created (zconfig init creates it)"$'\n'
# Plugins: how many loaded, and the names of those that are not
mkdir -p $sandbox/plugins/{alpha,beta}
out=$(ZSH_PLUGINS_DATA_DIR=$sandbox/plugins; typeset -gA ZPLUGINS_LOADED=(alpha x solo y); zinfo 2>&1)
assert_ok _has "$out" "  plugins  2 loaded, not loaded: beta"$'\n'
out=$(ZSH_PLUGINS_DATA_DIR=$sandbox/plugins; typeset -gA ZPLUGINS_LOADED=(alpha x beta y); zinfo 2>&1)
assert_ok _has "$out" "  plugins  2 loaded"$'\n'
# Versions are read only for the section that shows them
get_git_version() {
    print -r -- ${1:t} >> $sandbox/versions
    REPLY=v1
    [[ ${1:t} != beta ]]
}
: > $sandbox/versions
out=$(ZSH_PLUGINS_DATA_DIR=$sandbox/plugins; typeset -gA ZPLUGINS_LOADED=(alpha x solo y); zinfo 2>&1)
lines=(${(M)${(f)"$(cat $sandbox/versions)"}:#(alpha|beta|solo)})
assert_eq "${lines[*]}" "" "zinfo: no versions of plugins in the summary"
out=$(ZSH_PLUGINS_DATA_DIR=$sandbox/plugins; typeset -gA ZPLUGINS_LOADED=(alpha x solo y); zinfo -rp 2>&1)
assert_eq "$out" $'[plugins]\nalpha: v1, loaded\nbeta: no version, not loaded\nsolo: file, loaded' "zinfo -rp: versions of plugins"
source $REPO_DIR/lib/git.zsh
# On a terminal, it starts with sysinfo and logininfo
out=$(_zi_tty)
assert_eq "${${(f)out}[1]%% *}" "This" "zinfo starts with sysinfo"
assert_ok _has "$out" $'\n\nzconfig\n' "for everything" "rc=0"

## -f: every section, with the hint about zupdate -c
out=$(zinfo -f 2>&1)
assert_eq "$(_zi_sections "$out")" "zconfig|System|Locale|Directories|Environment|Settings|User configuration|Plugins|Options|Modules|For the current update state, run zupdate -c." "zinfo -f: every section"
assert_fail _has "$out" "  user     "

## Section options: only those chosen, always in the order of the sections
local -A sec_titles=(z zconfig s System l Locale d Directories e Environment c Settings
                     u "User configuration" p Plugins o Options m Modules)
local opt
for opt in z s l d e c u p o m; do
    out=$(zinfo -$opt 2>&1)
    assert_eq "$status:$(_zi_sections "$out")" "0:${sec_titles[$opt]}" "zinfo -$opt: only its section"
done
for opt in zconfig system locale dirs env config user plugins options modules; do
    out=$(zinfo --$opt 2>&1)
    assert_eq "$(( $(_zi_sections "$out" | wc -l) ))" "1" "zinfo --$opt: one section"
done
out=$(zinfo -m -e -z 2>&1)
assert_eq "$(_zi_sections "$out")" "zconfig|Environment|Modules" "zinfo -m -e -z: in the order of the sections"
out=$(zinfo -pls 2>&1)
assert_eq "$(_zi_sections "$out")" "System|Locale|Plugins" "zinfo -pls: options combined"
# No summary of sysinfo and logininfo on a terminal, and no hint
out=$(_zi_tty -z)
assert_eq "${${(f)out}[1]}" "zconfig" "zinfo -z on a terminal starts with its section"
assert_fail _has "$out" "This is " "zupdate -c" "for everything"
# -z alone has no summary rows
out=$(zinfo -z 2>&1)
assert_fail _has "$out" "  user  " "  plugins  "
# Environment alone says HOMEBREW_PREFIX, which System otherwise has
out=$(HOMEBREW_PREFIX=/opt/brew zinfo -e 2>&1)
assert_ok _has "${out//  ##/ }" " HOMEBREW_PREFIX /opt/brew"

## A section chosen by name is shown whole: every LC_* and every fpath directory
out=$(export $lc_env; zinfo -l 2>&1)
lines=(${(M)${(f)out}:#  LC_*})
assert_eq "${#${(M)lines:#  LC_\* *}}" "0" "zinfo -l: no LC_* line"
assert_ok _has "${out//  ##/ }"$'\n' $'\n LC_CTYPE pl_PL.UTF-8\n' $'\n LC_COLLATE C\n'
mkdir -p $HOME/fn/{a,b,c,d}
out=$(fpath=($REPO_DIR/functions $HOME/fn/{a,b,c,d}); zinfo -e 2>&1)
assert_fail _has "$out" "dirs)"
lines=(${${(f)out}##[[:space:]]##})
assert_eq "$(( ${lines[(Ie)~/fn/a]} && ${lines[(Ie)~/fn/d]} ))" "1" "zinfo -e: every fpath directory"

## -r with sections: only those, as plain lines; -f with a section is an error
out=$(zinfo -r -l -z 2>&1)
lines=(${(M)${(f)out}:#\[*\]})
assert_eq "${(j: :)lines}" "[zconfig] [locale]" "zinfo -rlz: only the chosen sections"
assert_fail _has "$out" $'\e' "LC_* " "For the current" "for everything"
out=$(export $lc_env; zinfo -rl 2>&1)
assert_ok _has "$out" $'\nLC_CTYPE: pl_PL.UTF-8\n'
out=$(HOME=$sandbox/zcuserq USER=zcuserq HOST=zchostq.example.org SSH_CONNECTION="203.0.113.7 51234 198.51.100.9 22" \
      zinfo -rse 2>&1)
assert_fail _has "$out" zcuserq zchostq 203.0.113.7
out=$(zinfo -f -s 2>&1)
assert_eq "$status" 2 "zinfo -f with a section is a usage error"
assert_ok _has "$out" "--full shows every section"
out=$(zinfo -rf 2>&1)
assert_eq "$status" 0 "zinfo -rf: every section, as plain lines"
lines=(${(M)${(f)out}:#\[*\]})
assert_eq "${#lines}" "10" "zinfo -rf: ten sections"

rm -rf $sandbox
