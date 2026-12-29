#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start ${0:A}

##
# zconfig framework configuration: defaults of the ZSH_* settings
# A value set before, in the environment or in $ZCONFDIR/zconfig.zsh, is kept
##

## Regional formats (see inc/locales.zsh)
export ZSH_LOCALE=${ZSH_LOCALE:-en_US.UTF-8}

## Timezone of the system on Debian/Ubuntu, e.g. Europe/Warsaw (see lib/settings.zsh)
# Empty: the system keeps its own
export ZSH_TIMEZONE=${ZSH_TIMEZONE:-}

## Component loading flags
# Debian/Ubuntu /etc/zsh/zshrc runs compinit unless this is set;
# inc/completion.zsh handles it instead (and ZSH_LOAD_COMPLETION=0 disables it)
skip_global_compinit=1

export ZSH_LOAD_LIB=${ZSH_LOAD_LIB:-1}                       # Load library files from lib/
export ZSH_AUTOCOMPILE=${ZSH_AUTOCOMPILE:-1}                 # Auto-compile zsh scripts to .zwc
export ZSH_LOAD_APPS=${ZSH_LOAD_APPS:-1}                     # Load app configurations from apps/
export ZSH_LOAD_USER_FUNCS=${ZSH_LOAD_USER_FUNCS:-1}         # Load functions from functions/
export ZSH_LOAD_SHELL_FUNCS=${ZSH_LOAD_SHELL_FUNCS:-1}       # Autoload shell functions (zargs, zmv)
export ZSH_LOAD_PLUGINS=${ZSH_LOAD_PLUGINS:-1}               # Load plugins from plugins/
export ZSH_PLUGINS_AUTOINSTALL=${ZSH_PLUGINS_AUTOINSTALL:-1} # Auto-install missing plugins
export ZSH_LOAD_KEYS=${ZSH_LOAD_KEYS:-1}                     # Load key bindings from inc/keys.zsh
export ZSH_LOAD_ALIASES=${ZSH_LOAD_ALIASES:-1}               # Load aliases from inc/aliases.zsh
export ZSH_LOAD_COLORS=${ZSH_LOAD_COLORS:-1}                 # Load colors from inc/colors.zsh
export ZSH_LOAD_COMPLETION=${ZSH_LOAD_COMPLETION:-1}         # Load completion config from inc/completion.zsh
export ZSH_LOAD_HASHDIRS=${ZSH_LOAD_HASHDIRS:-1}             # Load directory hashes from inc/hashdirs.zsh
export ZSH_LOAD_OPTIONS=${ZSH_LOAD_OPTIONS:-1}               # Load shell options from inc/options.zsh

## Debug and info messages
export ZSH_DEBUG=${ZSH_DEBUG:-1}                             # Enable zconfig debug messages
export ZSH_ZFILE_DEBUG=${ZSH_ZFILE_DEBUG:-0}                 # Print load time of each tracked file
export ZSH_LOGIN_INFO=${ZSH_LOGIN_INFO:-0}                   # Print login info on login shells
export ZSH_SYS_INFO=${ZSH_SYS_INFO:-0}                       # Print system info on login shells

## Automatic check for updates: hours between two checks, 0 = never (see lib/autocheck.zsh)
export ZSH_UPDATE_CHECK_INTERVAL=${ZSH_UPDATE_CHECK_INTERVAL:-24}     # New commits of zconfig
export ZSH_DOTFILES_CHECK_INTERVAL=${ZSH_DOTFILES_CHECK_INTERVAL:-24} # Your dotfiles, both sides

## Tool settings
export ZDOC_MAX_WIDTH=${ZDOC_MAX_WIDTH:-120}                 # Max line width for zdoc viewer
export ZDOC_MIN_WIDTH=${ZDOC_MIN_WIDTH:-60}                  # Min line width for zdoc viewer

EXECS_SPINNER_FRAMES=('⣷' '⣯' '⣟' '⡿' '⢿' '⣻' '⣽' '⣾')
export EXECS_SPINNER_DELAY=${EXECS_SPINNER_DELAY:-0.10}

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
