#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start "$ZDOTDIR/.zlogin"

# Interactive cleanup
unset d # set by zsh

# Show login info
(( ZSH_SYS_INFO && ${+functions[sysinfo]} ))     && sysinfo
(( ZSH_LOGIN_INFO && ${+functions[logininfo]} )) && logininfo

# User login actions
if [[ -r $ZCONFDIR/zlogin.zsh ]]; then
    zfile_track_start "$ZCONFDIR/zlogin.zsh"
    source "$ZCONFDIR/zlogin.zsh"
    zfile_track_end "$ZCONFDIR/zlogin.zsh" $status
fi

# Shell files tracking - keep at the end
zfile_track_end "$ZDOTDIR/.zlogin"
[[ -o interactive ]] && {
    ZFILES_TIME[total]=$(( ${(j:+:)ZFILES_TIME} ))
    unset this_file 
}