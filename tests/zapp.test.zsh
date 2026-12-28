# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for zapp link and unlink (functions/zapp): links through ~/.dotfiles, and
# files of the repository that must never change. Runs with a throw-away HOME and
# a stub of dasel, so it needs no other program and never skips.

local sandbox=$(mktemp -d)
sandbox=${sandbox:A}
export HOME=$sandbox/home
fpath=($REPO_DIR/functions $fpath)
autoload -Uz zapp lns

## The stub: a recipe of the test has a line "<selector> <JSON value>" for every
## value, instead of KDL; without a selector it only checks the syntax
local stubs=$sandbox/stubs
mkdir -p $stubs $sandbox/recipes
print -r -- '#!/bin/sh
test -z "$5" && exit 0
while read -r selector value; do
    test "$selector" = "$5" && { printf "%s\n" "$value"; exit 0; }
done
exit 1' > $stubs/dasel
chmod +x $stubs/dasel
path=($stubs $path)
rehash
export ZSH_RECIPES_DIR=$sandbox/recipes

# Usage: _za_recipe <id> <line>...
_za_recipe() {
    print -rl -- "recipe.id \"$1\"" 'recipe.schema 1' "recipe.name \"$1\"" "${@[2,-1]}" > $sandbox/recipes/$1.kdl
}
_za_recipe app
_za_recipe extra 'recipe.config.link {}' 'recipe.config.link.source "app/themes"' \
    'recipe.config.link.target "$XDG_DATA_HOME/app/themes"'
_za_recipe inside 'recipe.config.auto false' 'recipe.config.link {}' 'recipe.config.link.source "app"' \
    'recipe.config.link.target "$DOTSDIR/copy"'
_za_recipe outside 'recipe.config.auto false' 'recipe.config.link {}' 'recipe.config.link.source "../secret"' \
    'recipe.config.link.target "$HOME/x"'
_za_recipe mkdir 'recipe.config.auto false' 'recipe.setup.mkdir {}' 'recipe.setup.mkdir.path "${DOTSDIR}/made"'

# Usage: _za_home <dir|link>
# A new HOME whose ~/.dotfiles is the repository, or a symlink to it; sets repo
_za_home() {
    rm -rf $HOME
    export DOTSDIR=$HOME/.dotfiles CONFDIR=$HOME/.config XDG_CONFIG_HOME=$HOME/.config XDG_DATA_HOME=$HOME/.local/share
    typeset -g repo=$DOTSDIR
    [[ $1 == link ]] && repo=$HOME/repo
    mkdir -p $CONFDIR $repo/app/themes $repo/extra
    print ini > $repo/app/ini
    print theme > $repo/app/themes/dark
    [[ $1 == link ]] && ln -s $repo $DOTSDIR
    return 0
}

# Usage: _za <args>   Runs zapp and prints its output, then its status
_za() {
    local out
    out=$(zapp "$@" 2>&1 </dev/null)
    local -i rc=$status
    print -r -- "$out"
    print -r -- "rc=$rc"
}

# Usage: _za_repo   Every path in the repository with its contents or link target
_za_repo() {
    local file
    for file in $repo/**/*(DN); do
        if [[ -L $file ]]; then print -r -- "$file -> $(readlink $file)"
        elif [[ -d $file ]]; then print -r -- "$file/"
        else print -r -- "$file: $(cat $file)"; fi
    done
}

local kind out before link repo
for kind in dir link; do
    _za_home $kind
    link=$CONFDIR/app
    before=$(_za_repo)

    ## A new link goes through ~/.dotfiles, and a second run changes nothing
    out=$(_za link app)
    assert_eq "${out##*$'\n'}" "rc=0" "$kind: link"
    assert_eq "$(readlink $link)" "$DOTSDIR/app" "$kind: the link goes through ~/.dotfiles"
    assert_eq "$(cat $link/ini)" ini "$kind: the files can be read"
    out=$(_za link app)
    assert_ok eval '[[ $out == *"correctly linked"* ]]'

    ## An additional link
    out=$(_za link extra)
    assert_eq "${out##*$'\n'}" "rc=0" "$kind: additional link"
    assert_eq "$(readlink $XDG_DATA_HOME/app/themes)" "$DOTSDIR/app/themes" "$kind: the additional link"

    ## unlink removes exactly these links
    out=$(_za unlink extra)
    assert_fail test -L $XDG_DATA_HOME/app/themes
    out=$(_za unlink app)
    assert_eq "${out##*$'\n'}" "rc=0" "$kind: unlink"
    assert_fail test -L $link

    ## A link to anything else stays after unlink, and link replaces it
    mkdir -p $HOME/elsewhere
    ln -s $HOME/elsewhere $link
    out=$(_za unlink app)
    assert_eq "$(readlink $link)" "$HOME/elsewhere" "$kind: unlink keeps a foreign link"
    out=$(_za -t link app)
    assert_eq "$(readlink $link)" "$HOME/elsewhere" "$kind: --test changes nothing"
    out=$(_za link app)
    assert_eq "$(readlink $link)" "$DOTSDIR/app" "$kind: link replaces a foreign link"
    rm $link

    ## A real directory is backed up by link, and kept by unlink
    mkdir $link
    print mine > $link/mine
    out=$(_za unlink app)
    assert_eq "$(cat $link/mine)" mine "$kind: unlink keeps a directory"
    out=$(_za link app)
    assert_eq "$(cat $link.bak/mine)" mine "$kind: link backs up a directory"
    assert_eq "$(readlink $link)" "$DOTSDIR/app" "$kind: link after a backup"

    ## Links into the repository, and sources outside it, are refused
    out=$(_za link inside)
    assert_eq "${out##*$'\n'}" "rc=1" "$kind: a link path in the repository"
    out=$(_za link outside)
    assert_eq "${out##*$'\n'}" "rc=1" "$kind: a source outside the repository"
    assert_fail test -L $HOME/x

    ## The same when ~/.config is a link to the repository: its files are not touched
    rm -rf $CONFDIR
    ln -s $repo $CONFDIR
    for out in link unlink; do
        out=$(_za $out app)
        assert_eq "${out##*$'\n'}" "rc=1" "$kind: ~/.config is the repository"
    done
    assert_eq "$(_za_repo)" "$before" "$kind: the repository is untouched"
done

## A direct link, made before ~/.dotfiles was a symlink, is replaced by link
_za_home link
link=$CONFDIR/app
ln -s $repo/app $link
out=$(_za unlink app)
assert_eq "$(readlink $link)" "$repo/app" "unlink keeps a direct link"
out=$(_za link app)
assert_eq "$(readlink $link)" "$DOTSDIR/app" "link replaces a direct link"

## After the repository moves, changing ~/.dotfiles is enough
mv $repo $HOME/moved
ln -sfn $HOME/moved $DOTSDIR
assert_eq "$(cat $link/ini)" ini "an old link works after a move"
out=$(_za link app)
assert_ok eval '[[ $out == *"correctly linked"* ]]'

## Without the repository, or without DOTSDIR, nothing is linked
rm $DOTSDIR $link
out=$(_za link app)
assert_eq "${out##*$'\n'}" "rc=1" "no ~/.dotfiles"
assert_ok eval '[[ $out == *zdotfiles* ]]'
out=$(unset DOTSDIR; _za link app)
assert_eq "${out##*$'\n'}" "rc=1" "DOTSDIR is not set"
assert_ok eval '[[ $out == *"open a new terminal"* ]]'
assert_fail test -L $link
# Nor is a path built from an empty prefix
out=$(unset DOTSDIR; mkdir() { print -r -- "MKDIR $*" }; _za install mkdir)
assert_eq "${out##*$'\n'}" "rc=1" "a path in DOTSDIR when it is not set"
assert_ok eval '[[ $out != *MKDIR* ]]'

rm -rf $sandbox
