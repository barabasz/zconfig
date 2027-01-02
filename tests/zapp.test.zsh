# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for zapp (functions/zapp) with lib/recipes.zsh: links through ~/.dotfiles and
# files of the repository that must never change, packages, platforms, recipes of the
# user, and errors. Runs with a throw-away HOME and stubs of dasel and of the package
# managers, so it installs nothing and never skips. KDL: recipes.test.zsh.

local sandbox=$(mktemp -d)
sandbox=${sandbox:A}
export HOME=$sandbox/home
export ZCONFDIR=$sandbox/zconf
fpath=($REPO_DIR/functions $fpath)
autoload -Uz zapp lns

## Stubs: recipes of the test are JSON, as dasel would convert them from KDL
local stubs=$sandbox/brew/bin
mkdir -p $stubs $sandbox/recipes $sandbox/packages $sandbox/brew/opt
print -r -- '#!/bin/sh
exec cat' > $stubs/dasel
# Packages are files in packages/<manager>/, and every change is logged
print -r -- '#!/bin/sh
dir=$STUB_DIR/packages/brew; kind=formula; command=$1; shift; name=""
for arg in "$@"; do
    case $arg in
        --cask) dir=$STUB_DIR/packages/cask; kind=cask ;;
        -*) ;;
        *) name=$arg ;;
    esac
done
mkdir -p "$dir"
case $command in
    list)
        printf "%s\\n" "list $kind $name" >> "$STUB_DIR/queries"
        if test -n "$name"; then test -e "$dir/$name"; else ls "$dir"; fi ;;
    *)
        printf "%s\\n" "brew $command $kind $name" >> "$STUB_DIR/log"
        test -e "$STUB_DIR/fail" && { printf "brew broke\\n"; exit 1; }
        case $command in
            install) : > "$dir/$name" ;;
            uninstall) rm -f "$dir/$name" ;;
        esac ;;
esac' > $stubs/brew
print -r -- '#!/bin/sh
command=$1; shift
for name in "$@"; do :; done
mkdir -p "$STUB_DIR/packages/apt"
printf "%s\\n" "apt $command $name" >> "$STUB_DIR/log"
case "$command $*" in
    *--only-upgrade*) ;;
    install*) : > "$STUB_DIR/packages/apt/$name" ;;
    remove*) rm -f "$STUB_DIR/packages/apt/$name" ;;
esac' > $stubs/apt-get
print -r -- '#!/bin/sh
for name in "$@"; do :; done
case $name in
    -*) for file in "$STUB_DIR"/packages/apt/*; do test -e "$file" && printf "install ok installed|%s\\n" "${file##*/}"; done; : ;;
    *) test -e "$STUB_DIR/packages/apt/$name" && printf "install ok installed" ;;
esac' > $stubs/dpkg-query
print -r -- '#!/bin/sh
exec "$@"' > $stubs/sudo
print -r -- '#!/bin/sh
test "$2" = known && printf "Package: known\\n"' > $stubs/apt-cache
chmod +x $stubs/*
export STUB_DIR=$sandbox
path=($stubs /usr/bin /bin)
rehash
export ZSH_RECIPES_DIR=$sandbox/recipes

# The system of the test, whatever the real one is
typeset -g test_os=macos
is_macos() { [[ $test_os == macos ]] }
is_linux() { [[ $test_os == linux ]] }

# Usage: _za_recipe <id> [<JSON fields>]   A recipe of zconfig
_za_recipe() {
    print -r -- "{\"recipe\": {\"id\": \"$1\", \"schema\": 1, \"name\": \"Name $1\"${2:+, $2}}}" > $sandbox/recipes/$1.kdl
}
# Usage: _za_bundle <id> <JSON fields> <included id>...
_za_bundle() {
    local -a items=()
    local id
    for id in "${@[3,-1]}"; do items+=("{\"id\": \"$id\"}"); done
    print -r -- "{\"bundle\": {\"id\": \"$1\", \"schema\": 1${2:+, $2}, \"include\": [${(j:, :)items}]}}" > $sandbox/recipes/$1.kdl
}
# Usage: _za_mine <id>   Moves a recipe to those of the user
_za_mine() {
    mkdir -p $ZCONFDIR/recipes
    mv $sandbox/recipes/$1.kdl $ZCONFDIR/recipes/$1.kdl
}
# Usage: _has <text> <part>...
_has() {
    local text=$1 part
    shift
    for part in "$@"; do
        [[ $text == *"$part"* ]] || { print -r -- "missing: $part"; return 1 }
    done
}
# Usage: _za_log   The changes made by package managers since the last call
_za_log() {
    [[ -e $sandbox/log ]] && print -r -- "${(j:; :)${(f)"$(cat $sandbox/log)"}}"
    rm -f $sandbox/log
}
_za_recipe app
_za_recipe extra '"config": {"link": {"source": "app/themes", "target": "$XDG_DATA_HOME/app/themes"}}'
_za_recipe inside '"config": {"auto": false, "link": {"source": "app", "target": "$DOTSDIR/copy"}}'
_za_recipe outside '"config": {"auto": false, "link": {"source": "../secret", "target": "$HOME/x"}}'
_za_recipe mkdir '"config": {"auto": false}, "setup": {"mkdir": {"path": "${DOTSDIR}/made"}}'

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

## Nothing to link is an error, and an existing link is not
_za_home dir
_za_recipe nodots
_za_recipe noconf '"config": {"auto": false}'
out=$(_za link nodots)
assert_eq "${out##*$'\n'}" "rc=1" "link without a configuration in the dotfiles"
assert_ok _has "$out" "Nothing to link: there is no $DOTSDIR/nodots"
assert_fail test -L $CONFDIR/nodots
out=$(_za link noconf)
assert_eq "${out##*$'\n'}" "rc=1" "link of a recipe without configuration"
assert_ok _has "$out" "Nothing to link: the recipe noconf manages no configuration"
_za link app >/dev/null
out=$(_za link app)
assert_eq "${out##*$'\n'}" "rc=0" "an existing link is a success"
# A bundle skips such elements, unless there are no others
_za_bundle some '"name": "Some"' nodots app noconf
_za_bundle none '"name": "None"' nodots noconf
out=$(_za link some)
assert_eq "${out##*$'\n'}" "rc=0" "a bundle with something to link"
assert_ok _has "$out" "Skipped: nodots (nothing to link), noconf (nothing to link)"
out=$(_za link none)
assert_eq "${out##*$'\n'}" "rc=1" "a bundle with nothing to link"

## Packages: install, upgrade and remove with Homebrew
_za_log >/dev/null
_za_recipe pkg '"command": "sh", "install": {"package": "pkg"}'
_za_recipe app1 '"install": {"package": "app1", "type": "cask"}'
out=$(_za -t install pkg)
assert_ok _has "$out" "would install with brew: pkg" "no changes were made"
assert_eq "$(_za_log)" "" "--test installs nothing"
out=$(_za upgrade pkg)
assert_eq "${out##*$'\n'}" "rc=1" "upgrade of a missing application"
assert_ok _has "$out" "is not installed with brew" "zapp install pkg"
out=$(_za install pkg)
assert_eq "${out##*$'\n'}" "rc=0" "install"
assert_eq "$(_za_log)" "brew install formula pkg" "install (log)"
out=$(_za install pkg)
assert_eq "$(_za_log)" "" "an installed package is left alone"
out=$(_za -t upgrade pkg)
assert_ok _has "$out" "would upgrade with brew: pkg"
assert_eq "$(_za_log)" "" "--test upgrades nothing"
out=$(_za upgrade pkg)
assert_eq "${out##*$'\n'}:$(_za_log)" "rc=0:brew upgrade formula pkg" "upgrade"
out=$(_za -q upgrade pkg)
assert_eq "${out#$'\n'}:$(_za_log)" "rc=0:brew upgrade formula pkg" "upgrade --quiet prints nothing"
out=$(_za install app1)
assert_eq "$(_za_log)" "brew install cask app1" "a cask"
_za_bundle pkgs '"name": "Packages"' pkg nodots app1 other
_za_recipe other '"install": {"package": "other"}'
out=$(_za upgrade pkgs)
assert_eq "${out##*$'\n'}:$(_za_log)" "rc=0:brew upgrade formula pkg; brew upgrade cask app1" "upgrade of a bundle"
assert_ok _has "$out" "Skipped: nodots (no package), other (not installed)"
out=$(_za remove pkg)
assert_eq "${out##*$'\n'}:$(_za_log)" "rc=0:brew uninstall formula pkg" "remove"
out=$(_za upgrade nodots)
assert_eq "${out##*$'\n'}" "rc=1" "upgrade of a recipe without a package"
# A failure always has a message
: > $sandbox/fail
out=$(_za -q install pkg)
assert_eq "${out##*$'\n'}" "rc=1" "a failed installation"
assert_ok _has "$out" "brew broke" "could not be installed with brew"
rm $sandbox/fail
_za_log >/dev/null

## Without the package manager
mv $stubs/brew $sandbox/brew.off
rehash
local cmd
for cmd in install upgrade remove; do
    out=$(_za $cmd pkg)
    assert_eq "${out##*$'\n'}" "rc=1" "$cmd without Homebrew"
    assert_ok _has "$out" "Homebrew is not available, so pkg cannot be"
done
_za_recipe py '"install": {"package": "py", "method": "pipx"}'
out=$(VENVDIR=$sandbox/none _za install py)
assert_eq "${out##*$'\n'}" "rc=1" "install without pipx"
assert_ok _has "$out" "pipx is not available"
mv $sandbox/brew.off $stubs/brew
rehash

## Platforms
_za_recipe mac '"os": "macos", "install": {"package": "mac"}'
_za_recipe lin '"os": "linux", "install": {"package": "lin"}'
_za_recipe both '"os": {"$args": ["macos", "linux"]}, "install": {"package": "both"}'
_za_recipe needs '"dependencies": {"install": {"id": "lin"}}, "install": {"package": "needs"}'
_za_recipe wants '"extras": {"install": [{"id": "lin"}, {"id": "loose"}]}, "install": {"package": "wants"}'
_za_bundle mixed '"name": "Mixed"' mac lin both
for test_os cmd in macos lin linux mac; do
    for out in install remove link unlink upgrade; do
        for kind in "" -t; do
            before=$out
            out=$(_za $kind $out $cmd)
            assert_eq "${out##*$'\n'}" "rc=1" "$before $kind $cmd on $test_os"
            assert_ok _has "$out" "Name $cmd is available only on"
            out=$before
        done
    done
    assert_eq "$(_za_log)" "" "nothing changes on another system"
    for out in show verify; do
        assert_ok eval "[[ \"\$(_za $out $cmd)\" == *' only'*rc=0 ]]"
    done
done
test_os=macos
out=$(_za install mixed)
assert_eq "${out##*$'\n'}:$(_za_log)" "rc=0:brew install formula mac; brew install formula both" "a bundle skips another system"
assert_ok _has "$out" "Skipped: lin (Linux only)"
out=$(_za install needs)
assert_eq "${out##*$'\n'}:$(_za_log)" "rc=1:" "a dependency for another system"
assert_ok _has "$out" "Name lin is available only on Linux"
out=$(_za install wants)
assert_eq "${out##*$'\n'}:$(_za_log)" "rc=0:brew install formula wants; brew install formula loose" "extras for another system"
test_os=linux
out=$(_za install mixed)
assert_eq "$(_za_log)" "brew install formula lin" "the same bundle on Linux"

## The manager and the name of the package
_za_recipe two '"install": {"package": "two-brew", "apt": "two-apt"}'
out=$(_za install two)
assert_eq "${out##*$'\n'}:$(_za_log)" "rc=0:apt install two-apt" "Linux: apt, with its name"
out=$(_za upgrade two; _za remove two)
assert_eq "$(_za_log)" "apt install two-apt; apt remove two-apt" "Linux: upgrade and remove with apt"
out=$(_za --brew install two)
assert_eq "$(_za_log)" "brew install formula two-brew" "Linux: --brew"
out=$(_za install two)
assert_eq "${out##*$'\n'}:$(_za_log)" "rc=0:" "Linux: no second copy next to the one of Homebrew"
out=$(_za upgrade two; _za remove two)
assert_eq "$(_za_log)" "brew upgrade formula two-brew; brew uninstall formula two-brew" "Linux: the manager that has it"
_za --brew install two >/dev/null
out=$(_za --apt install two)
assert_eq "$(_za_log)" "brew install formula two-brew; apt install two-apt" "--apt turns that off"
out=$(_za --apt install other)
assert_eq "$(_za_log)" "apt install other" "--apt without an apt name"
test_os=macos
rm -rf $sandbox/packages
out=$(_za install two)
assert_eq "$(_za_log)" "brew install formula two-brew" "macOS: always brew"
out=$(_za --apt install two)
assert_eq "${out##*$'\n'}" "rc=2" "macOS: --apt"
out=$(_za -t --apt install app1)
assert_eq "${out##*$'\n'}" "rc=2" "a cask without an apt name cannot use apt"

## A cask on macOS that is an apt package on Linux
_za_recipe gui '"install": {"package": "gui-cask", "type": "cask", "apt": "gui-apt"}'
out=$(_za install gui; _za upgrade gui; _za remove gui)
assert_eq "$(_za_log)" "brew install cask gui-cask; brew upgrade cask gui-cask; brew uninstall cask gui-cask" "macOS: the cask"
out=$(_za show gui)
assert_ok _has "$out" "Method: brew" "Package: gui-cask" "Type: cask" "Linux: apt: gui-apt"
test_os=linux
out=$(_za -t install gui)
assert_ok _has "$out" "would install with apt: gui-apt"
assert_fail _has "$out" "Type: cask"
out=$(_za install gui; _za install gui; _za upgrade gui)
assert_eq "$(_za_log)" "apt install gui-apt; apt install gui-apt" "Linux: apt, with no second installation"
assert_ok _has "$(_za status gui)" "installed (apt)"
out=$(_za remove gui)
assert_eq "${out##*$'\n'}:$(_za_log)" "rc=0:apt remove gui-apt" "Linux: remove with apt"
assert_ok _has "$(_za status gui)" "not installed"
out=$(_za --apt install gui; _za --apt remove gui)
assert_eq "$(_za_log)" "apt install gui-apt; apt remove gui-apt" "Linux: --apt with an apt name"
out=$(_za --brew install gui)
assert_eq "${out##*$'\n'}:$(_za_log)" "rc=0:brew install cask gui-cask" "Linux: --brew installs the cask"
assert_ok _has "$(_za status gui)" "installed (brew)"
out=$(_za install gui)
assert_eq "${out##*$'\n'}:$(_za_log)" "rc=0:" "Linux: no second copy next to the cask"
out=$(_za upgrade gui; _za remove gui)
assert_eq "$(_za_log)" "brew upgrade cask gui-cask; brew uninstall cask gui-cask" "Linux: the installed cask"
out=$(_za --apt install app1)
assert_eq "${out##*$'\n'}:$(_za_log)" "rc=2:" "Linux: --apt with a cask without an apt name"
test_os=macos

## Recipes of the user come first, in every role
_za_recipe dep '"install": {"package": "dep-own"}'
_za_recipe top '"dependencies": {"install": {"id": "dep"}}, "extras": {"install": {"id": "dep2"}}'
_za_recipe dep2 '"install": {"package": "dep2-own"}'
_za_bundle set '"name": "Set"' dep
for name in dep dep2; do
    cp $sandbox/recipes/$name.kdl $sandbox/keep
    _za_recipe $name "\"install\": {\"package\": \"$name-mine\"}"
    _za_mine $name
    mv $sandbox/keep $sandbox/recipes/$name.kdl
done
out=$(_za install top)
assert_eq "$(_za_log)" "brew install formula dep-mine; brew install formula dep2-mine" "a dependency and an extra of the user"
rm -rf $sandbox/packages
out=$(_za install set)
assert_eq "$(_za_log)" "brew install formula dep-mine" "an element of a bundle"
out=$(_za remove dep)
assert_eq "$(_za_log)" "brew uninstall formula dep-mine" "directly"
out=$(_za show dep)
assert_ok _has "$out" "Origin: user" "Overrides: the recipe of zconfig" "dep-mine"
out=$(_za show set)
assert_ok _has "$out" "Origin: zconfig"
assert_fail _has "$out" "Overrides"
# A broken one is an error, not a reason to use the one of zconfig
print '{"recipe": {"id": "dep", "schema": 1}}' > $ZCONFDIR/recipes/dep.kdl
out=$(_za install dep)
assert_eq "${out##*$'\n'}:$(_za_log)" "rc=1:" "an invalid recipe of the user"
assert_ok _has "$out" "Invalid recipe" "Missing required property: recipe.name"
out=$(_za install set)
assert_eq "${out##*$'\n'}:$(_za_log)" "rc=1:" "an invalid recipe of the user in a bundle"
ln -sf $sandbox/gone $ZCONFDIR/recipes/dep.kdl
out=$(_za install dep)
assert_eq "${out##*$'\n'}:$(_za_log)" "rc=1:" "a broken link of the user"
rm $ZCONFDIR/recipes/dep.kdl
out=$(_za ../recipes/app install; _za show ../recipes/app)
assert_fail _has "$out" "rc=0"

## Setup: when, and interactive
local runs=$sandbox/runs
_za_recipe app "\"install\": {\"package\": \"app\"}, \"setup\": {\"run\": [
    {\"command\": \"print always >> $runs\"}, {\"command\": \"print new >> $runs\", \"when\": \"new\"},
    {\"command\": \"print linked >> $runs\", \"when\": \"linked\"}]}"
# Usage: _za_runs <args>   The setup items that zapp has run
_za_runs() {
    rm -f $runs
    zapp "$@" >/dev/null 2>&1 </dev/null
    [[ -e $runs ]] && print -r -- ${$(cat $runs)}
}
_za_home dir
assert_eq "$(_za_runs -t install app)" "" "setup: --test"
assert_eq "$(_za_runs install app)" "always new linked" "setup: the first installation"
assert_eq "$(_za_runs install app)" "always linked" "setup: installed before"
assert_eq "$(_za_runs link app)" "linked" "setup: link runs only linked"
assert_eq "$(_za_runs unlink app)" "" "setup: unlink"
rm -rf $repo/app
assert_eq "$(_za_runs install app)" "always" "setup: no configuration to link"
assert_eq "$(_za_runs link app)" "" "setup: link without configuration"
# Messages that a command leaves are shown also in quiet mode and for a dependency
_za_recipe warns '"config": {"auto": false}, "setup": {"run": {"command": "setup_warnings=(\"not restored: x\")"}}'
_za_recipe parent '"config": {"auto": false}, "dependencies": {"install": {"id": "warns"}}'
assert_eq "$(_za -q install warns | grep -c "not restored: x")" 1 "setup: a warning in quiet mode"
assert_eq "$(_za install parent | grep -c "not restored: x")" 1 "setup: a warning of a dependency"
_za_recipe ask "\"config\": {\"auto\": false}, \"setup\": {\"run\": {\"label\": \"Log in\", \"interactive\": true,
    \"command\": \"print QUESTION; read -r answer; print got \$answer > $runs\"}}"
_za_bundle asks '"name": "Asks"' ask
rm -f $runs
out=$(_za install ask)
assert_eq "${out##*$'\n'}" "rc=0" "an interactive command without a terminal"
assert_ok _has "$out" "needs a terminal: Log in"
assert_fail test -e $runs
zmodload zsh/zpty
_za_pty() { zapp -q install asks; print "PTY rc=$status" }
zpty -b asks _za_pty
out="" kind=""
if zpty -r asks out '*QUESTION*'; then
    zpty -w asks yes
    zpty -r asks kind '*PTY rc=[0-9]*'
fi
zpty -d asks
assert_ok _has "$out" QUESTION
assert_ok _has "$kind" "PTY rc=0"
assert_eq "$(cat $runs 2>/dev/null)" "got yes" "an interactive command in a quiet bundle uses the terminal"

## list
_za_home dir
print '{"recipe": ' > $sandbox/recipes/bad.kdl
_za_recipe mine '"description": "Something Special"'
_za_mine mine
rm -f $sandbox/queries
out=$(_za list)
assert_eq "${out##*$'\n'}" "rc=0" "list"
local -a rows=(${(f)out}) found
found=(${(M)rows:#mac *zconfig *Name mac \(macOS only\)})
assert_eq "${#found}" 1 "list: a system"
found=(${(M)rows:#dep2 *user *\(overrides zconfig\)})
assert_eq "${#found}" 1 "list: a recipe of the user that overrides one"
found=(${(M)rows:#set *\(bundle\)})
assert_eq "${#found}" 1 "list: a bundle"
assert_ok _has "$out" "invalid, see zapp verify bad"
assert_fail test -e $sandbox/queries
out=$(_za list SPECIAL)
assert_eq "${#${(f)out}}:${out%% *}" "2:mine" "list: a text, in any case"
out=$(_za list nowhere)
assert_eq "${out##*$'\n'}" "rc=1" "list: no match"
rm $sandbox/recipes/bad.kdl

## status
rm -rf $sandbox/packages
mkdir -p $sandbox/packages/{brew,cask,apt} $sandbox/brew/Cellar/real@3/1 $CONFDIR/extra $repo/pkg $HOME/elsewhere
: > $sandbox/packages/brew/real@3
: > $sandbox/packages/brew/app
: > $sandbox/packages/cask/app1
ln -s ../Cellar/real@3/1 $sandbox/brew/opt/real
_za_recipe real '"install": {"package": "real"}, "config": {"auto": false}'
ln -s $HOME/elsewhere $CONFDIR/pkg
_za link app >/dev/null
# Usage: _za_row <output> <id>   The row with single spaces
_za_row() {
    local line=${(M)${(f)1}:#$2 *}
    print -r -- ${=line}
}
rm -f $sandbox/queries
out=$(_za status)
assert_eq "${out##*$'\n'}" "rc=0" "status"
assert_eq "$(_za_row "$out" real)" "real installed (brew) no configuration" "status: an alias of a formula"
assert_eq "$(_za_row "$out" app1)" "app1 installed (brew) not in dotfiles: ~/.dotfiles/app1" "status: a cask"
assert_eq "$(_za_row "$out" pkg)" "pkg installed (not by brew) other link: ~/.config/pkg → ~/elsewhere" "status: a foreign link"
assert_eq "$(_za_row "$out" extra)" "extra no package not linked, directory in place: ~/.config/extra" "status: a directory in place"
assert_ok _has "$out" "not linked: ~/.local/share/app/themes" "Skipped: lin (Linux only)"
assert_eq "$(sort $sandbox/queries)" $'list cask \nlist formula ' "status asks each manager once"
out=$(_za status some)
assert_eq "${#${(f)out}}" 4 "status of a bundle: its elements"
rm -rf $DOTSDIR
out=$(_za status app)
assert_eq "$(_za_row "$out" app)" "app installed (brew) no dotfiles" "status without the dotfiles"
_za_home dir
test_os=linux
: > $sandbox/packages/apt/two-apt
out=$(_za status two)
assert_eq "$(_za_row "$out" two)" "two installed (apt) not in dotfiles: ~/.dotfiles/two" "status: apt"
rm $sandbox/packages/apt/two-apt
: > $sandbox/packages/brew/two-brew
out=$(_za status two)
assert_eq "$(_za_row "$out" two)" "two installed (brew) not in dotfiles: ~/.dotfiles/two" "status: the other manager"
test_os=macos

## A missing recipe
_za_log >/dev/null
out=$(_za install instal)
assert_eq "${out##*$'\n'}:$(_za_log)" "rc=1:" "no recipe"
assert_ok _has "$out" "No recipe instal" "brew install instal" "zconfig recipe instal"
assert_fail _has "$out" "apt install"
out=$(_za install nodot)
assert_ok _has "$out" "Did you mean zapp install nodots?"
out=$(_za link nodot)
assert_ok _has "$out" "Did you mean zapp link nodots?" "zapp list"
assert_fail _has "$out" "brew install"
test_os=linux
out=$(_za install known)
assert_ok _has "$out" "brew install known" "sudo apt install known"
out=$(_za install unknown1)
assert_ok _has "$out" "brew install unknown1"
assert_fail _has "$out" "apt install"
test_os=macos
assert_eq "$(_za_log)" "" "hints run nothing"

## Arguments
for cmd in install upgrade remove link unlink show; do
    out=$(_za $cmd)
    assert_eq "${out##*$'\n'}" "rc=2" "$cmd without a recipe"
    assert_ok _has "$out" "needs a recipe"
done
for cmd in list status verify; do
    out=$(_za -t $cmd)
    assert_eq "${out##*$'\n'}" "rc=2" "--test with $cmd"
done
out=$(_za foo app)
assert_eq "${out##*$'\n'}" "rc=2" "an unknown action"
assert_ok _has "$out" "Use one of: install, upgrade, remove, link"

## verify finds every mistake, with the name of the field
out=$(_za verify)
assert_ok _has "$out" "rc=0" "recipes are valid"
# Usage: _za_wrong <JSON fields> <message>...
_za_wrong() {
    _za_recipe wrong "$1"
    out=$(_za verify wrong)
    assert_eq "${out##*$'\n'}" "rc=1" "verify: $1"
    assert_ok _has "$out" "${@[2,-1]}"
}
_za_wrong '"comand": "x"' "Unknown field: recipe.comand"
_za_wrong '"install": {"pakage": "x"}' "Unknown field: recipe.install.pakage" "Missing required property: recipe.install.package"
_za_wrong '"install": null' "Missing required property: recipe.install.package"
_za_wrong '"install": {"package": "x", "$args": ["y"]}' "Unexpected value: recipe.install"
_za_wrong '"install": [{"package": "x"}, {"package": "y"}]' "Given more than once: recipe.install"
_za_wrong '"install": {"package": "x", "method": "npm"}' "Unsupported recipe.install.method: 'npm'"
_za_wrong '"install": {"package": "x", "apt": "y", "method": "apt"}' "recipe.install.apt cannot be used"
_za_wrong '"install": {"package": "x", "apt": "y", "method": "pipx"}' "recipe.install.apt cannot be used"
_za_wrong '"install": {"package": "x", "type": "cask", "method": "apt"}' "recipe.install.type works only with method brew"
_za_wrong '"install": {"package": "x", "apt": "y", "type": "cask", "method": "pipx"}' "recipe.install.apt cannot be used"
_za_recipe wrong '"install": {"package": "x", "apt": "y", "type": "cask"}'
assert_ok _has "$(_za verify wrong)" "rc=0"
_za_wrong '"os": "windows"' "Unsupported recipe.os: 'windows'"
_za_wrong '"os": {"$args": ["macos", "bsd"]}' "Unsupported recipe.os: 'bsd'"
_za_wrong '"os": null' "Unsupported recipe.os"
_za_wrong '"config": {"auto": "no"}' "Invalid recipe.config.auto"
_za_wrong '"config": {"link": [{"source": "a"}, {"target": "b"}]}' "Missing required property: recipe.config.link[1].source"
_za_wrong '"setup": {"run": {"command": "x", "when": "never"}}' "Unsupported recipe.setup.run.when: 'never'"
_za_wrong '"setup": {"run": {"command": "x", "interactive": "yes"}}' "Invalid recipe.setup.run.interactive"
_za_wrong '"dependencies": {"install": {"id": "nowhere"}}' "Unknown recipe in recipe.dependencies: 'nowhere'"
# The other actions refuse such a recipe as well, before any change
_za_recipe wrong '"install": {"package": "x", "tpye": "cask"}'
out=$(_za install wrong)
assert_eq "${out##*$'\n'}:$(_za_log)" "rc=1:" "install of an invalid recipe"
_za_bundle wrong '"name": "Wrong"' app nowhere
out=$(_za verify)
assert_eq "${out##*$'\n'}" "rc=1" "verify of all recipes"
assert_ok _has "$out" "Unknown recipe in bundle.include: 'nowhere'"
_za_recipe wrong '"extras": {"install": {"id": "some-package"}}'
assert_ok _has "$(_za verify wrong)" "rc=0"
print '{"recipe": {"id": "else", "schema": 1, "name": "x"}}' > $sandbox/recipes/wrong.kdl
assert_ok _has "$(_za verify wrong)" "does not match the file name"
print '{"recipe": {"id": "wrong", "schema": 2, "name": "x", "future": 1}}' > $sandbox/recipes/wrong.kdl
out=$(_za verify wrong)
assert_ok _has "$out" "Unsupported schema: 2"
assert_fail _has "$out" future

## A program that writes its default configuration when it runs, as glow does
_za_home dir
autoload -Uz zwhat
mkdir -p $repo/writer
print mine > $repo/writer/writer.yml
print -r -- '#!/bin/sh
dir=${XDG_CONFIG_HOME:-$HOME/.config}/writer
mkdir -p "$dir"
test -e "$dir/writer.yml" || printf "default\n" > "$dir/writer.yml"
printf "writer version 3.1.0\n"' > $stubs/writer
chmod +x $stubs/writer
rehash
_za_recipe writer '"command": "writer", "install": {"package": "writer"}'
mkdir -p $sandbox/packages/brew
: > $sandbox/packages/brew/writer
# Installed, not linked: these do not run it
local action
for action in "-t install" "-t upgrade" upgrade "status"; do
    out=$(_za ${=action} writer)
    assert_eq "${out##*$'\n'}" "rc=0" "$action of an unlinked program"
    assert_fail test -e $CONFDIR/writer
    assert_fail _has "$out" 3.1.0
done
out=$(_za install writer)
assert_eq "${out##*$'\n'}" "rc=0" "install of an unlinked program"
assert_eq "$(readlink $CONFDIR/writer):$(cat $CONFDIR/writer/writer.yml)" "$DOTSDIR/writer:mine" "its configuration is linked"
assert_eq "$(print -rl -- $CONFDIR/writer.bak*(DN))" "" "there was nothing to back up"
assert_ok _has "${out#*Result}" "3.1.0"
assert_fail _has "${out%%Result*}" 3.1.0
assert_ok _has "$(_za upgrade writer)" "3.1.0"
rm -f $sandbox/packages/brew/writer $sandbox/log

## A circle ends with an error
_za_bundle wrong '"name": "Wrong"' round
_za_bundle round '"name": "Round"' wrong
out=$(_za install wrong)
assert_eq "${out##*$'\n'}" "rc=1" "circular bundles"
assert_ok _has "$out" "Circular"

rm -rf $sandbox
