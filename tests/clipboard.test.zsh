# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for lib/clipboard.zsh: a file is the clipboard, and stubs are the programs

local tmp=$(mktemp -d)
mkdir -p $tmp/bin
export CLIP_LOG=$tmp/calls CLIP=$tmp/clip
# One stub for every program: the copying ones store stdin, the others print it
print -r -- '#!/bin/sh
printf "%s\n" "${0##*/} $*" >> "$CLIP_LOG"
case "${0##*/} $*" in
    pbpaste*|wl-paste*|*-out*|*--output*) cat "$CLIP" ;;
    *) cat > "$CLIP" ;;
esac' > $tmp/bin/pbcopy
chmod +x $tmp/bin/pbcopy
local name
for name in pbpaste wl-copy wl-paste xclip xsel clip.exe; do
    cp $tmp/bin/pbcopy $tmp/bin/$name
done
path=($tmp/bin $path)
unset DISPLAY WAYLAND_DISPLAY TMUX

## The program for each system and display
# Usage: _backend <OSTYPE> [VAR=value]   Prints the calls of a copy and a paste
_backend() {
    ( OSTYPE=$1; [[ -n $2 ]] && export $2; : > $CLIP_LOG
      _clip_detect --force; clip_copy text; [[ $(clip_paste 2>/dev/null) == text ]] && print -r -- "${(j:|:)${(f)"$(cat $CLIP_LOG)"}}" )
}
assert_eq "$(_backend darwin27.0)" "pbcopy |pbpaste " "macOS"
assert_eq "$(_backend linux-gnu WAYLAND_DISPLAY=w)" "wl-copy |wl-paste --no-newline" "Wayland"
assert_eq "$(_backend linux-gnu DISPLAY=:0)" "xclip -selection clipboard -in|xclip -selection clipboard -out" "X11"
rm $tmp/bin/xclip
assert_eq "$(_backend linux-gnu DISPLAY=:0)" "xsel --clipboard --input|xsel --clipboard --output" "X11 with xsel"
assert_eq "$(OSTYPE=linux-gnu; _clip_detect --force; print -r -- $_CLIP_COPY_CMD)" clip.exe "WSL"

## What is copied: arguments, a file or stdin, without changes
OSTYPE=darwin27.0
_clip_detect --force
clip_copy 'a\nb' '  c'
assert_eq "$(cat $CLIP)" 'a\nb   c' "clip_copy arguments"
print -n $'x\ny' | clip_copy
assert_eq "$(clip_paste)" $'x\ny' "clip_copy stdin"
print "in file" > $tmp/file
clip_copy -f $tmp/file
assert_eq "$(cat $CLIP)" "in file" "clip_copy -f"
assert_fail clip_copy -f $tmp/none
assert_rc 2 clip_copy -f
copyfile $tmp/file >/dev/null
assert_eq "$(cat $CLIP)" "in file" "copyfile"
( cd $tmp && copypath file >/dev/null )
assert_eq "$(cat $CLIP)" "${tmp:A}/file" "copypath"
assert_fail copypath $tmp/none
assert_rc 2 clip_paste extra

rm -rf -- $tmp
