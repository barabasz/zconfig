# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Structure checks: lib/ file template, headers, naming; comments, apps/ guards, docs layout

setopt extendedglob

local file name line prev
local -a lines names all_names
for file in $REPO_DIR/lib/*.zsh(N.on); do
    name=${file:t}
    lines=("${(@f)$(<$file)}")
    assert_eq "${lines[1]}" "#!/bin/zsh" "$name: shebang"
    assert_eq "${lines[4]}" "# Shell files tracking - keep at the top" "$name: tracking start comment"
    assert_eq "${lines[5]}" 'zfile_track_start ${0:A}' "$name: tracking start"
    assert_eq "${lines[-2]}" "# Shell files tracking - keep at the end" "$name: tracking end comment"
    assert_eq "${lines[-1]}" 'zfile_track_end ${0:A}' "$name: tracking end"
    assert_eq "${$(tail -c 1 $file | od -An -c)// /}" '\n' "$name: final newline"
    assert_eq "${lines[7]}" "##" "$name: description block"

    # Every function has a comment header with a Usage: line
    prev=""
    for line in $lines; do
        if [[ $line =~ '^([a-zA-Z_][a-zA-Z0-9_]*)\(\) \{' ]]; then
            all_names+=($match[1])
            [[ $prev == "#"* ]] || assert_eq "no header" "header" "$name: ${match[1]} has a comment header"
        fi
        prev=$line
    done
done

## No forbidden constructs in zsh code (docs/ZSH.md); comment lines are skipped
local forbidden='(^|[[:space:]])local[^#]*[[:space:]]path([[:space:]=]|$)'
forbidden+='|[[:space:]]-(eq|ne|lt|gt|le|ge)[[:space:]]'
forbidden+='|^[[:space:]]*echo[[:space:]]'
forbidden+='|\$\?|\$#([^a-zA-Z{]|$)'
forbidden+='|(^[[:space:]]*|if |&& |\|\| |; )\[ '
local -a violations=()
local -i n
for file in $REPO_DIR/{lib,inc,apps}/*.zsh(N.) $REPO_DIR/functions/^*.zwc(N.) \
            $REPO_DIR/tests/^structure.test.zsh(N.) $REPO_DIR/.z(shenv|shrc|profile|login|logout)(N.); do
    n=0
    for line in "${(@f)$(<$file)}"; do
        (( n++ ))
        [[ $line == [[:space:]]#\#* ]] && continue
        [[ $line =~ $forbidden ]] && violations+=("${file:t}:$n")
    done
done
assert_eq "${violations[*]}" "" "forbidden constructs"

## Text with colors is printed by lib/print.zsh, which knows where they are allowed
# (docs/ZSH.md#colors). fn.zsh cleans its whole help at once, and zdemo is a toy.
violations=()
for file in $REPO_DIR/{lib,inc,apps,plugins}/*.zsh~*/(print|fn).zsh(N.) $REPO_DIR/functions/^(*.zwc|zdemo)(N.) \
            $REPO_DIR/templates/user/**/*(N.) $REPO_DIR/.z(shenv|shrc|profile|login|logout)(N.); do
    n=0
    for line in "${(@f)$(cat $file)}"; do
        (( n++ ))
        [[ $line == [[:space:]]#\#* ]] && continue
        [[ $line =~ '(^|[[:space:];{(&|])(print|printf)[[:space:]].*\$(\{?[rgybpcwx]([^a-zA-Z0-9_]|$)|\{?ICO_)' ||
           $line =~ '(^|[[:space:];{(&|])(print|printf|echotc)[[:space:]].*(\\033|\\e\[[0-9;]*m)' ]] &&
            violations+=("${file:t}:$n")
    done
done
assert_eq "${violations[*]}" "" "colors printed without printc"

## Each public function has a Usage: line in its header
local -a no_usage=()
for file in $REPO_DIR/lib/*.zsh(N.); do
    lines=("${(@f)$(<$file)}")
    local -i i
    for (( i = 1; i <= ${#lines}; i++ )); do
        [[ ${lines[i]} =~ '^([a-z][a-zA-Z0-9_]*)\(\) \{' ]] || continue
        local -i j=$(( i - 1 ))
        local found=0
        while (( j > 0 )) && [[ ${lines[j]} == "#"* ]]; do
            [[ ${lines[j]} == "# Usage:"* ]] && found=1
            (( j-- ))
        done
        (( found )) || no_usage+=("${file:t}:${match[1]}")
    done
done
assert_eq "${no_usage[*]}" "" "functions without Usage:"

## Every function and alias has a description, which zman and zalias show
fpath=($REPO_DIR/functions $fpath)
autoload -Uz zman
local -a undescribed=()
for line in ${${(f)"$(zman)"}[2,-2]}; do
    [[ $line == [^[:space:]]##[[:space:]]##[^[:space:]]##[[:space:]]##[^[:space:]]* ]] || undescribed+=(${line%%[[:space:]]*})
done
get_alias_defs $REPO_DIR/inc/aliases.zsh $REPO_DIR/apps/*.zsh >/dev/null
assert_eq "$(( ${#reply} > 7 * 40 ))" 1 "aliases found"
for (( i = 1; i <= ${#reply}; i += 7 )); do
    [[ -n ${reply[i+6]} ]] || undescribed+=("alias ${reply[i+4]}")
done
assert_eq "${undescribed[*]}" "" "functions and aliases without a description"

## Both dates of a command are optional, but modified is not before created
# Each can be only a year, so the common part is compared
local -a wrong_dates=()
local created modified
for file in $REPO_DIR/functions/^*.zwc(N.); do
    created="" modified=""
    for line in "${(@f)$(<$file)}"; do
        [[ $line =~ '^ *\[created\]="([^"]*)"' ]] && created=$match[1]
        [[ $line =~ '^ *\[modified\]="([^"]*)"' ]] && modified=$match[1]
        [[ $line == ")" ]] && break
    done
    [[ -n $created && -n $modified ]] || continue
    [[ ${modified[1,${#created}]} < ${created[1,${#modified}]} ]] && wrong_dates+=(${file:t})
done
assert_eq "${wrong_dates[*]}" "" "commands modified before they were created"

## Commands declare what _fn_init reads and fills: zsh can't tell whose variables they are
local -a undeclared_fn=()
for file in $REPO_DIR/functions/^*.zwc(N.) $REPO_DIR/templates/user/function*(N.); do
    lines=("${(@f)$(<$file)}")
    [[ -n ${(M)lines:#local -A _fn=*} && -n ${(M)lines:#local -A opts=\(\) args=\(\)*} ]] || undeclared_fn+=(${file:t})
done
assert_eq "${undeclared_fn[*]}" "" "commands without local _fn, opts and args"

## No function is defined in two lib files
assert_eq "${(j: :)${(@)all_names:#_*}}" "${(j: :)${(@u)${(@)all_names:#_*}}}" "duplicate function names"

## Every code file carries the license header
local -a no_header=()
for file in $REPO_DIR/{lib,inc,apps,tests}/*.zsh(N.) $REPO_DIR/plugins/*.zsh(N.) $REPO_DIR/functions/^*.zwc(N.); do
    [[ "$(<$file)" == *"# Part of zconfig · https://github.com/barabasz/zconfig · MIT License"* ]] || no_header+=(${file:t})
done
assert_eq "${no_header[*]}" "" "files without license header"

## Section comments use '## Title', not banners (docs/ZSH.md)
local -a banners=()
for file in $REPO_DIR/{lib,inc,apps}/*.zsh(N.) $REPO_DIR/functions/^*.zwc(N.) $REPO_DIR/install.sh; do
    for line in "${(@f)$(<$file)}"; do
        [[ $line == [[:space:]]#\#[[:space:]]#(---|===)* ]] && banners+=(${file:t})
    done
done
assert_eq "${banners[*]}" "" "files with banner comments"

## In apps/, guards come before tracking: a guard after zfile_track_start
## would leave the file marked as still loading
local -a late_guards=()
local -i tracking
for file in $REPO_DIR/apps/*.zsh(N.); do
    tracking=0
    for line in "${(@f)$(<$file)}"; do
        [[ $line == zfile_track_start* ]] && tracking=1
        (( tracking )) && [[ $line == [^[:space:]\#]*"|| return"* ]] && late_guards+=(${file:t})
    done
done
assert_eq "${late_guards[*]}" "" "apps with a guard after tracking start"

## templates/ is not linted like code: its files are copied into $ZCONFDIR by
## zconfig, nothing loads them, and they have no license header or tracking.
## They only have to point to the documentation (their syntax: zconfig.test.zsh).
local -a no_doc_link=()
for file in $REPO_DIR/templates/user/*(N.); do
    [[ "$(<$file)" == *"See: zdoc user, or https://github.com/barabasz/zconfig/blob/main/docs/USER.md#"* ]] ||
        no_doc_link+=(${file:t})
done
assert_eq "${no_doc_link[*]}" "" "templates without a link to docs/USER.md"
local -a templates=($REPO_DIR/templates/user/*(N.:t))
assert_eq "${(oj: :)templates}" \
    "app.zsh function function-full lib.zsh recipe.kdl zconfig.zsh zlogin.zsh zlogout.zsh zshenv.zsh zshrc.zsh" "templates of user files"

## Only README.md and CLAUDE.md live in the root; all other docs are in docs/
local -a root_docs=($REPO_DIR/*.md(N.:t))
assert_eq "${(oj: :)root_docs}" "CLAUDE.md README.md" "markdown files in root"

## Every file in docs/ is listed in README.md and in zdoc
local readme=$(<$REPO_DIR/README.md) zdoc_src=$(<$REPO_DIR/functions/zdoc)
for file in $REPO_DIR/docs/*.md(N.); do
    [[ $readme == *"(docs/${file:t})"* ]] || assert_eq "missing" "listed" "README.md lists ${file:t}"
    [[ $zdoc_src == *"\"docs/${file:t}:"* ]] || assert_eq "missing" "listed" "zdoc lists ${file:t}"
done

## functions/ and lib/ must not declare locals that shadow zsh special hashes
## (zhelp had `local -A commands`, which hid $commands from is_installed/get_local_ip)
# Usage: _shadowing <file>   Prints such lines; elements of an array are no names
_shadowing() {
    local line
    for line in "${(@f)$(cat $1)}"; do
        [[ ${line%%\(*} == [[:space:]]#(local|typeset)[[:space:]](|*[[:space:]])(commands|functions|aliases|options|parameters|builtins|modules)([[:space:]=]*|) ]] &&
            print -r -- "${1:t}: $line"
    done
}
local sample=$(mktemp)
print -r -- 'local -A commands=(a b)' > $sample
assert_eq "${$(_shadowing $sample)#*: }" "local -A commands=(a b)" "the check finds a shadowed hash"
print -r -- 'local -A dirs=(function functions app apps)' > $sample
assert_eq "$(_shadowing $sample)" "" "the check ignores elements of an array"
rm -f $sample
local -a shadow=()
for file in $REPO_DIR/functions/*~*.zwc(.) $REPO_DIR/lib/*.zsh; do
    shadow+=(${(f)"$(_shadowing $file)"})
done
assert_eq "${(j:|:)shadow}" "" "no local commands/functions/... in functions/ and lib/"
