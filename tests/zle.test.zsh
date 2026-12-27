# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for inc/zle.zsh: quoting of pasted URLs
# A stub replaces the zle builtin, which works only in an active line editor

# Usage: _paste_run <text before the cursor> <pasted text>
# Prints the text before the cursor after pasting
_paste_run() {
    (
        zle() {
            # Like the builtin: store the pasted text in the named variable
            [[ $1 == .bracketed-paste ]] && typeset -g "$2=$PASTE"
            return 0
        }
        local LBUFFER=$1 PASTE=$2
        source $REPO_DIR/inc/zle.zsh
        _paste_quote_url
        print -r -- "$LBUFFER"
    )
}
local url='https://example.com/a.png?w=8&h=6'

## Quoted

assert_eq "$(_paste_run 'curl ' $url)" "curl '$url'" "URL as an argument"
assert_eq "$(_paste_run '' $url)" "'$url'" "URL in an empty line"
assert_eq "$(_paste_run 'curl ' "https://example.com/?q=it's")" \
    "curl 'https://example.com/?q=it'\\''s'" "URL with an apostrophe"

## Left as is

assert_eq "$(_paste_run 'curl ' "'$url'")" "curl '$url'" "URL quoted by the terminal"
assert_eq "$(_paste_run "curl '" $url)" "curl '$url" "URL after an opening quote"
assert_eq "$(_paste_run '' "curl $url")" "curl $url" "command with a URL"
assert_eq "$(_paste_run 'print ' '*.zsh & a?')" 'print *.zsh & a?' "text that is not a URL"
assert_eq "$(_paste_run '' "$url"$'\nls')" "$url"$'\nls' "several lines"
