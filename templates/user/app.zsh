# Your own configuration of @NAME@, in interactive shells
# Sourced after the apps/ of zconfig: if zconfig has an apps/@NAME@.zsh too, both
# are loaded, and this file adds to it or overrides part of it. It is sourced
# from inside a function, so global variables need typeset -g or export.
# See: zdoc user, or https://github.com/barabasz/zconfig/blob/main/docs/USER.md#extensions

# Guard: skip the file if @NAME@ is not installed (change the name of the
# command if it differs)
is_installed @NAME@ || return
