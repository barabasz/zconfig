# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for lib/plugins.zsh with local repositories

local tmp=$(mktemp -d)

## reinstall_plugin keeps a pinned tag
if (( ${+commands[git]} )); then
    local repo=$tmp/plugrepo
    git init -q $repo
    print 'V=1' > $repo/p.plugin.zsh
    git -C $repo add . && git -C $repo -c user.email=t@t -c user.name=t commit -qm one && git -C $repo tag v1
    print 'V=2' > $repo/p.plugin.zsh
    git -C $repo -c user.email=t@t -c user.name=t commit -qam two
    # Clones go to the data directory, which install_plugin creates
    local saved_wrappers=${ZSH_PLUGINS_DIR-} saved_data=${ZSH_PLUGINS_DATA_DIR-}
    typeset -g ZSH_PLUGINS_DIR=$tmp/wrappers ZSH_PLUGINS_DATA_DIR=$tmp/data/plugins
    install_plugin -b v1 demo file://$repo >/dev/null 2>&1
    reinstall_plugin demo >/dev/null 2>&1
    assert_eq "$(git -C $ZSH_PLUGINS_DATA_DIR/demo describe --tags --exact-match HEAD 2>/dev/null)" v1 "tag kept after reinstall"
    reinstall_plugin demo >/dev/null 2>&1
    install_plugin demo2 file://$repo >/dev/null 2>&1
    reinstall_plugin demo2 >/dev/null 2>&1
    assert_eq "$(cat $ZSH_PLUGINS_DATA_DIR/demo2/p.plugin.zsh)" "V=2" "default branch reinstall"
    # Without the source the old clone stays, and nothing else is left
    mv $repo $repo.gone
    assert_fail reinstall_plugin demo2
    assert_eq "$(cat $ZSH_PLUGINS_DATA_DIR/demo2/p.plugin.zsh)" "V=2" "a failed reinstall keeps the plugin"
    mv $repo.gone $repo
    assert_eq "$(print -l $ZSH_PLUGINS_DATA_DIR/.reinstall*(N))" "" "reinstall leaves no temporary directory"
    # A pinned plugin has no updates and is not an error
    assert_ok eval '[[ $(update_plugin demo) == *"pinned to v1"* ]]'
    assert_eq "$(outdated_plugins)" "" "outdated_plugins: a pinned plugin"
    # A branch tip that also has a tag stays on the branch
    git -C $repo tag v2
    install_plugin demo3 file://$repo >/dev/null 2>&1
    reinstall_plugin demo3 >/dev/null 2>&1
    assert_ok git -C $ZSH_PLUGINS_DATA_DIR/demo3 symbolic-ref -q HEAD

    ## Plugins are installed automatically to the data directory, wrappers stay
    ## in the repository, and a name never leaves either directory
    mkdir -p $ZSH_PLUGINS_DIR
    print -r -- 'load_plugin auto file://'$repo > $ZSH_PLUGINS_DIR/auto.zsh
    local saved_autoinstall=${ZSH_PLUGINS_AUTOINSTALL-}
    ZSH_PLUGINS_AUTOINSTALL=1
    unset V
    load_plugin_wrapper auto >/dev/null 2>&1
    assert_eq "${V-unset}|${+ZPLUGINS_LOADED[auto]}" "2|1" "wrapper loads an auto-installed clone"
    assert_ok test -d $ZSH_PLUGINS_DATA_DIR/auto/.git
    assert_fail test -e $ZSH_PLUGINS_DIR/auto
    load_plugin_directly direct file://$repo >/dev/null 2>&1
    assert_ok is_plugin_installed direct
    assert_rc 2 load_plugin_wrapper ../auto
    assert_rc 2 install_plugin ../x file://$repo
    assert_fail is_plugin_installed ../data
    ZSH_PLUGINS_AUTOINSTALL=$saved_autoinstall
    unset V
    unset 'ZPLUGINS_LOADED[auto]' 'ZPLUGINS_LOADED[direct]'
    typeset -g ZSH_PLUGINS_DIR=$saved_wrappers ZSH_PLUGINS_DATA_DIR=$saved_data
fi

## Compiling, updating, listing and removing; everything stays in the data directory
if (( ${+commands[git]} )); then
    local work=$tmp/work bare=$tmp/bare.git out=""
    typeset -g ZSH_PLUGINS_DIR=$tmp/wrap ZSH_PLUGINS_DATA_DIR=$tmp/plug
    mkdir -p $ZSH_PLUGINS_DIR
    git init -q $work
    print 'V=1' > $work/one.plugin.zsh
    git -C $work add . && git -C $work -c user.email=t@t -c user.name=t commit -qm one
    git clone -q --bare $work $bare
    assert_ok list_plugins
    assert_ok compile_plugins
    install_plugin one file://$bare &>/dev/null
    local plugin=$ZSH_PLUGINS_DATA_DIR/one
    assert_ok test -f $plugin/one.plugin.zsh.zwc
    assert_ok clean_plugins
    assert_fail test -f $plugin/one.plugin.zsh.zwc
    assert_ok compile_plugins
    assert_ok test -f $plugin/one.plugin.zsh.zwc
    # An update takes the new code, also in its compiled form
    print 'V=2' > $work/one.plugin.zsh
    git -C $work -c user.email=t@t -c user.name=t commit -qam two
    git -C $work push -q $bare HEAD &>/dev/null
    out=$(update_plugin one)
    assert_eq "$status" 0 "update_plugin: status"
    assert_ok eval '[[ $out == *"Checking plugin"*"updated."* ]]'
    assert_fail eval '[[ $(update_plugin one) == *updated* ]]'
    assert_eq "$(source $plugin/one.plugin.zsh; print $V)" 2 "update_plugin"
    assert_fail update_plugin none
    # A local commit cannot be fast-forwarded: an error, and it stays
    print 'V=3' > $plugin/one.plugin.zsh
    git -C $plugin -c user.email=t@t -c user.name=t commit -qam mine
    print 'V=4' > $work/one.plugin.zsh
    git -C $work -c user.email=t@t -c user.name=t commit -qam three
    git -C $work push -q $bare HEAD &>/dev/null
    assert_fail update_plugins
    assert_eq "$(cat $plugin/one.plugin.zsh)" "V=3" "a failed update changes nothing"

    # The main file: *.plugin.zsh comes first
    print x > $plugin/init.zsh
    find_plugin_file $plugin
    assert_eq "${REPLY:t}" one.plugin.zsh "find_plugin_file"
    mkdir -p $tmp/empty
    assert_fail find_plugin_file $tmp/empty

    # A plugin may end with any status, but not with a syntax error
    mkdir -p $ZSH_PLUGINS_DATA_DIR/{ends,wrong}
    print 'ENDS=1; [[ -n "" ]] && ENDS=2' > $ZSH_PLUGINS_DATA_DIR/ends/ends.plugin.zsh
    print 'if then' > $ZSH_PLUGINS_DATA_DIR/wrong/wrong.plugin.zsh
    assert_ok load_plugin ends
    load_plugin ends
    assert_eq "$ENDS${+ZPLUGINS_LOADED[ends]}" 11 "a plugin that ends with a false test"
    assert_fail load_plugin wrong
    rm -r $ZSH_PLUGINS_DATA_DIR/{ends,wrong}
    unset 'ZPLUGINS_LOADED[ends]' ENDS

    # A standalone file is loaded and registered; one that fails is not
    print 'STANDALONE=1' > $ZSH_PLUGINS_DIR/alone.zsh
    print 'return 1' > $ZSH_PLUGINS_DIR/failing.zsh
    source_plugin alone
    assert_eq "$STANDALONE" 1 "source_plugin"
    assert_ok is_plugin_loaded alone
    assert_fail source_plugin failing
    assert_fail is_plugin_loaded failing
    assert_fail source_plugin none
    out=$(list_plugins)
    assert_ok eval '[[ $out == *alone*"[file] (loaded)"*one*"[repo] (not loaded)"* ]]'

    assert_ok remove_plugin one
    assert_fail test -e $plugin
    assert_fail remove_plugin one
    assert_rc 2 remove_plugin ../plug
    assert_ok test -d $ZSH_PLUGINS_DATA_DIR
    unset 'ZPLUGINS_LOADED[alone]' STANDALONE
fi

rm -rf -- $tmp
