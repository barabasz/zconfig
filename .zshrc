#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start "$ZDOTDIR/.zshrc"

# Zsh modules (needed by completion, lib/, keys and plugins)
source "$ZSH_INC_DIR/modules.zsh"

# Command history (after /etc/zshrc, which resets history settings on macOS)
source "$ZSH_INC_DIR/history.zsh"

# Options configuration
(( ZSH_LOAD_OPTIONS )) && source "$ZSH_INC_DIR/options.zsh"

# Colors variables
(( ZSH_LOAD_COLORS )) && source "$ZSH_INC_DIR/colors.zsh"

# Completion configuration
(( ZSH_LOAD_COMPLETION )) && source "$ZSH_INC_DIR/completion.zsh"

# Icons and glyphs
source "$ZSH_INC_DIR/icons.zsh"

# PROMPT fallback
source "$ZSH_INC_DIR/prompt.zsh"

# Autoloadable Shell Functions
if (( ZSH_LOAD_SHELL_FUNCS )); then
    autoload -Uz zargs
    autoload -Uz zmv
fi

# Helper library, then the user's (see docs/USER.md)
(( ZSH_LOAD_LIB )) && source_zsh_dir "$ZSH_LIB_DIR"
(( ZSH_LOAD_LIB )) && source_zsh_dir -t "$ZCONFDIR/lib"

# Commands (like apps/ and plugins/, they are built on lib/), then the user's:
# right after zconfig's in fpath, so they cannot replace a zconfig command
(( ZSH_LOAD_LIB && ZSH_LOAD_USER_FUNCS )) && autoload_dir "$ZSH_FUNCS_DIR"
(( ZSH_LOAD_LIB && ZSH_LOAD_USER_FUNCS )) && autoload_dir -a "$ZSH_FUNCS_DIR" "$ZCONFDIR/functions"
(( ZSH_LOAD_LIB && ZSH_LOAD_USER_FUNCS )) && register_completions

# Aliases (built on lib/)
(( ZSH_LOAD_LIB && ZSH_LOAD_ALIASES )) && source "$ZSH_INC_DIR/aliases.zsh"

# Key bindings
(( ZSH_LOAD_KEYS )) && source "$ZSH_INC_DIR/keys.zsh"

# Line editor widgets (before plugins, which wrap them)
source "$ZSH_INC_DIR/zle.zsh"

# App configurations, then the user's (a file of the same name adds to zconfig's)
(( ZSH_LOAD_LIB && ZSH_LOAD_APPS )) && source_zsh_dir "$ZSH_APPS_DIR"
(( ZSH_LOAD_LIB && ZSH_LOAD_APPS )) && source_zsh_dir -t "$ZCONFDIR/apps"

# Directory hashes
(( ZSH_LOAD_HASHDIRS )) && source "$ZSH_INC_DIR/hashdirs.zsh"

# Plugin configurations
(( ZSH_LOAD_LIB && ZSH_LOAD_PLUGINS )) && source "$ZSH_INC_DIR/plugins.zsh"

# Auto-compile changed files (for next shell startup)
(( ZSH_LOAD_LIB && ZSH_AUTOCOMPILE )) && compile_zsh_config -q

# Clean up bootstrap helper defined in inc/path.zsh
unset -f _zconfig_setup_path 2>/dev/null

# Automatic check for updates, before the first prompt (removes itself from the list)
(( ZSH_LOAD_LIB )) && precmd_functions+=(_autocheck_precmd)

# User interactive settings, last so that they take precedence
if [[ -r $ZCONFDIR/zshrc.zsh ]]; then
    zfile_track_start "$ZCONFDIR/zshrc.zsh"
    source "$ZCONFDIR/zshrc.zsh"
    zfile_track_end "$ZCONFDIR/zshrc.zsh" $status
fi

# Shell files tracking - keep at the end
zfile_track_end "$ZDOTDIR/.zshrc"

# Ensure successful sourcing
true
