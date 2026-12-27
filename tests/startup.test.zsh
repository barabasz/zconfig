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
mkdir -p $zhome/.config/zsh/cache $zhome/.local/bin $zhome/.local/tmp $zhome/.local/cache
ln -s $stubs/zoxide $zhome/.local/bin/zoxide
local item
for item in .zshenv .zshrc .zlogin inc lib apps functions plugins; do
    ln -s $REPO_DIR/$item $zhome/.config/zsh/$item
done
ln -s $zhome/.config/zsh/.zshenv $zhome/.zshenv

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
