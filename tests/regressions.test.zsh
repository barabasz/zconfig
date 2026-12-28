# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Regression tests for issues found in review (varia, compile, archive,
# hardware, plugins, fn)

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

## clean_dir removes hidden .zwc files (e.g. .zshrc.zwc)
mkdir -p $tmp/zwc
: > $tmp/zwc/.zshrc.zwc
: > $tmp/zwc/a.zsh.zwc
clean_dir $tmp/zwc >/dev/null
local -a left=($tmp/zwc/*(ND))
assert_eq "${#left}" 0 "hidden .zwc removed"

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
assert_eq "$(<$tmp/arch/y/latest/f)" hi "top-level directory symlink is followed"
ln -s $tmp/arch/target/f $tmp/arch/flink
( cd $tmp/arch && compress out2 flink >/dev/null )
mkdir -p $tmp/arch/x && tar -xzf $tmp/arch/out2.tar.gz -C $tmp/arch/x
assert_fail test -L $tmp/arch/x/flink
assert_eq "$(<$tmp/arch/x/flink)" hi "top-level file symlink stores contents"

## _df_fields: mount points and file systems with spaces
mkdir -p $tmp/bin
print -rl -- '#!/bin/sh' 'echo "Filesystem 1024-blocks Used Available Capacity Mounted on"' \
    'echo "/dev/disk4s1 1000 400 600 40% /Volumes/My Disk"' > $tmp/bin/df
chmod +x $tmp/bin/df
path=($tmp/bin $path)
_df_fields /x
assert_eq "${reply[*]}" "1024000 409600 614400" "mount point with spaces"
print -rl -- '#!/bin/sh' 'echo "Filesystem 1024-blocks Used Available Capacity Mounted on"' \
    'echo "map auto home 10 4 6 40% /home"' > $tmp/bin/df
_df_fields /x
assert_eq "${reply[*]}" "10240 4096 6144" "file system name with spaces"
print -rl -- '#!/bin/sh' 'echo "Filesystem 1024-blocks Used Available Capacity Mounted on"' \
    'echo "/dev/disk5 1000 400 600 40% /Volumes/Backup 100%"' > $tmp/bin/df
_df_fields /x
assert_eq "${reply[*]}" "1024000 409600 614400" "percent sign inside mount point"
print -rl -- '#!/bin/sh' 'echo "Filesystem 1024-blocks Used Available Capacity Mounted on"' \
    'echo "devfs 0 0 0 - /dev"' > $tmp/bin/df
_df_fields /x
assert_eq "${reply[*]}" "0 0 0" "capacity reported as -"
print -rl -- '#!/bin/sh' 'echo "Filesystem 1024-blocks Used Available Capacity Mounted on"' \
    'echo "/dev/sda1 100 105 -5 105% /"' > $tmp/bin/df
_df_fields /x
assert_eq "${reply[*]}" "102400 107520 -5120" "negative available blocks"
path=(${path:#$tmp/bin})

## reinstall_plugin keeps a pinned tag
if (( ${+commands[git]} )); then
    local repo=$tmp/plugrepo
    git init -q $repo
    print 'V=1' > $repo/p.plugin.zsh
    git -C $repo add . && git -C $repo -c user.email=t@t -c user.name=t commit -qm one && git -C $repo tag v1
    print 'V=2' > $repo/p.plugin.zsh
    git -C $repo -c user.email=t@t -c user.name=t commit -qam two
    # Clones go to the data directory, which install_plugin creates
    local saved_wrappers=${ZSH_PLUGINS_DIR-} saved_data=${ZSH_PLUGINS_DATA_DIR-}
    typeset -g ZSH_PLUGINS_DIR=$tmp/wrappers ZSH_PLUGINS_DATA_DIR=$tmp/data/plugins
    install_plugin -b v1 demo file://$repo >/dev/null 2>&1
    reinstall_plugin demo >/dev/null 2>&1
    assert_eq "$(git -C $ZSH_PLUGINS_DATA_DIR/demo describe --tags --exact-match HEAD 2>/dev/null)" v1 "tag kept after reinstall"
    reinstall_plugin demo >/dev/null 2>&1
    install_plugin demo2 file://$repo >/dev/null 2>&1
    reinstall_plugin demo2 >/dev/null 2>&1
    assert_eq "$(cat $ZSH_PLUGINS_DATA_DIR/demo2/p.plugin.zsh)" "V=2" "default branch reinstall"
    # A branch tip that also has a tag stays on the branch
    git -C $repo tag v2
    install_plugin demo3 file://$repo >/dev/null 2>&1
    reinstall_plugin demo3 >/dev/null 2>&1
    assert_ok git -C $ZSH_PLUGINS_DATA_DIR/demo3 symbolic-ref -q HEAD

    ## Plugins are installed automatically to the data directory, wrappers stay
    ## in the repository, and a name never leaves either directory
    mkdir -p $ZSH_PLUGINS_DIR
    print -r -- 'load_plugin auto file://'$repo > $ZSH_PLUGINS_DIR/auto.zsh
    local saved_autoinstall=${ZSH_PLUGINS_AUTOINSTALL-}
    ZSH_PLUGINS_AUTOINSTALL=1
    unset V
    load_plugin_wrapper auto >/dev/null 2>&1
    assert_eq "${V-unset}|${+ZPLUGINS_LOADED[auto]}" "2|1" "wrapper loads an auto-installed clone"
    assert_ok test -d $ZSH_PLUGINS_DATA_DIR/auto/.git
    assert_fail test -e $ZSH_PLUGINS_DIR/auto
    load_plugin_directly direct file://$repo >/dev/null 2>&1
    assert_ok is_plugin_installed direct
    assert_rc 2 load_plugin_wrapper ../auto
    assert_rc 2 install_plugin ../x file://$repo
    assert_fail is_plugin_installed ../data
    ZSH_PLUGINS_AUTOINSTALL=$saved_autoinstall
    unset V
    unset 'ZPLUGINS_LOADED[auto]' 'ZPLUGINS_LOADED[direct]'
    typeset -g ZSH_PLUGINS_DIR=$saved_wrappers ZSH_PLUGINS_DATA_DIR=$saved_data
fi

## _fn_init accepts negative floats such as -.5 as positional values
fnneg() {
    local -A _fn=([info]="test")
    local -a _fn_args=("value|A number|r|float") _fn_opts=() _fn_commands=() _fn_examples=()
    local -A opts=() args=()
    _fn_init "$@" || return $REPLY
    print -r -- "${args[value]}"
}
assert_eq "$(fnneg -.5 2>&1)" -.5 "-.5 is a value"
assert_eq "$(fnneg -1.5 2>&1)" -1.5 "-1.5 is a value"

command rm -rf -- $tmp

## printc interprets escapes like print (zgit/zhelp pass "\n..."); lib refactor made it print -r
assert_eq "$(printc 'a\nb')" $'a\nb' "printc: \\n is a newline"
assert_eq "$(printkv 'k' 'a\tb')" $'k: a\tb' "printkv interprets escapes"
ICO_UL='\u2022'
assert_eq "$(printul 'a\u2022')" " • a•" "printul interprets escapes (item and bullet)"
assert_eq "${$(printh 'a\u2022')%%$'\n'*}" "a•" "printh interprets escapes"
assert_eq "${${(f)$(printt 'a\u2022')}[2]}" "│ a• │" "printt interprets escapes"

## functions/ must not declare locals that shadow zsh special hashes
## (zhelp had `local -A commands`, which hid $commands from is_installed/get_local_ip)
local -a shadow=()
local fnfile
for fnfile in $REPO_DIR/functions/*(.); do
    shadow+=(${(M)${(f)"$(<$fnfile)"}:#[[:space:]]#(local|typeset)*[[:space:]](commands|functions|aliases|options|parameters|builtins|modules)([[:space:]=]*|)})
done
assert_eq "${(j:|:)shadow}" "" "no local commands/functions/... in functions/"

## rmln

# A local variable named path used to empty PATH, so rm was not found
fpath=($REPO_DIR/functions $fpath)
autoload -Uz rmln
local rmln_dir=$(mktemp -d)
ln -s /etc/hosts $rmln_dir/link
assert_ok rmln $rmln_dir/link
assert_eq "$(print -r -- $rmln_dir/link(N@))" "" "rmln removes the symlink"
rm -rf $rmln_dir

## Test runner

# Exported colors from inc/colors.zsh must not leak into tests
assert_eq "$r$g$y$b$p$c$w$x" "" "color variables are empty in tests"

## Startup modules (xdg, zconfig, env, path, history, zfiles)

# XDG overrides propagate to directory aliases and zconfig directories;
# XDG_RUNTIME_DIR stays unset
local xdg_out
xdg_out=$(env -u XDG_RUNTIME_DIR HOME=/t/home ZDOTDIR=/t/repo \
    XDG_CONFIG_HOME=/t/cfg XDG_CACHE_HOME=/t/cache XDG_DATA_HOME=/t/data \
    XDG_STATE_HOME=/t/state XDG_BIN_HOME=/t/bin INC=$REPO_DIR/inc zsh -fc '
    source $INC/zfiles.zsh
    source $INC/xdg.zsh
    source $INC/dirs.zsh
    source $INC/zconfig.zsh
    source $INC/env.zsh
    print -r -- "$CONFDIR|$CACHEDIR|$DATADIR|$STATEDIR|$BINDIR|${+XDG_RUNTIME_DIR}|${+TARGET_JAVA_HOME}"
    print -r -- "$ZSH_LIB_DIR|$ZSH_PLUGINS_DIR|$ZCONFDIR|$ZSH_CACHE_DIR|$ZSH_STATE_DIR|$ZSH_PLUGINS_DATA_DIR"
')
assert_eq "$xdg_out" $'/t/cfg|/t/cache|/t/data|/t/state|/t/bin|0|0\n/t/repo/lib|/t/repo/plugins|/t/cfg/zconfig|/t/cache/zsh|/t/state/zsh|/t/data/zsh/plugins' "XDG overrides propagate to zconfig directories"

# Default cache directory of the specification
xdg_out=$(env -u XDG_CACHE_HOME HOME=/t/home INC=$REPO_DIR/inc zsh -fc '
    source $INC/zfiles.zsh; source $INC/xdg.zsh; source $INC/env.zsh
    print -r -- "$XDG_CACHE_HOME|$CACHEDIR"
')
assert_eq "$xdg_out" "/t/home/.cache|/t/home/.cache" "XDG_CACHE_HOME defaults to ~/.cache"

# ZDOTDIR is the real directory of .zshenv, wherever the clone is, also with an
# alien ZDOTDIR=$HOME (e.g. VS Code integration) and a custom XDG_CONFIG_HOME
local zshenv_home=$(mktemp -d) zshenv_repo=${REPO_DIR:A}
ln -s $REPO_DIR $zshenv_home/clone
ln -s $zshenv_home/clone/.zshenv $zshenv_home/.zshenv
local zshenv_out
zshenv_out=$(env HOME=$zshenv_home ZDOTDIR=$zshenv_home XDG_CONFIG_HOME=/t/cfg \
    zsh -c 'print -r -- "$ZDOTDIR|$ZSH_INC_DIR|$CONFDIR|$ZCONFDIR"' 2>&1)
assert_eq "$zshenv_out" "$zshenv_repo|$zshenv_repo/inc|/t/cfg|/t/cfg/zconfig" ".zshenv with ZDOTDIR=\$HOME and custom XDG_CONFIG_HOME"
zshenv_out=$(env -u ZDOTDIR HOME=$zshenv_home XDG_CONFIG_HOME=/t/cfg \
    zsh -c 'print -r -- "$ZDOTDIR|$ZSH_INC_DIR|$CONFDIR|$ZCONFDIR"' 2>&1)
assert_eq "$zshenv_out" "$zshenv_repo|$zshenv_repo/inc|/t/cfg|/t/cfg/zconfig" ".zshenv with unset ZDOTDIR and custom XDG_CONFIG_HOME"

# A copy instead of a symlink is reported, not loaded from the home directory
rm $zshenv_home/.zshenv
cp $REPO_DIR/.zshenv $zshenv_home/.zshenv
zshenv_out=$(env -i HOME=$zshenv_home PATH=$PATH zsh -c 'print -r -- "${+ZSH_INC_DIR}"' 2>&1)
assert_eq "$zshenv_out" $'zconfig: '$zshenv_home:A$' is not a zconfig directory; ~/.zshenv must be a symlink to its .zshenv\n0' ".zshenv copied to the home directory"
rm -rf $zshenv_home

# inc/path.zsh does not leak temporaries and restores priority order on re-apply (after path_helper)
local path_home=$(mktemp -d)
mkdir -p $path_home/.local/venv/python/bin $path_home/.cargo/bin $path_home/.local/bin
local path_out
path_out=$(env HOME=$path_home XDG_BIN_HOME=$path_home/.local/bin INC=$REPO_DIR/inc zsh -fc '
    source $INC/zfiles.zsh
    source $INC/xdg.zsh
    source $INC/zconfig.zsh
    source $INC/env.zsh
    source $INC/path.zsh
    local first_path=$PATH
    # Simulate /etc/zprofile (path_helper) pushing /usr/bin ahead of user paths
    path=(/usr/bin /bin $path)
    _zconfig_setup_path
    local after_reapply=$PATH
    _zconfig_setup_path
    local after_second=$PATH
    local -i i_venv=${path[(Ie)$VENVDIR/python/bin]}
    local -i i_cargo=${path[(Ie)$HOME/.cargo/bin]}
    local -i i_bin=${path[(Ie)$BINDIR]}
    local -i i_usr=${path[(Ie)/usr/bin]}
    local order_ok=0
    (( i_venv > 0 && i_venv < i_cargo && i_cargo < i_bin && i_bin < i_usr )) && order_ok=1
    local idemp=0
    [[ $after_reapply == $after_second ]] && idemp=1
    print -r -- "${+path_components}|$order_ok|$idemp|${+functions[_zconfig_setup_path]}"
')
assert_eq "$path_out" "0|1|1|1" "inc/path.zsh restores priority order cleanly without leaks"
rm -rf $path_home

# inc/history.zsh sets history variables and options
local hist_out
hist_out=$(INC=$REPO_DIR/inc ZSH_STATE_DIR=/t/state/zsh zsh -fc '
    source $INC/zfiles.zsh
    source $INC/history.zsh
    print -r -- "$HISTFILE|$HISTSIZE|$SAVEHIST|${options[sharehistory]}|${options[banghist]}"
')
assert_eq "$hist_out" "/t/state/zsh/history|10000|10000|on|off" "inc/history.zsh configures history"

# inc/zfiles.zsh skips zsh/datetime in non-interactive shells
local dt_loaded
dt_loaded=$(INC=$REPO_DIR/inc zsh -fc '
    source $INC/zfiles.zsh
    zmodload -e zsh/datetime && print loaded || print skipped
')
assert_eq "$dt_loaded" "skipped" "inc/zfiles.zsh skips zsh/datetime in non-interactive shells"

## fn.zsh -v and -h include zconfig git version when available
fnver() {
    local -A _fn=([info]="test" [version]="1.2.3")
    local -a _fn_args=() _fn_opts=() _fn_commands=() _fn_examples=()
    local -A opts=() args=()
    _fn_init "$@" || return $REPLY
}
get_git_version "$REPO_DIR" >/dev/null
local fn_ref=${reply[1]} fn_date=${reply[2]}
assert_eq "$(ZDOTDIR=$REPO_DIR fnver -v)" "fnver 1.2.3 (zconfig $fn_ref, $fn_date)" "fn -v includes zconfig version"
assert_eq "${#${(@M)${(@f)$(ZDOTDIR=$REPO_DIR fnver -h)}:#"Part of zconfig $fn_ref ($fn_date)"*}}" 1 "fn -h includes zconfig version"
local fn_nogit=$(mktemp -d)
assert_eq "$(ZDOTDIR=$fn_nogit fnver -v)" "fnver 1.2.3" "fn -v falls back when ZDOTDIR is not a git repo"
assert_eq "${#${(@M)${(@f)$(ZDOTDIR=$fn_nogit fnver -h)}:#Part of zconfig*}}" 0 "fn -h omits zconfig line outside git repo"
rm -rf $fn_nogit
unfunction fnver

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

## inc/completion.zsh refreshes dump after 24h and detects new fpath completions
local comp_dir=$(mktemp -d)
mkdir -p $comp_dir/cache $comp_dir/fpath
local comp_out
comp_out=$(env ZSH_CACHE_DIR=$comp_dir/cache FDIR=$comp_dir/fpath INC=$REPO_DIR/inc zsh -fc '
    source $INC/zfiles.zsh
    # Only the system dirs with compinit and _main_complete (separate on Debian/Ubuntu);
    # skipping site-functions avoids insecure dirs aborting compinit without a terminal
    typeset -U fpath
    fpath=($FDIR $^fpath/(compinit|_main_complete)(N:h))
    # 1. Cold run builds dump
    source $INC/completion.zsh
    [[ -s $ZSH_CACHE_DIR/zcompdump && -f $ZSH_CACHE_DIR/zcompdump.zwc ]] || { print "fail:cold"; exit 1 }
    # 2. Age dump past 24h: next run must refresh its mtime so subsequent runs stay fast
    touch -t 202001010000 $ZSH_CACHE_DIR/zcompdump
    source $INC/completion.zsh
    local -a refreshed=($ZSH_CACHE_DIR/zcompdump(N.mh-24L+0))
    (( ${#refreshed} )) || { print "fail:refresh"; exit 1 }
    # 3. Adding a new completion file to an fpath dir while dump is still fresh (<24h)
    #    must still trigger full compinit via the fpath -nt dump check
    sleep 1
    print "#compdef _ztest_new_cmd\n_ztest_new_cmd() { :; }" > $FDIR/_ztest_new_cmd
    source $INC/completion.zsh
    (( ${+_comps[_ztest_new_cmd]} )) || { print "fail:newcomp"; exit 1 }
    # 4. Completion caches (e.g. brew) stay out of the installation directory
    local cache_path
    zstyle -s ":completion::complete:brew::" cache-path cache_path
    [[ $cache_path == $ZSH_CACHE_DIR/zcompcache ]] || { print "fail:cachepath"; exit 1 }
    print "ok"
')
assert_eq "$comp_out" "ok" "inc/completion.zsh refreshes after 24h and picks up new fpath completions"
rm -rf $comp_dir

## apps/ssh.zsh keeps existing SSH_AUTH_SOCK and skips missing socket
local ssh_home=$(mktemp -d)
local ssh_out
ssh_out=$(env CONFDIR=$ssh_home SSH_AUTH_SOCK=/tmp/agent.sock REPO=$REPO_DIR zsh -fc '
    source $REPO/tests/run.zsh --lib-only
    source $REPO/apps/ssh.zsh
    print -r -- "$SSH_AUTH_SOCK"
')
assert_eq "$ssh_out" "/tmp/agent.sock" "apps/ssh.zsh preserves existing SSH_AUTH_SOCK"
ssh_out=$(env -u SSH_AUTH_SOCK CONFDIR=$ssh_home REPO=$REPO_DIR zsh -fc '
    source $REPO/tests/run.zsh --lib-only
    source $REPO/apps/ssh.zsh
    print -r -- "${+SSH_AUTH_SOCK}"
')
assert_eq "$ssh_out" "0" "apps/ssh.zsh does not export non-existent socket"
rm -rf $ssh_home

## apps/omp.zsh uses the oh-my-posh in PATH, whatever its own cached init names
# oh-my-posh reuses its init script for the same version, even from another path
local omp_tmp=$(mktemp -d)
mkdir -p $omp_tmp/bin $omp_tmp/apps
print -r -- '#!/bin/sh
printf "%s\n" "_omp_executable=\$'"'"'/old/.local/bin/oh-my-posh'"'"'" "_omp_get() { print -r -- \$_omp_executable }"' \
    > $omp_tmp/bin/oh-my-posh
chmod +x $omp_tmp/bin/oh-my-posh
local omp_out
omp_out=$(env PATH=$omp_tmp/bin:$PATH ZSH_CACHE_DIR=$omp_tmp/cache ZSH_APPS_DIR=$omp_tmp/apps REPO=$REPO_DIR zsh -fc '
    source $REPO/tests/run.zsh --lib-only
    source $REPO/apps/omp.zsh; _omp_get
    source $REPO/apps/omp.zsh; _omp_get
' 2>&1)
assert_eq "$omp_out" "$omp_tmp/bin/oh-my-posh"$'\n'"$omp_tmp/bin/oh-my-posh" "apps/omp.zsh: the prompt calls the oh-my-posh in PATH, also from the cache"
rm -rf $omp_tmp

## inc/path.zsh respects custom CARGO_HOME
local cargo_home=$(mktemp -d)
mkdir -p $cargo_home/bin
local cargo_pos
cargo_pos=$(env CARGO_HOME=$cargo_home INC=$REPO_DIR/inc zsh -fc '
    source $INC/zfiles.zsh; source $INC/xdg.zsh; source $INC/zconfig.zsh; source $INC/env.zsh; source $INC/path.zsh
    local -i ic=${path[(Ie)$CARGO_HOME/bin]} iu=${path[(Ie)/usr/bin]}
    (( ic > 0 && ic < iu )) && print ok || print bad
')
assert_eq "$cargo_pos" "ok" "inc/path.zsh places custom CARGO_HOME/bin before /usr/bin"
rm -rf $cargo_home

local content

## fn.zsh: definitions of one command never reach another one
fndecl() {
    local -A _fn=([info]="outer" [version]="1.0.0")
    local -a _fn_args=("action|Action|r") _fn_opts=("test|t|Test") _fn_commands=("go|Go") _fn_examples=("fndecl go|Outer example")
    local -A opts=() args=()
    _fn_init "$@" || return $REPLY
    fnbare "${@:2}"
}
fnbare() {
    local -A _fn=([info]="inner" [version]="1.0.0")
    local -A opts=() args=()
    _fn_init "$@" || return $REPLY
}
unset _fn_args _fn_opts _fn_commands _fn_examples
fnbare
assert_eq "${+_fn_args}${+_fn_opts}${+_fn_commands}${+_fn_examples}" 0000 "_fn_init leaves no globals"
assert_rc 0 fnbare -h
assert_rc 2 fnbare -t
assert_rc 0 fndecl go
typeset -ga _fn_opts=("test|t|Stray global")
assert_rc 2 fnbare -t
unset _fn_opts
# An option of the outer command is unknown to the inner one, also in its help
fnouter() { local -a _fn_opts=("test|t|Test") _fn_examples=("fnouter|Outer example"); fnbare "$@" }
assert_rc 2 fnouter -t
assert_eq "${(M)$(fnouter -h):#*(Test|Outer example)*}" "" "help shows no outer definitions"
# Help printed by the command itself, after _fn_init has returned
fnlate() {
    local -A _fn=([info]="late" [version]="1.0.0" [desc]="Mentions _fn_commands and _fn_examples")
    local -A opts=() args=()
    _fn_init || return $REPLY
    $1
}
fnouter() {
    local -a _fn_args=("secret|Leak|r") _fn_opts=("secret|s|Leak") _fn_commands=("secret|Leak") _fn_examples=("secret|Leak")
    fnlate $1
}
local late_out
for content in _fn_usage _fn_usage_short; do
    late_out=$(fnouter $content)
    assert_eq "${${(M)late_out:#*(secret|Leak)*}:+leak}" "" "$content shows no outer definitions"
    assert_eq "${${(M)late_out:#*--help*}:+ok}" ok "$content still knows --help"
done
unfunction fndecl fnbare fnouter fnlate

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

## cat with bat: plain (-pp), never the line numbers of the bat alias
mkdir -p $tmp/batbin
print -r -- '#!/bin/sh
printf "args:%s\n" "$*"' > $tmp/batbin/bat
chmod +x $tmp/batbin/bat
out=$(PATH=$tmp/batbin:$PATH zsh -fc "source ${(q)REPO_DIR}/tests/run.zsh --lib-only
    source ${(q)REPO_DIR}/inc/aliases.zsh; eval 'cat f; bat f'" 2>&1)
assert_eq "$out" $'args:-pp f\nargs:-n f' "cat runs bat -pp, bat keeps -n"

## lns never overwrites an earlier backup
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
assert_eq "${${(M)fonts_out:#*"2 file(s) renamed"*}:+ok}" ok "only real renames are counted"
assert_eq "$(cat $keep/fonts/Same.ttf) $(cat $keep/fonts/same2.ttf) $(cat $keep/fonts/Other.otf)" "one two three" "no font is lost"

# A broken symlink is also a taken name
print four > $keep/fonts/same3.woff.ttf
rm -f $keep/fonts/Same.ttf
ln -s $keep/missing $keep/fonts/Same.ttf
( path=($keep/bin $path); cd $keep/fonts && rename-fonts ) >/dev/null 2>&1
assert_ok test -L $keep/fonts/Same.ttf

## zupdate -A fails when an apt step fails
print -l '#!/bin/sh' 'while :; do case "$1" in *=*) shift;; *) break;; esac; done' 'exec "$@"' > $keep/bin/sudo
print -l '#!/bin/sh' 'case " $* " in *" $APT_FAIL "*) exit 100;; esac' > $keep/bin/apt-get
print -l '#!/bin/sh' 'exit 0' > $keep/bin/sync
chmod +x $keep/bin/*
# Usage: _apt_run <failing apt-get command>
_apt_run() { ( path=($keep/bin $path); export APT_FAIL=$1; rehash; zupdate -A ) }
assert_rc 0 _apt_run none
assert_rc 1 _apt_run update
assert_rc 1 _apt_run upgrade
assert_rc 1 _apt_run dist-upgrade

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
unfunction _apt_run _urlinfo_run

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
