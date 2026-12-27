#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start ${0:A}

##
# Line editor (ZLE) widgets
# Loaded before plugins, because some of them wrap the existing widgets.
# Key bindings live in inc/keys.zsh
##

## Paste

# Quote a pasted URL, so that ? and & in it are not special to the shell.
# Only at the start of a word: a URL pasted after an opening quote is already
# quoted. Some terminals (kitty) quote URLs themselves; such text is left as is.
# (internal)
_paste_quote_url() {
    local pasted
    zle .bracketed-paste pasted
    if [[ $pasted == (http|https|ftp)://* && $pasted != *[[:space:]]* ]] &&
       [[ -z $LBUFFER || $LBUFFER == *[[:space:]] ]]; then
        pasted=${(qq)pasted}
    fi
    LBUFFER+=$pasted
}
zle -N bracketed-paste _paste_quote_url

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
