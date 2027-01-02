# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Commands print colors on a terminal, and no codes in files and pipes (docs/ZSH.md#colors)

setopt extendedglob
fpath=($REPO_DIR/functions $fpath)
autoload -Uz $REPO_DIR/functions/^*.zwc(N.:t)
source $REPO_DIR/inc/colors.zsh
source $REPO_DIR/inc/icons.zsh
local sandbox=$(mktemp -d)
mkdir $sandbox/dir
_has_codes() { [[ $1 == *$'\e['* ]] }

# Commands that only read, need no network and work in any environment
local -a color_commands=(
    "zman str" "zalias git" "zfiles" "zhelp" "zwhat zman" "zwhat ls" "zconfig status"
    "zinfo -z" "sysinfo" "logininfo" "cpuinfo" "ftype -l $sandbox" "ds $sandbox"
    "argsinfo a b" "fntest -c 8 input.txt 3"
)
local color_command color_out
for color_command in $color_commands; do
    color_out=$(eval $color_command 2>&1 </dev/null)
    assert_ok test -n "$color_out"
    assert_fail _has_codes "$color_out"
    assert_ok _has_codes "$(on_tty $color_command)"
    assert_fail _has_codes "$(on_tty "NO_COLOR=1; $color_command")"
done
rm -rf $sandbox
