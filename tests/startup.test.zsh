# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for the startup files: default editors, ZSH_LOAD_* flags, aliases
# Shells run with a throw-away HOME and stub programs

local sandbox=$(mktemp -d)
local stubs=$sandbox/bin
mkdir -p $stubs

## Default editors are installed programs (inc/editor.zsh)

# Usage: _editor_run "<installed programs>" [VAR=value...]
# Prints EDITOR|VISUAL chosen when only these programs are in PATH
_editor_run() {
    local dir=$(mktemp -d $sandbox/ed.XXXXXX) prog
    for prog in ${=1}; do
        print -l '#!/bin/sh' 'exit 0' > $dir/$prog
        chmod +x $dir/$prog
    done
    shift
    env -u EDITOR -u VISUAL -u SSH_CONNECTION "$@" STUBS=$dir INC=$REPO_DIR/inc zsh -fc '
        source $INC/zfiles.zsh
        path=($STUBS)
        source $INC/editor.zsh
        print -r -- "${EDITOR-unset}|${VISUAL-unset}"
    '
}
assert_eq "$(_editor_run 'nvim vim code')" "nvim|code --wait" "VS Code is told to wait"
assert_eq "$(_editor_run 'vim nano vi')" "vim|vim" "server without nvim and code"
assert_eq "$(_editor_run 'vi')" "vi|vi" "vi as the last choice"
assert_eq "$(_editor_run '')" "unset|unset" "nothing installed"
assert_eq "$(_editor_run 'vim code' SSH_CONNECTION=x)" "vim|vim" "no VS Code window over SSH"
assert_eq "$(_editor_run 'vim code' SSH_TTY=x)" "vim|vim" "SSH recognized by its terminal"
assert_eq "$(_editor_run 'vim nano' EDITOR=nano 'VISUAL=nano -w')" "nano|nano -w" "values set earlier are kept"
assert_eq "$(_editor_run 'vim' EDITOR=nvim VISUAL=code)" "vim|vim" "missing programs are replaced"

## ZSH_LOAD_* flags leave a working shell

print -rl -- '#!/bin/sh' 'echo '\''z() { builtin cd "$@"; }'\''' > $stubs/zoxide
chmod +x $stubs/zoxide
local zhome=$sandbox/home
mkdir -p $zhome/.local/bin
ln -s $stubs/zoxide $zhome/.local/bin/zoxide
# ZDOTDIR is the repository itself, which .zshenv finds through the symlink
ln -s $REPO_DIR/.zshenv $zhome/.zshenv

# Usage: _shell_run <code> [VAR=value...]
# Plugins stay off, so that nothing is downloaded; nothing is compiled into the
# repository
_shell_run() {
    env -i HOME=$zhome PATH=$PATH TERM=dumb ZSH_LOAD_PLUGINS=0 ZSH_AUTOCOMPILE=0 \
        ZSH_LOAD_COMPLETION=0 "${@:2}" zsh -ic $1
}
local cd_check='print -r -- "${aliases[cd]-builtin}"; eval "cd /" && print -r -- $PWD'
# (stderr is not compared when apps/ are on: fzf complains without a terminal)
assert_eq "$(_shell_run $cd_check 2>/dev/null)" $'z\n/' "cd uses zoxide"
assert_eq "$(_shell_run $cd_check ZSH_LOAD_APPS=0 2>&1)" $'builtin\n/' "cd works without apps/"
assert_eq "$(_shell_run 'print -r -- $widgets[bracketed-paste]' ZSH_LOAD_KEYS=0 2>/dev/null)" \
    "user:_paste_quote_url" "paste widget does not depend on key bindings"
assert_eq "$(_shell_run $cd_check ZSH_LOAD_ALIASES=0 2>/dev/null)" $'builtin\n/' "no cd alias without aliases"
assert_eq "$(_shell_run 'print ok' ZSH_LOAD_LIB=0 ZSH_LOAD_PLUGINS=1 ZSH_AUTOCOMPILE=1 2>&1)" "ok" "no errors without lib/"
assert_eq "$(_shell_run 'print ok' ZSH_LOAD_APPS=0 2>&1)" "ok" "no errors without apps/"

assert_eq "$(env -i HOME=$zhome PATH=$PATH TERM=dumb ZSH_LOAD_LIB=0 ZSH_LOAD_COMPLETION=0 \
    ZSH_SYS_INFO=1 ZSH_LOGIN_INFO=1 zsh -lic 'print ok' 2>&1)" "ok" "login info is skipped without lib/"

## User files in $ZCONFDIR: tracked, global, and after zconfig

local ucfg=$zhome/.config/zconfig
mkdir -p $ucfg/lib $ucfg/apps $ucfg/functions
print -r -- 'typeset -A U_ASSOC=(k v); integer U_INT=3; ZSH_LOAD_HASHDIRS=0' > $ucfg/zconfig.zsh
print -r -- 'export U_ENV=$ZSH_LOAD_HASHDIRS' > $ucfg/zshenv.zsh
print -r -- 'typeset U_RC=1; alias cd=u_cd' > $ucfg/zshrc.zsh
print -r -- 'U_LOGIN=1' > $ucfg/zlogin.zsh
print -r -- 'u_lib() { print -r -- ulib }; typeset -g U_LIB=$+functions[trim]' > $ucfg/lib/u.zsh
print -r -- 'U_APP=$+functions[u_lib]' > $ucfg/apps/zoxide.zsh
print -r -- 'print -r -- ufunc' > $ucfg/functions/u_func
print -r -- 'print -r -- hijacked' > $ucfg/functions/zfiles
local user_check='print -r -- "${(t)U_ASSOC} ${(t)U_INT} $U_ENV ${U_RC-} ${U_LOGIN-} $U_LIB $U_APP ${aliases[cd]} ${+nameddirs[zsh]}"
    u_lib; u_func; autoload +X zfiles; print -r -- ${functions_source[zfiles]:h:t}
    local f; for f in $ZFILES_ORDER; do zfile_dir $f; [[ $REPLY == user* ]] && print -rn -- "$REPLY/${f:t} "; done; print'
local user_out=$(env -i HOME=$zhome PATH=$PATH TERM=dumb ZSH_LOAD_PLUGINS=0 ZSH_AUTOCOMPILE=0 \
    ZSH_LOAD_COMPLETION=0 zsh -lic $user_check 2>/dev/null)
assert_eq "$user_out" "association integer 0 1 1 1 1 u_cd 0
ulib
ufunc
functions
user/zconfig.zsh user/zshenv.zsh user/lib/u.zsh user/apps/zoxide.zsh user/zshrc.zsh user/zlogin.zsh " "user files and extensions"
assert_eq "$(env -i HOME=$zhome PATH=$PATH TERM=dumb ZSH_LOAD_PLUGINS=0 ZSH_AUTOCOMPILE=0 ZSH_LOAD_COMPLETION=0 \
    ZSH_LOAD_APPS=0 ZSH_LOAD_USER_FUNCS=0 zsh -ic 'print -r -- "${U_APP-unset} ${+functions[u_func]}"' 2>/dev/null)" \
    "unset 0" "user directories follow the ZSH_LOAD_* flags"
rm -rf $ucfg

## A file of the user with a syntax error is not shown as loaded, one that ends with 1 is

mkdir -p $ucfg/lib $ucfg/apps
local bad_file bad_out
# zlogout.zsh is read when the shell exits, so a trap of that moment shows its state
local bad_check='zfiles >/dev/null; print -r -- "rc=$status"; reload_zconfig -q >/dev/null; print -r -- "reload=$status"
    zshexit() { local f; for f in ${(k)ZFILES}; do [[ $f == $ZCONFDIR/* ]] && print -r -- "${f:t}=$ZFILES[$f],${+ZFILES_TIME[$f]}"; done }'
# Usage: _user_run   The state of every user file, in a login shell
_user_run() {
    env -i HOME=$zhome PATH=$PATH TERM=dumb ZSH_LOAD_PLUGINS=0 ZSH_AUTOCOMPILE=0 ZSH_LOAD_COMPLETION=0 \
        zsh -lic $bad_check 2>/dev/null
}
for bad_file in zconfig zshenv zshrc zlogin zlogout lib/u apps/u; do
    print -r -- '[[ -f /nonexistent ]] && true' > $ucfg/$bad_file.zsh
done
bad_out=$(_user_run)
assert_eq "${(j: :)${(@o)${(f)bad_out}}}" \
    "rc=0 reload=0 u.zsh=1,1 u.zsh=1,1 zconfig.zsh=1,1 zlogin.zsh=1,1 zlogout.zsh=1,1 zshenv.zsh=1,1 zshrc.zsh=1,1" "user files that end with 1"
for bad_file in zconfig zshenv zshrc zlogin zlogout lib/u apps/u; do
    print -r -- 'if [[' > $ucfg/$bad_file.zsh
done
bad_out=$(_user_run)
assert_eq "${(j: :)${(@o)${(f)bad_out}}}" \
    "rc=1 reload=1 u.zsh=0,1 u.zsh=0,1 zconfig.zsh=0,1 zlogin.zsh=0,1 zlogout.zsh=0,1 zshenv.zsh=0,1 zshrc.zsh=0,1" "user files with a syntax error"
bad_out=$(env -i HOME=$zhome PATH=$PATH TERM=dumb ZSH_LOAD_PLUGINS=0 ZSH_AUTOCOMPILE=0 ZSH_LOAD_COMPLETION=0 \
    zsh -ic 'zconfig status' 2>/dev/null)
assert_eq "${#${(@M)${(@f)bad_out}:#*(zconfig|zshenv|zshrc).zsh*not loaded*did not finish loading*}}" 3 "zconfig status names them"
unfunction _user_run
rm -rf $ucfg

## TMPDIR without ~/.local/tmp: an interactive shell creates it, others do without

local tmp_home=$sandbox/tmp-home
mkdir -p $tmp_home
ln -s $REPO_DIR/.zshenv $tmp_home/.zshenv
local tmp_check='print -r -- "$TMPDIR|$TMP|$TEMP"; f=$(mktemp) && rm $f && print ok'
# Usage: _tmp_run <zsh option> [VAR=value...]
_tmp_run() {
    env -i HOME=$tmp_home PATH=$PATH TERM=dumb ZSH_LOAD_PLUGINS=0 ZSH_AUTOCOMPILE=0 ZSH_LOAD_COMPLETION=0 \
        ZSH_LOAD_APPS=0 "${@:2}" zsh $1 $tmp_check 2>&1
}
assert_eq "$(_tmp_run -c)" $'/tmp|/tmp|/tmp\nok' "TMPDIR: /tmp when nothing is inherited"
assert_eq "$(_tmp_run -c TMPDIR=$sandbox)" "$sandbox|$sandbox|$sandbox"$'\nok' "TMPDIR: the inherited one"
assert_fail test -e $tmp_home/.local/tmp
local tmp_own=$tmp_home/.local/tmp
assert_eq "$(_tmp_run -ic TMPDIR=$sandbox)" "$tmp_own|$tmp_own|$tmp_own"$'\nok' "TMPDIR: created by an interactive shell"
assert_eq "$(zstat -s +mode $tmp_own)" "drwx------" "TMPDIR: only for the user"
assert_eq "$(_tmp_run -c)" "$tmp_own|$tmp_own|$tmp_own"$'\nok' "TMPDIR: used by other shells once it exists"
if (( EUID )); then
    chmod 500 $tmp_own
    assert_eq "$(_tmp_run -c)" $'/tmp|/tmp|/tmp\nok' "TMPDIR: a directory that cannot be written to"
    chmod 700 $tmp_own
fi
unfunction _tmp_run

## Startup leaves the code directory clean: only .zwc files are added

if (( ${+commands[git]} )); then
    # A copy of the working tree, so that uncommitted changes are tested too
    local clean_repo=$sandbox/clean-repo clean_home=$sandbox/clean-home
    mkdir -p $clean_repo $clean_home/.local/bin
    git -C $REPO_DIR ls-files -co --exclude-standard -z | (cd $REPO_DIR && xargs -0 tar cf - 2>/dev/null) |
        tar xf - -C $clean_repo
    git -C $clean_repo init -q
    git -C $clean_repo add -A
    git -C $clean_repo -c user.name=t -c user.email=t@t commit -qm copy
    ln -s $clean_repo/.zshenv $clean_home/.zshenv
    # Plugins are on, but not installed (no download); completion and compilation are on
    env -i HOME=$clean_home PATH=$PATH TERM=dumb ZSH_PLUGINS_AUTOINSTALL=0 zsh -lic 'print -s test; fc -AI' \
        >/dev/null 2>&1
    local -a dirty=(${${(f)"$(git -C $clean_repo status --porcelain --ignored)"}:#!! *.zwc})
    assert_eq "${dirty[*]}" "" "no files outside git in the code directory"
    assert_ok test -s $clean_home/.local/state/zsh/history
    # compinit asks before using insecure fpath directories (as on CI runners), and
    # without a terminal it gives up and writes no dump
    if [[ -z "$(zsh -fc 'autoload -Uz compaudit; compaudit' 2>&1)" ]]; then
        assert_ok test -s $clean_home/.cache/zsh/zcompdump
    fi
    assert_ok test -f $clean_repo/functions.zwc
fi

## INFOPATH does not grow in nested shells, and keeps the empty last element
local info_out
info_out=$(REPO=$REPO_DIR zsh -fc '
    source $REPO/tests/run.zsh --lib-only
    is_file() { [[ $1 == /opt/homebrew/bin/brew || -f $1 ]] }
    unset INFOPATH
    source $REPO/apps/brew.zsh; first=${INFOPATH-}
    source $REPO/apps/brew.zsh
    [[ $first == ${INFOPATH-} && $first == (*/share/info:|) ]] && print ok || print -r -- "$first -> $INFOPATH"
')
assert_eq "$info_out" "ok" "INFOPATH after a second load"

## The process list of kill completion works with the ps of this system
local ps_cmd
zstyle() { [[ $2 == ':completion:*:kill:*' || $1 == ':completion:*:kill:*' ]] && [[ ${@[-2]} == command ]] && ps_cmd=${@[-1]} }
eval "$(grep -F "':completion:*:kill:*' command" $REPO_DIR/inc/completion.zsh)"
unfunction zstyle
if (( $+commands[ps] )); then
    local ps_err=$(USER=$(id -un) && eval "$ps_cmd" 2>&1 >/dev/null)
    assert_eq "${ps_cmd:+found}|$ps_err" "found|" "ps accepts the columns"
fi

## sudo-esc recognizes the editor, also when its value or an alias has options
local prog
for prog in code vim; do
    print -l '#!/bin/sh' 'exit 0' > $stubs/$prog
    chmod +x $stubs/$prog
done
# Usage: _sudo_esc_run <VISUAL> <command line> [alias]   Prints the new command line
_sudo_esc_run() {
    STUBS=$stubs REPO=$REPO_DIR zsh -fc '
        zmodload zsh/parameter
        zle() { : }; bindkey() { : }
        source $REPO/plugins/sudo-esc.zsh
        path=($STUBS $path)
        unset SUDO_EDITOR
        VISUAL=$1 BUFFER=$2
        [[ -n $3 ]] && alias $3
        sudo-esc
        print -r -- $BUFFER
    ' zsh "$@"
}
assert_eq "$(_sudo_esc_run 'code --wait' 'code f')" "sudo -e f" "editor with options"
assert_eq "$(_sudo_esc_run vim 'vim f')" "sudo -e f" "editor without options"
assert_eq "$(_sudo_esc_run vim 'vi f' vi=vim)" "sudo -e f" "alias of one word"
assert_eq "$(_sudo_esc_run 'code --wait' 'vsc f' 'vsc=code -n')" "sudo -e f" "alias with options"
assert_eq "$(_sudo_esc_run 'code --wait' 'ls f')" "sudo ls f" "other command"
assert_eq "$(_sudo_esc_run 'code --wait' 'sudo -e f')" "code --wait f" "back to the editor"

rm -rf $sandbox
unfunction _editor_run _shell_run _sudo_esc_run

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

