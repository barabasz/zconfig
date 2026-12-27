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
mkdir -p $zhome/.local/bin $zhome/.local/tmp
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
