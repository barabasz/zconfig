#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start ${0:A}

##
# Zsh options
# History options live in inc/history.zsh
##

setopt autocd              # Change directory just by typing its name
#setopt correct            # Auto correct mistakes
#setopt extendedglob       # Treat #, ~ and ^ as glob operators (quote HEAD^ in git)
setopt interactivecomments # Allow comments in interactive mode
setopt magicequalsubst     # Enable filename expansion for arguments of the form 'anything=expression'
#setopt nonomatch          # Hide error message if there is no match for the pattern
setopt notify              # Report the status of background jobs immediately
setopt numericglobsort     # Sort filenames numerically when it makes sense
setopt promptsubst         # Enable command substitution in prompt

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
