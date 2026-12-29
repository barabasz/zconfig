# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for functions/zdotfiles
# Runs with a throw-away HOME, local repositories and a stub of gh

if ! (( $+commands[git] )); then
    print -r -- "SKIP [$T_FILE] git not installed"
    return 0
fi

local sandbox=$(mktemp -d)
sandbox=${sandbox:A}
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GH_CONFIG_DIR=$sandbox/gh
zmodload zsh/zpty
fpath=($REPO_DIR/functions $fpath)
autoload -Uz zdotfiles zconfig

# Usage: _zd_origin <name> [<file>...]
# A bare repository $sandbox/<name>.git with these files
_zd_origin() {
    local work=$sandbox/work-$1 file
    git init -q $work
    print content > $work/file
    for file in ${@[2,-1]}; do
        mkdir -p $work/${file:h}
        print -r -- "# $file" > $work/$file
    done
    git -C $work add -A
    git -C $work -c user.name=t -c user.email=t@t commit -qm init
    git clone -q --bare $work $sandbox/$1.git
}
_zd_origin plain
_zd_origin full zconfig/zshrc.zsh zconfig/functions/hi mc/ini
_zd_origin other
local plain=$sandbox/plain.git full=$sandbox/full.git other=$sandbox/other.git

# Usage: _zd_home
# A new empty HOME; sets dots and conf to the paths in it
_zd_home() {
    rm -rf $sandbox/home
    HOME=$sandbox/home
    mkdir -p $HOME/.config
    typeset -g dots=$HOME/.dotfiles conf=$HOME/.config/zconfig
    export DOTSDIR=$dots ZCONFDIR=$conf
}

# Usage: _zd <args>
# Runs zdotfiles without a terminal and prints its output, then its status
_zd() {
    local out
    out=$(zdotfiles "$@" 2>&1 </dev/null)
    local -i rc=$status
    print -r -- "$out"
    print -r -- "rc=$rc"
}

# Usage: _zd_tty <answer> <args>
# Runs zdotfiles on a terminal and answers its question, if it asks one
print -r -- "source ${(q)REPO_DIR}/tests/run.zsh --lib-only
fpath=(${(q)REPO_DIR}/functions \$fpath)
autoload -Uz zdotfiles zconfig
export DOTSDIR=\$HOME/.dotfiles ZCONFDIR=\$HOME/.config/zconfig
zdotfiles \"\$@\"
print -r -- \"rc=\$status\"" > $sandbox/run-zdotfiles
_zd_tty() {
    local answer=$1 out="" chunk
    shift
    local -i i asked=0
    zpty zd "HOME=${(q)HOME} zsh -f ${(q)sandbox}/run-zdotfiles ${(j: :)${(q)@}}"
    for (( i = 0; i < 200; i++ )); do
        while zpty -rt zd chunk 2>/dev/null; do
            out+=$chunk
        done
        if (( ! asked )) && [[ $out == *"[y/N]"* ]]; then
            zpty -w -n zd $answer
            asked=1
        fi
        [[ $out == *rc=<->* ]] && break
        zselect -t 5
    done
    zpty -d zd
    print -r -- "${out//$'\r'/}"
}

# Usage: _has <text> <substring>...
_has() {
    local text=$1 part
    shift
    for part; do
        [[ $text == *"$part"* ]] || return 1
    done
}

# Usage: _zd_tree
# Every path under HOME with its type and link target, to see that nothing changed
_zd_tree() {
    local file
    for file in $HOME/**/*(DN); do
        [[ -L $file ]] && print -r -- "$file -> $(readlink $file)" || print -r -- "$file"
    done
}

local out before dots conf

## One argument: ~/.dotfiles is the clone, and only zconfig/ is linked
_zd_home
out=$(_zd $full)
assert_eq "${out##*$'\n'}" "rc=0" "clone succeeds"
assert_eq "$(cat $dots/file)" "content" "the repository is in ~/.dotfiles"
assert_fail test -L $dots
assert_eq "$(readlink $conf)" "$dots/zconfig" "the settings are linked through ~/.dotfiles"
assert_fail test -e $HOME/.config/mc
assert_ok _has "$out" "zapp link <app>"
# The hint about a new terminal: once, on the last line, after the system settings
out=$(rm $conf; _apply_system_settings() { print APPLY }; _zd $full)
assert_eq "${#${(@M)${(@f)out}:#*[Oo]pen a new terminal*}}" 1 "one hint about a new terminal"
assert_ok eval '[[ $out == *APPLY*"Open a new terminal"*"zapp link <app>"*$'"'\\n'"'rc=0 ]]'
# Again: nothing to do
before=$(_zd_tree)
out=$(_zd $full)
assert_eq "${out##*$'\n'}" "rc=0" "running it again succeeds"
assert_ok _has "$out" "already in ~/.dotfiles" "already links to"
assert_eq "$(_zd_tree)" "$before" "running it again changes nothing"

## A repository without settings: the clone only
_zd_home
out=$(_zd $plain)
assert_eq "${out##*$'\n'}" "rc=0" "repository without zconfig/"
assert_ok _has "$out" "no zconfig settings"
assert_fail test -L $conf

## Two arguments: the clone is in the folder, and ~/.dotfiles is a link to it
_zd_home
out=$(cd $HOME && _zd $full "my dots/config")
assert_eq "${out##*$'\n'}" "rc=0" "clone to a folder with a space"
assert_eq "$(readlink $dots)" "$HOME/my dots/config" "~/.dotfiles is an absolute link"
assert_eq "$(readlink $conf)" "$dots/zconfig" "the settings are linked through the link"
assert_eq "$(cat $conf/zshrc.zsh)" "# zconfig/zshrc.zsh" "the settings can be read"
out=$(_zd $full)
assert_eq "${out##*$'\n'}" "rc=0" "without a folder, a link to a clone is accepted"
# An existing clone in the folder is used, also after a run that stopped half-way
_zd_home
git clone -q $full $HOME/config
print local > $HOME/config/mine
out=$(_zd $full $HOME/config)
assert_eq "${out##*$'\n'}" "rc=0" "existing clone in the folder"
assert_eq "$(cat $HOME/config/mine)" "local" "the existing clone is kept"
assert_eq "$(readlink $dots)" "$HOME/config" "the existing clone is linked"
assert_ok test -L $conf

## A relative local path: git stores it as an absolute one
_zd_home
out=$(cd $sandbox/home && _zd ../full.git)
assert_eq "${out##*$'\n'}" "rc=0" "clone from a relative path"
out=$(cd $sandbox && _zd ./full.git)
assert_eq "${out##*$'\n'}" "rc=0" "the same repository by another relative path"

## Anything else in either place is an error, and nothing changes
# Usage: _zd_refused <description> <message> <args>
_zd_refused() {
    before=$(_zd_tree)
    out=$(_zd "${@[3,-1]}")
    assert_eq "${out##*$'\n'}" "rc=1" "$1 is refused"
    assert_ok _has "$out" "$2"
    assert_eq "$(_zd_tree)" "$before" "$1: nothing changed"
}
_zd_home; git clone -q $other $dots
_zd_refused "another repository" "another repository" $full
_zd_refused "another repository, with a folder" "exists" $full $HOME/new
_zd_home; mkdir $dots; print x > $dots/mine
_zd_refused "a plain directory" "not a git repository" $full
_zd_refused "a plain directory, with a folder" "exists" $full $HOME/new
_zd_home; print x > $dots
_zd_refused "a file" "not a git repository" $full
_zd_home; ln -s $HOME/gone $dots
_zd_refused "a broken link" "broken link" $full
_zd_refused "a broken link, with a folder" "broken link" $full $HOME/new
_zd_refused "a broken link to the folder" "broken link" $full $HOME/gone
_zd_home; git clone -q $full $HOME/one; ln -s $HOME/one $dots
_zd_refused "a link to another folder" "is a link to ~/one" $full $HOME/two
_zd_home; mkdir $HOME/folder
_zd_refused "a plain directory as the folder" "not a git repository" $full $HOME/folder
_zd_refused "a folder inside ~/.dotfiles" "inside" $full $dots/sub

## A failed clone reports the reason and leaves nothing
_zd_home
_zd_refused "a missing repository" "Cannot clone" $sandbox/missing
assert_ok _has "$out" "does not exist"
out=$(_zd https://me:s3cr3t@localhost:1/x.git)
assert_eq "${out##*$'\n'}" "rc=1" "unreachable server"
assert_fail _has "$out" s3cr3t

## Existing settings: a question, and a backup
_zd_home
mkdir $conf
print mine > $conf/zshrc.zsh
out=$(_zd $full)
assert_eq "${out##*$'\n'}" "rc=1" "settings are not replaced without a terminal"
assert_ok _has "$out" "repository is ready, but your settings are not linked"
assert_ok test -d $dots/.git
assert_eq "$(cat $conf/zshrc.zsh)" "mine" "settings stay without a terminal"
out=$(_zd_tty n $full)
assert_eq "${out##*rc=}" 1 "settings stay after no"
assert_ok _has "$out" "repository is ready, but your settings are not linked" "zconfig link ~/.dotfiles/zconfig"
assert_fail test -L $conf
out=$(_zd_tty y $full)
assert_eq "${out##*rc=}" 0 "settings are linked after yes"
assert_eq "$(readlink $conf)" "$dots/zconfig" "settings are linked after yes (target)"
local -a backups=($conf.bak-*(N/))
assert_eq "${#backups}:$(cat ${backups[1]}/zshrc.zsh)" "1:mine" "the old settings are in a backup"
# A link past ~/.dotfiles works, so refusing to replace it is no failure
_zd_home; git clone -q $full $HOME/config; ln -s $HOME/config/zconfig $conf
out=$(_zd_tty n $full $HOME/config)
assert_eq "${out##*rc=}" 0 "a direct link stays after no"
assert_ok _has "$out" "still linked, but not through"
out=$(_zd_tty y $full $HOME/config)
assert_eq "$(readlink $conf)" "$dots/zconfig" "a direct link is replaced after yes"

## Settings linked from an existing clone of the same repository: no second clone, no question
_zd_home
git clone -q $full $HOME/config
print local > $HOME/config/mine
ln -s $HOME/config/zconfig $conf
out=$(_zd $full)
assert_eq "${out##*$'\n'}" "rc=0" "the clone of the settings is used"
assert_ok _has "$out" "in ~/config: using it instead of a new one" "Linked ~/.dotfiles → ~/config" \
    "Linked ~/.config/zconfig → ~/.dotfiles/zconfig"
assert_fail _has "$out" Cloning
assert_eq "$(readlink $dots)" "$HOME/config" "~/.dotfiles is a link to that clone"
assert_eq "$(readlink $conf)" "$dots/zconfig" "the settings are linked through ~/.dotfiles"
assert_eq "$(cat $dots/mine)" local "that clone is kept"
before=$(_zd_tree)
out=$(_zd $full)
assert_eq "${out##*$'\n'}:$(_zd_tree)" "rc=0:$before" "the next run changes nothing"

## A clone of another repository is not used, and a refusal says which copy is in use
_zd_home
git clone -q $other $HOME/config
mkdir $HOME/config/zconfig
print mine > $HOME/config/zconfig/zshrc.zsh
ln -s $HOME/config/zconfig $conf
out=$(_zd_tty n $full)
assert_eq "${out##*rc=}" 1 "a clone of another repository"
assert_fail test -L $dots
assert_ok test -d $dots/.git
assert_eq "$(readlink $conf)" "$HOME/config/zconfig" "the link stays after no"
assert_ok _has "$out" "another copy, ~/config/zconfig, and not from ~/.dotfiles, which zupdate updates" \
    "run zconfig link ~/.dotfiles/zconfig"
# The same with ~/.dotfiles next to another clone of the same repository
_zd_home
git clone -q $full $HOME/config
git clone -q $full $dots
ln -s $HOME/config/zconfig $conf
out=$(_zd $full)
assert_eq "${out##*$'\n'}" "rc=1" "two clones, no terminal"
assert_ok _has "$out" "another copy, ~/config/zconfig," "run zconfig link ~/.dotfiles/zconfig"
assert_eq "$(readlink $conf)" "$HOME/config/zconfig" "two clones: the link stays"

## All of ~/.config is a link to ~/.dotfiles: in use already, and the repository is untouched
_zd_home
rmdir $HOME/.config
ln -s $dots $HOME/.config
out=$(_zd $full)
assert_eq "${out##*$'\n'}" "rc=0" "~/.config is a link to ~/.dotfiles"
assert_ok _has "$out" "used from the repository already"
assert_eq "$(git -C $dots status --porcelain)" "" "the repository is untouched"
assert_eq "$(print -rl -- $dots/zconfig*(N:t))" "zconfig" "no backup in the repository"

## Settings in another repository are never moved or replaced
_zd_home
git init -q $HOME/.config
# Not even when there are no settings yet
out=$(_zd $full)
assert_eq "${out##*rc=}" 1 "missing settings in another repository"
assert_ok _has "$out" "would be in another git repository" "zconfig link ~/.dotfiles/zconfig"
assert_fail test -L $conf
assert_eq "$(git -C $HOME/.config status --porcelain)" "" "missing settings: the other repository stays clean"
mkdir $conf
print mine > $conf/zshrc.zsh
out=$(_zd_tty y $full)
assert_eq "${out##*rc=}" 1 "a folder in another repository"
assert_ok _has "$out" "is in a git repository" "yourself"
assert_eq "$(cat $conf/zshrc.zsh)" "mine" "a folder in another repository stays"
rm -r $conf
mkdir $HOME/elsewhere
ln -s $HOME/elsewhere $conf
out=$(_zd_tty y $full)
assert_eq "${out##*rc=}" 1 "a link in another repository"
assert_eq "$(readlink $conf)" "$HOME/elsewhere" "a link in another repository stays"
_zd_home
git init -q $conf
out=$(_zd_tty y $full)
assert_eq "${out##*rc=}" 1 "settings that are a repository"
assert_ok test -d $conf/.git

## ~dots works at once, unless directory hashes are off
_zd_home
assert_eq "$(zdotfiles $full >/dev/null 2>&1; print -r -- ${nameddirs[dots]-none})" "$dots" "~dots in this shell"
assert_eq "$(unhash -d dots 2>/dev/null; ZSH_LOAD_HASHDIRS=0; zdotfiles $full >/dev/null 2>&1; print -r -- ${nameddirs[dots]-none})" "none" "ZSH_LOAD_HASHDIRS=0"
assert_eq "$(INC=$REPO_DIR/inc zsh -fc 'zfile_track_start() { : }; zfile_track_end() { : }
    source $INC/hashdirs.zsh; print -r -- ${nameddirs[dots]-none}')" "$dots" "~dots in a new shell"
assert_eq "$(DOTSDIR=$HOME/none INC=$REPO_DIR/inc zsh -fc 'zfile_track_start() { : }; zfile_track_end() { : }
    source $INC/hashdirs.zsh; print -r -- ${nameddirs[dots]-none}')" "none" "no ~dots without the directory"

## A shell older than DOTSDIR: stop, never use an empty prefix
_zd_home
out=$(unset DOTSDIR; _zd $full)
assert_eq "${out##*$'\n'}" "rc=1" "DOTSDIR is not set"
assert_ok _has "$out" "open a new terminal"

## A private GitHub repository falls back to gh, with a login if needed
local stubs=$sandbox/stubs log=$sandbox/log real_git=$commands[git]
mkdir -p $stubs
# git cannot reach GitHub, and does the rest
print -r -- "#!/bin/sh
case \" \$* \" in
    *\" clone \"*|*\" ls-remote \"*) echo \"git \$*\" >> $log; exit 1 ;;
esac
exec $real_git \"\$@\"" > $stubs/git
# gh is logged in once 'auth login' ran; FAIL names a command that fails
print -r -- "#!/bin/sh
printf '%s\\n' \"gh \$*\" >> $log
test \"\$1 \$2\" = \"\$FAIL\" && exit 1
case \"\$1 \$2\" in
    'auth status') test -e $sandbox/logged-in ;;
    'auth login')  touch $sandbox/logged-in ;;
    'repo clone')  $real_git clone -q $full \"\$4\" && $real_git -C \"\$4\" config remote.origin.url \"\$3\" ;;
esac" > $stubs/gh
chmod +x $stubs/git $stubs/gh
# Usage: _zd_gh [VAR=value] <args>
_zd_gh() {
    ( : > $log; path=($stubs $path); rehash
      [[ $1 == FAIL=* ]] && { export FAIL=${1#FAIL=}; shift }
      _zd "$@" )
}
local -a calls
_zd_home
out=$(_zd_gh owner/config)
assert_eq "${out##*$'\n'}" "rc=0" "clone through gh succeeds"
calls=("${(@f)$(cat $log)}")
assert_eq "${calls[1]}" "git clone --quiet -- https://github.com/owner/config.git $dots" "shorthand becomes a URL"
assert_eq "${calls[3]}" "gh auth login --hostname github.com --git-protocol https --web" "gh logs in when needed"
assert_eq "${calls[4]}" "gh repo clone https://github.com/owner/config.git $dots" "gh repeats the clone"
assert_eq "${calls[5]}" "gh auth setup-git --hostname github.com" "git gets the login of gh"
assert_ok test -L $conf
# A failed setup-git keeps the clone, says how to repeat it, and is repeated by the next run
_zd_home
out=$(_zd_gh "FAIL=auth setup-git" owner/config)
assert_eq "${out##*$'\n'}" "rc=1" "failed setup-git is reported"
assert_ok _has "$out" "gh auth setup-git --hostname github.com"
assert_ok test -d $dots/.git
assert_ok test -L $conf
out=$(_zd_gh owner/config)
assert_eq "${out##*$'\n'}" "rc=0" "the next run succeeds"
assert_ok _has "$(cat $log)" "gh auth setup-git"
assert_fail _has "$(cat $log)" "repo clone"
# A failed login stops before cloning
_zd_home
rm -f $sandbox/logged-in
out=$(_zd_gh "FAIL=auth login" owner/config)
assert_eq "${out##*$'\n'}" "rc=1" "failed login is reported"
assert_fail _has "$(cat $log)" "repo clone"
assert_fail test -e $dots
# gh is not used for other servers
out=$(_zd_gh https://example.com/owner/config.git)
assert_eq "${out##*$'\n'}" "rc=1" "another server fails without gh"
assert_fail _has "$(cat $log)" "gh "

## The same GitHub repository, however its address is written
local address
for address in https://github.com/Owner/Config git@github.com:owner/config.git \
               ssh://git@github.com/owner/config https://me:s3cr3t@github.com/owner/config.git; do
    _zd_home
    git clone -q $full $dots
    git -C $dots config remote.origin.url $address
    out=$(_zd_gh owner/config)
    assert_eq "${out##*$'\n'}" "rc=0" "origin $address is owner/config"
    assert_ok test -L $conf
    # Another one is refused, without printing the password
    out=$(_zd_gh owner/another)
    assert_eq "${out##*$'\n'}" "rc=1" "origin $address is not owner/another"
    assert_ok _has "$out" "another repository"
    assert_fail _has "$out" s3cr3t
done

## Programs of the installer: linked by the run that connects the repository
# Only the stubs are installed, recipes are JSON, and dasel only copies them
local tools=$sandbox/tools recipes=$sandbox/recipes name
mkdir -p $tools $recipes
for name in bat fzf htop yazi tmux mc; do
    print -r -- '#!/bin/sh' > $tools/$name
done
print -r -- '#!/bin/sh
exec cat' > $tools/dasel
cp $stubs/git $tools/git
# The login writes the default files of gh, as the real one does
print -r -- "#!/bin/sh
case \"\$1 \$2\" in
    'auth status') test -e \"\$HOME/.config/gh/hosts.yml\" ;;
    'auth login')
        mkdir -p \"\$HOME/.config/gh\"
        printf 'login\\n' > \"\$HOME/.config/gh/hosts.yml\"
        test -e \"\$HOME/.config/gh/config.yml\" || printf 'default\\n' > \"\$HOME/.config/gh/config.yml\" ;;
    'repo clone')
        $real_git clone -q $sandbox/tools.git \"\$4\" && $real_git -C \"\$4\" config remote.origin.url \"\$3\" ;;
esac" > $tools/gh
chmod +x $tools/*
# Usage: _zd_recipe <id> [<JSON fields>]
_zd_recipe() {
    print -r -- "{\"recipe\": {\"id\": \"$1\", \"schema\": 1, \"name\": \"$1\"${2:+, $2}}}" > $recipes/$1.kdl
}
local other_os=macos
is_macos && other_os=linux
_zd_recipe bat '"install": {"package": "bat"}'
_zd_recipe htop
_zd_recipe yazi '"setup": {"run": {"command": "print ran >> $HOME/setup", "when": "linked"}}'
_zd_recipe fzf                              # No configuration in the repository
_zd_recipe eza                              # Not installed
_zd_recipe mc                               # Not a program of the installer
_zd_recipe zoxide "\"os\": \"$other_os\""
_zd_recipe gh '"config": {"auto": false, "link": {"source": "gh/config.yml"}}, "setup": {"run": {"command": "print login >> $HOME/setup"}}'
cp $tools/bat $tools/zoxide
_zd_origin tools bat/config htop/htoprc yazi/yazi.toml eza/x mc/ini tmux/tmux.conf zoxide/x gh/config.yml
_zd_origin withgit git/config
local repo=$sandbox/tools.git
export ZSH_RECIPES_DIR=$recipes
unset CONFDIR XDG_CONFIG_HOME
local old_path=$PATH
path=($tools /usr/bin /bin)
rehash
# git of the stub refuses clones, so local ones use the real one
_zd_real() { ( path=(${real_git:h} $path); path=($sandbox/first $path); rehash; _zd "$@" ) }
mkdir -p $sandbox/first
ln -s $real_git $sandbox/first/git

# Usage: _zd_links   The links in ~/.config, without zconfig
_zd_links() {
    local file
    local -a found=()
    for file in $HOME/.config/*(N@) $HOME/.config/gh/*(N@); do
        [[ $(readlink $file) == $dots/${file#$HOME/.config/} ]] && found+=(${file#$HOME/.config/})
    done
    print -r -- $found
}
_zd_home
out=$(_zd_real $repo)
assert_eq "${out##*$'\n'}" "rc=0" "first run"
assert_eq "$(_zd_links)" "bat htop yazi gh/config.yml" "first run: links"
assert_ok _has "$out" "Linked: bat, gh, htop, yazi" "zapp status"
assert_fail _has "$out" fzf
assert_fail _has "$out" tmux
assert_fail _has "$out" zoxide
assert_eq "$(cat $HOME/setup)" "ran" "only the setup of link runs, and no login"
# Later runs leave an unlinked program alone
rm $HOME/.config/htop
out=$(_zd_real $repo)
assert_eq "${out##*$'\n'}:$(_zd_links)" "rc=0:bat yazi gh/config.yml" "the second run links no programs"
# An existing clone that becomes ~/.dotfiles is a first run too
_zd_home
$real_git clone -q $repo $HOME/config
out=$(_zd_real $repo $HOME/config)
assert_eq "$(_zd_links)" "bat htop yazi gh/config.yml" "a clone in another folder"
# git has its own step in the installer, and is linked too
_zd_recipe git
_zd_home
out=$(_zd_real $sandbox/withgit.git)
assert_eq "${out##*$'\n'}:$(_zd_links)" "rc=0:git" "git is linked"
# Without other configuration there is nothing to say
_zd_home
out=$(_zd_real $plain)
assert_eq "${out##*$'\n'}" "rc=0" "a repository without programs"
assert_fail _has "$out" "Linked:"

## Something in the place of a link: one question for all
# Usage: _zd_busy   A file, a directory and a foreign link in the places of links
_zd_busy() {
    _zd_home
    mkdir -p $HOME/.config/{gh,htop} $HOME/elsewhere
    print mine > $HOME/.config/htop/htoprc
    print mine > $HOME/.config/gh/config.yml
    print login > $HOME/.config/gh/hosts.yml
    ln -s $HOME/elsewhere $HOME/.config/bat
}
_zd_busy
out=$(_zd_real $repo)
assert_eq "${out##*$'\n'}:$(_zd_links)" "rc=0:yazi" "busy places without a terminal"
assert_ok _has "$out" "~/.config/bat (link to ~/elsewhere)" "~/.config/htop (directory)" \
    "~/.config/gh/config.yml (file)" "Skipped: bat, gh, htop" "zapp link bat, zapp link gh, zapp link htop"
assert_eq "$(readlink $HOME/.config/bat):$(cat $HOME/.config/htop/htoprc)" "$HOME/elsewhere:mine" "they stay"
local answer
for answer in n y; do
    _zd_busy
    out=$(path=($sandbox/first $path); _zd_tty $answer $repo)
    assert_eq "${out##*rc=}" 0 "busy places: $answer"
    assert_eq "${#${(@M)${(@f)out}:#*\[y/N\]*}}" 1 "one question"
    assert_eq "$(cat $HOME/.config/gh/hosts.yml)" login "hosts.yml stays after $answer"
    if [[ $answer == y ]]; then
        assert_eq "$(_zd_links)" "bat htop yazi gh/config.yml" "links after yes"
        assert_eq "$(cat $HOME/.config/htop.bak/htoprc $HOME/.config/gh/config.yml.bak)" $'mine\nmine' "backups after yes"
        assert_ok test -d $HOME/elsewhere
    else
        assert_eq "$(_zd_links)" "yazi" "links after no"
        assert_ok _has "$out" "Skipped: bat, gh, htop"
    fi
done

## The login of this run makes gh/config.yml: a backup and a link, without a question
_zd_home
out=$(_zd owner/tools)
assert_eq "${out##*$'\n'}:$(_zd_links)" "rc=0:bat htop yazi gh/config.yml" "config.yml made by the login"
assert_eq "$(cat $HOME/.config/gh/config.yml.bak $HOME/.config/gh/hosts.yml)" $'default\nlogin' "backup, and hosts.yml untouched"
assert_fail test -L $HOME/.config/gh
# The one that was there before is the user's
_zd_home
mkdir -p $HOME/.config/gh
print mine > $HOME/.config/gh/config.yml
out=$(_zd owner/tools)
assert_eq "$(_zd_links):$(cat $HOME/.config/gh/config.yml)" "bat htop yazi:mine" "an earlier config.yml"
assert_ok _has "$out" "Skipped: gh"

## A linked parent folder: in use already, and the repository is untouched
_zd_home
$real_git clone -q $repo $HOME/config
ln -s $HOME/config/gh $HOME/.config/gh
out=$(_zd_real $repo $HOME/config)
assert_eq "${out##*$'\n'}" "rc=0" "a linked parent folder"
assert_ok _has "$out" "In use from your dotfiles already: gh"
assert_eq "$($real_git -C $HOME/config status --porcelain)" "" "a linked parent folder: the repository"

## ~/.config in another repository: no link is made there, only the commands are shown
_zd_home
$real_git init -q $HOME/.config
out=$(_zd_real $repo)
assert_eq "${out##*$'\n'}:$(_zd_links)" "rc=0:" "~/.config in another repository"
assert_ok _has "$out" "in another git repository: bat, gh, htop, yazi" "zapp link bat, zapp link gh"
assert_eq "$($real_git -C $HOME/.config status --porcelain)" "" "the other repository stays clean"
# Only the program whose place is there is left out, and zapp link still works
_zd_home
mkdir $HOME/.config/gh
$real_git init -q $HOME/.config/gh
out=$(_zd_real $repo)
assert_eq "${out##*$'\n'}:$(_zd_links)" "rc=0:bat htop yazi" "one program in another repository"
( path=($sandbox/first $path); autoload -Uz zapp lns; zapp --quiet link gh ) &>/dev/null
assert_eq "$(_zd_links)" "bat htop yazi gh/config.yml" "zapp link there, when asked"

## An error with one program does not stop the others
_zd_recipe htop '"setup": {"run": {"command": "false", "when": "linked"}}'
print '{"recipe": {"id": "bat"}}' > $recipes/bat.kdl
_zd_home
out=$(_zd_real $repo)
assert_eq "${out##*$'\n'}" "rc=1" "errors"
assert_ok _has "$out" "zapp verify bat" "Errors with: bat, htop" "zapp link htop" "Linked: gh, yazi"
_zd_recipe bat
_zd_recipe htop

## Recipes of the user, from the settings linked by the same run
$real_git clone -q $repo $sandbox/work-mine
mkdir -p $sandbox/work-mine/zconfig/recipes
print -r -- '{"recipe": {"id": "tmux", "schema": 1, "name": "tmux"}}' > $sandbox/work-mine/zconfig/recipes/tmux.kdl
$real_git -C $sandbox/work-mine add -A
$real_git -C $sandbox/work-mine -c user.name=t -c user.email=t@t commit -qm mine
_zd_home
out=$(_zd_real $sandbox/work-mine)
assert_eq "${out##*$'\n'}:$(_zd_links)" "rc=0:bat htop tmux yazi zconfig gh/config.yml" "a recipe of the user"

## Without dasel, or without the list, nothing is linked
rm $tools/dasel
rehash
_zd_home
out=$(_zd_real $repo)
assert_eq "${out##*$'\n'}:$(_zd_links)" "rc=0:" "no dasel"
assert_ok _has "$out" "dasel is not installed"
cp $sandbox/tools/bat $tools/dasel
rehash
_zd_home
out=$(ZDOTDIR=$sandbox _zd_real $repo)
assert_eq "${out##*$'\n'}:$(_zd_links)" "rc=1:" "no install.sh"
assert_ok _has "$out" "Cannot read the list of programs"

PATH=$old_path
rehash
unset GIT_CONFIG_GLOBAL GIT_CONFIG_NOSYSTEM GH_CONFIG_DIR ZSH_RECIPES_DIR
rm -rf $sandbox
