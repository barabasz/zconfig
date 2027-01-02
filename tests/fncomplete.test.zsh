# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for lib/fncomplete.zsh: Tab completion of commands built on fn.zsh

zmodload zsh/zpty zsh/zselect
local tab_dir=$(mktemp -d)
mkdir -p $tab_dir/work/sub $tab_dir/user/functions $tab_dir/user/lib
print x > $tab_dir/work/notes.txt
ln -s notes.txt $tab_dir/work/link
print x > $tab_dir/user/lib/tools.zsh
# A command of the user that does not use fn.zsh, one that does something before
# _fn_init, and one with every kind of declaration
print "touch $tab_dir/ran" > $tab_dir/user/functions/tabplain
print -l "touch $tab_dir/ran" 'local -A _fn=([info]=x) opts=() args=()' '_fn_init "$@" || return' > $tab_dir/user/functions/tabrun
print -r -- 'local -A _fn=([info]="Use [a] and a:b" [version]=1)
local -a _fn_args=("mode|Mode: one|r" "file|File|o" "num|Number|o|integer")
local -a _fn_opts=("flag|f|Flag [x]: y" "yes|y|Bool|value|bool" "path|p|Path|path" "kind||Kind|kind" "made|m|Made|made"
    "format|F|Format|format|enum[json,yaml]" "dir|d|Directory|dir|directory" "text|t|Text|text...")
local -A _fn_complete=([mode]="(alpha beta)" [kind]=_tab_kinds [made]=tab_made)
local -A opts=() args=()
_fn_init "$@" || return $REPLY
'"touch $tab_dir/ran" > $tab_dir/user/functions/tabuser

# Subcommands in the second argument, and a choice of them in _fn_complete
local tab_deploy='local -A _fn=([info]="Deploy")
local -a _fn_args=("env|Environment|r|enum[dev,prod]" "action|Action|r|command")
local -a _fn_opts=("force|f|Force")
local -a _fn_commands=("start|Start" "stop|Stop")
local -A opts=() args=()'
print -r -- "$tab_deploy"$'\n_fn_init "$@" || return $REPLY' > $tab_dir/user/functions/tabdeploy
print -r -- "$tab_deploy"$'\nlocal -A _fn_complete=([action]="(start)")\n_fn_init "$@" || return $REPLY' > $tab_dir/user/functions/tabchoice
print -r -- "$tab_deploy"$'\nlocal -A _fn_complete=([action]="")\n_fn_init "$@" || return $REPLY' > $tab_dir/user/functions/tabnothing

# An interactive zsh, where ^T completes the line and reports what was offered
print -r -- "
REPO_DIR=${(q)REPO_DIR} TAB_DIR=${(q)tab_dir}"'
source $REPO_DIR/tests/run.zsh --lib-only
ZCONFDIR=$TAB_DIR/user
autoload_dir $ZSH_FUNCS_DIR
autoload_dir -a $ZSH_FUNCS_DIR $ZCONFDIR/functions
autoload -Uz compinit && compinit -u -D
register_completions
_tab_kinds() { compadd -- kind-one kind-two }
tab_made() { print -l made-one made-two }
cd $TAB_DIR/work
zstyle ":completion:*" completer _complete
compadd() {
    local -a offered
    if [[ ${@[1,(i)(-|--)]} != *-(O|A|D)\ * ]]; then
        builtin compadd -A offered "$@"
        print -rl -- $offered >> $TAB_DIR/offered
    fi
    builtin compadd "$@"
}
_message() { print -r -- "message" >> $TAB_DIR/offered }
tab_report() { zle complete-word; print done >> $TAB_DIR/offered }
zle -N tab_report
bindkey "^T" tab_report
print ready > $TAB_DIR/offered
' > $tab_dir/setup

zpty tab "HOME=${(q)tab_dir} TERM=xterm zsh -f -i"
# Usage: _tab_wait <text>   Waits until the shell writes it
_tab_wait() {
    local -i i
    local drop
    for (( i = 0; i < 400; i++ )); do
        # Its output has to be read, or the terminal stops
        while zpty -rt tab drop 2>/dev/null; do :; done
        [[ -s $tab_dir/offered && "$(cat $tab_dir/offered)" == *$1 ]] && return 0
        zselect -t 3
    done
    return 1
}
# After one timeout the shell is taken as broken, so that the rest fails at once
# Usage: _tab <line>   Prints what Tab offers after the line, sorted, on one line
_tab() {
    : > $tab_dir/offered
    zpty -w -n tab $'\C-u'"$1"$'\C-t'
    [[ ! -e $tab_dir/broken ]] && _tab_wait done || { : > $tab_dir/broken; print "timeout"; return 1 }
    local -a offered=(${(f)"$(cat $tab_dir/offered)"})
    offered=(${offered:#done})
    print -r -- ${(ou)offered}
}
zpty -w tab "source ${(q)tab_dir}/setup"
assert_ok _tab_wait ready

## Commands of zconfig
# The options are listed with the commands, except the used ones
assert_out "--files --help --no-fetch --version fetch list pull push push-force reset status sync" _tab "zgit "
assert_out "--files --help --version fetch list pull push push-force reset status sync" _tab "zgit --no-fetch "
assert_out "--apt --brew --help --version install link list remove show status unlink upgrade verify" _tab "zapp -tq "
assert_out "fetch list pull push push-force reset status sync" _tab "zgit -- "
assert_out "fetch" _tab "zgit f"
assert_out "--files --help --no-fetch --version" _tab "zgit --"
assert_out "--files --help --no-fetch --version" _tab "zgit status --"
assert_out "--port" _tab "sslinfo --po"
assert_out "message" _tab "sslinfo --port "
assert_out "message" _tab "sslinfo --port="
assert_out "yazi" _tab "zapp install yaz"
assert_out "fn" _tab "zdoc f"
assert_out "tools" _tab "zconfig lib "
assert_out "sub" _tab "zconfig link "
assert_out "link sub" _tab "rmln "
assert_out "notes.txt" _tab "y2j no"
# Only the long names are offered, but the short ones work
assert_out "--files --help --no-fetch --version" _tab "zgit -"
assert_out "message" _tab "sslinfo -p "
assert_out "notes.txt" _tab "tabuser -p no"
assert_out "notes.txt" _tab "tabuser -fp no"
# An option given in one form is not offered again in the other
assert_out "--help --quiet --test --version" _tab "zapp -a --"
# Nor one that cannot be used with it
assert_out "--cafile --debug --file --help --port --resolve --timeout --version --warn" _tab "sslinfo -i --"
assert_out "--help --no-reload --quiet --version" _tab "zsync -d "
assert_out "--help --quiet --test --version install link list remove show status unlink upgrade verify" _tab "zapp -b "

## A command of the user with its own completions
assert_out "alpha beta" _tab "tabuser "
assert_out "link notes.txt sub" _tab "tabuser alpha "
assert_out "message" _tab "tabuser alpha x "
assert_out "false no true yes" _tab "tabuser -y "
assert_out "notes.txt" _tab "tabuser --path=no"
assert_out "kind-one kind-two" _tab "tabuser --kind "
assert_out "made-one made-two" _tab "tabuser -m "
assert_out "--dir --flag --format --help --kind --made --path --text --version --yes" _tab "tabuser --"
assert_out "json yaml" _tab "tabuser -F "
assert_out "sub" _tab "tabuser --dir="
# An option that can repeat is offered again
assert_out "--text" _tab "tabuser -t x --te"
assert_out "" _tab "tabuser --dir sub --di"
# Any number of arguments
assert_out "link sub" _tab "rmln link "
# After -- there are no options
assert_out "" _tab "tabuser -- --"

## Subcommands belong to their argument, and _fn_complete comes first
assert_out "dev prod" _tab "tabdeploy "
assert_out "--force --help start stop" _tab "tabdeploy dev "
assert_out "start" _tab "tabchoice dev "
assert_out "message" _tab "tabnothing dev "
# Options in conflict, in separate groups
assert_out "" _tab "sslinfo -F a --re"
assert_out "" _tab "sslinfo -F a --ca"
assert_out "--resolve" _tab "sslinfo -C b --re"

## Without declarations: files, and the command never runs
assert_out "link notes.txt sub" _tab "tabplain "
# Only the declarations are read, whatever stands before _fn_init
assert_out "--help" _tab "tabrun --"
assert_fail test -e $tab_dir/ran

zpty -d tab
unfunction _tab _tab_wait
rm -rf $tab_dir

## register_completions: a completion of the user stays
local -A registered=()
local comp_out
comp_out=$(
    ZSH_FUNCS_DIR=$REPO_DIR/functions ZCONFDIR=
    compdef() { print -r -- "${(j: :)@[1,2]}" }
    register_completions
    register_completions -k
)
assert_eq "${comp_out%%$'\n'*}" "_fn_completer cpuinfo" "register_completions replaces"
assert_eq "${comp_out##*$'\n'}" "-n _fn_completer" "register_completions -k keeps"
assert_rc 2 register_completions x
assert_rc 1 register_completions

## _fn_complete names existing arguments and options
local comp_cmd comp_key
local -a unknown_keys=() def_args def_opts def_commands
local -A def_names def_complete
local -a comp_cmds=($REPO_DIR/functions/*(N.:t))
for comp_cmd in ${comp_cmds:#*.zwc}; do
    def_args=() def_opts=() def_commands=() def_names=() def_complete=()
    fpath=($REPO_DIR/functions $fpath)
    autoload -Uz $comp_cmd
    _fn_read_definitions $comp_cmd || unknown_keys+=("$comp_cmd: unreadable")
    for comp_key in ${(k)def_complete}; do
        [[ -n ${(M)def_args:#$comp_key\|*}${(M)def_opts:#$comp_key\|*} ]] || unknown_keys+=("$comp_cmd: $comp_key")
    done
    unfunction $comp_cmd
done
assert_eq "${(j:, :)unknown_keys}" "" "completions for unknown names"
