#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking initialization - keep at the top
source "$HOME/.config/zsh/inc/zfiles.zsh"
zfile_track_start "${${(%):-%x}:A}"

# XDG Base Directory Specification
source "$HOME/.config/zsh/inc/xdg.zsh"

# zconfig framework configuration
source "$HOME/.config/zsh/inc/zconfig.zsh"

# Core environment variables
source "$ZSH_INC_DIR/env.zsh"

# PATH and fpath configuration
source "$ZSH_INC_DIR/path.zsh"

# Default editors (looked up in PATH)
source "$ZSH_INC_DIR/editor.zsh"

# Locale
source "$ZSH_INC_DIR/locales.zsh"

# Shell files tracking - keep at the end
zfile_track_end "${${(%):-%x}:A}"
