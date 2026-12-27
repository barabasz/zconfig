# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for functions/zfiles and get_startup_time (lib/shell.zsh): the total is
# that of the startup files only, and the columns line up for long names

fpath=($REPO_DIR/functions $fpath)
autoload -Uz zfiles zconfig
# zfile_dir; the file tracks nothing in a non-interactive shell
source $REPO_DIR/inc/zfiles.zsh

# A locale with a decimal comma, if this system has one
local comma_locale=""
for comma_locale in pl_PL.UTF-8 de_DE.UTF-8 ""; do
    [[ -n $comma_locale ]] || break
    [[ $(LC_ALL=$comma_locale printf "%.1f" 1.5 2>/dev/null) == "1,5" ]] && break
done

# .zshrc includes the plugin it sources, so only the startup files count
typeset -gA ZFILES=() ZFILES_TIME=() ZFILES_START=()
typeset -ga ZFILES_ORDER=(/z/.zshenv /z/inc/env.zsh /z/.zshrc
                          /p/zsh-history-substring-search.plugin.zsh /z/.zlogin)
local file
for file in $ZFILES_ORDER; do
    ZFILES[$file]=1
done
ZFILES_TIME=(/z/.zshenv 10.5 /z/inc/env.zsh 4.25 /z/.zshrc 80.25
             /p/zsh-history-substring-search.plugin.zsh 30 /z/.zlogin 0.5)

## get_startup_time
assert_eq "$(get_startup_time)" "91.25" "get_startup_time: the startup files only"
get_startup_time >/dev/null
assert_eq "$REPLY" "91.25" "get_startup_time sets REPLY"
if [[ -n $comma_locale ]]; then
    assert_eq "$(LC_ALL=$comma_locale get_startup_time)" "91.25" "get_startup_time: a dot in every locale"
fi
assert_eq "$(ZFILES_TIME=(/z/inc/env.zsh 1); get_startup_time; print rc=$status)" $'0.00\nrc=1' "get_startup_time: not tracked"
assert_rc 2 get_startup_time extra

## zfiles: the same total as info, and aligned columns for a long name
local out=$(LC_ALL=C zfiles 2>&1)
out=${out//$'\e'\[[0-9;]#m/}
local -a lines=("${(@f)out}")
assert_eq "${#lines}" "6" "zfiles: one line per file and a total"
assert_eq "${lines[-1]##* }" "total" "zfiles ends with the total"
assert_eq "${${lines[-1]% ms*}##* }" "91.25" "zfiles total: the startup files only"
local info=$(LC_ALL=C ZDOTDIR=$REPO_DIR ZCONFDIR=/nonexistent zconfig info --raw 2>&1)
local -a found=(${(M)${(f)info}:#startup: *})
assert_eq "${found[1]#startup: }" "${${lines[-1]% ms*}##* } ms" "zfiles total and info startup agree"
# Each " ms" stands in the same column, the total too
local -a columns=()
local line
for line in $lines; do
    columns+=(${(m)#${line%% ms*}})
done
columns=(${(u)columns})
assert_eq "${#columns}" "1" "zfiles: the time column is aligned"
local -a long=(${(M)lines:#*   zsh-history-substring-search.plugin.zsh  30.00 ms  p*})
assert_eq "${#long}" "1" "zfiles: a long name keeps two spaces before the time"

## zfiles and info format numbers as the locale does
if [[ -n $comma_locale ]]; then
    out=$(LC_ALL=$comma_locale zfiles 2>&1)
    out=${out//$'\e'\[[0-9;]#m/}
    assert_eq "${${${(f)out}[-1]% ms*}##* }" "91,25" "zfiles total in a comma locale"
    info=$(LC_ALL=$comma_locale ZDOTDIR=$REPO_DIR ZCONFDIR=/nonexistent zconfig info 2>&1)
    found=(${(M)${(f)info}:#  startup *})
    assert_eq "${found[1]#  startup  }" "91,25 ms" "info startup in a comma locale"
    info=$(LC_ALL=$comma_locale ZDOTDIR=$REPO_DIR ZCONFDIR=/nonexistent zconfig info --raw 2>&1)
    found=(${(M)${(f)info}:#startup: *})
    assert_eq "${found[1]#startup: }" "91.25 ms" "info --raw startup: a dot in every locale"
else
    print -r -- "SKIP [$T_FILE] no locale with a decimal comma"
fi

unset ZFILES ZFILES_TIME ZFILES_START ZFILES_ORDER
