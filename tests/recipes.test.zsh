# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for recipes/*.kdl and lib/recipes.zsh with the real dasel: the KDL syntax,
# and how dasel converts it. Skipped without dasel, except in CI, which installs it.

if (( ! ${+commands[dasel]} )); then
    [[ -n ${CI:-} ]] && assert_eq "missing" "installed" "dasel in CI"
    print -r -- "SKIP [recipes.test.zsh] no dasel"
    return 0
fi

local sandbox=$(mktemp -d)
sandbox=${sandbox:A}
fpath=($REPO_DIR/functions $fpath)
autoload -Uz zapp
unset ZSH_RECIPES_DIR
export ZCONFDIR=$sandbox/zconf

## Every recipe of zconfig is valid, alone and together
local file out
local -A recipe=()
for file in $REPO_DIR/recipes/*.kdl; do
    out=$(zapp verify ${file:t:r} 2>&1)
    assert_eq "$status" 0 "zapp verify ${file:t:r}: $out"
done
assert_ok zapp verify

## A recipe with every field, as in docs/ZAPP.md, and values of the os node
# Usage: _rc_read <id> <KDL>
_rc_read() {
    print -r -- "$2" > $sandbox/$1.kdl
    read_recipe $sandbox/$1.kdl
}
local doc=$(cat $REPO_DIR/docs/ZAPP.md)
doc=${${doc#*\`\`\`kdl$'\n'}%%\`\`\`*}
assert_ok _rc_read example "$doc"
_rc_read example "$doc"
assert_eq "${recipe[os]}" "macos linux" "several systems"
assert_eq "${recipe[package]}|${recipe[link.1.source]}|${recipe[run.count]}" "example-package|example/themes|2" "fields"
_rc_read one $'recipe id="one" schema=1 {\n    name "One"\n    os "macos"\n    config auto=#false\n}'
assert_eq "$status:${recipe[os]}:${recipe[config.auto]}" "0:macos:0" "one system"
_rc_read one $'recipe id="one" schema=1 {\n    name "One"\n    os "macos" "beos"\n    comand "x"\n    install "one"\n}'
assert_eq "$status" 1 "mistakes"
assert_eq "${(F)reply}" "Unexpected value: recipe.install
Unknown field: recipe.comand
Unsupported recipe.os: 'beos' (macos or linux)" "mistakes (messages)"
_rc_read one 'recipe id="one" {'
assert_eq "$status:$reply" "1:Invalid KDL syntax" "KDL syntax"

## The template of the user's recipes is valid
create_user_file recipe micro >/dev/null
assert_ok read_recipe $ZCONFDIR/recipes/micro.kdl
assert_ok zapp verify micro

rm -rf $sandbox
