#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License

# Python virtual environment integration

# Guard: exit immediately using hash table if python3 is not installed
(( ${+commands[python3]} )) || return

# Shell files tracking - keep at the top (after guards)
zfile_track_start ${0:A}

# Activate zconfig's standard Python venv when available (Homebrew Python PATH
# fallback is already set by inc/path.zsh). Shared helper is also used by zapp.
app_python_env_activate 2>/dev/null || true

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
