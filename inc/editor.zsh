#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start ${0:A}

##
# Default editors
# Depends on: inc/path.zsh (commands are looked up in PATH)
##

# Set EDITOR and VISUAL to installed programs only: git, crontab and sudoedit
# fail when they point to a missing one. Inherited values are kept as long as
# their command exists; $ZCONFDIR/zshenv.zsh runs later and may set others. (internal)
() {
    local cmd
    # whence -p checks single names, without hashing all of PATH
    if [[ -z ${EDITOR:-} ]] || ! whence -p -- ${EDITOR%% *} >/dev/null; then
        unset EDITOR
        for cmd in nvim vim nano vi; do
            whence -p $cmd >/dev/null || continue
            export EDITOR=$cmd
            break
        done
    fi

    [[ -n ${VISUAL:-} ]] && whence -p -- ${VISUAL%% *} >/dev/null && return
    # --wait: the caller reads the file when the editor exits. Over SSH the
    # window would open on the remote screen and block the caller.
    if [[ -z ${SSH_CONNECTION:-}${SSH_CLIENT:-}${SSH_TTY:-} ]] && whence -p code >/dev/null; then
        export VISUAL='code --wait'
    elif [[ -n ${EDITOR:-} ]]; then
        export VISUAL=$EDITOR
    else
        unset VISUAL
    fi
}

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
