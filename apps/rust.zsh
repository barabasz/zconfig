#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License

# Rust (programming language) integration

# Assign path to a local variable (without exporting to the environment)
local _cargo_dir="${CARGO_HOME:-$HOME/.cargo}"

# Guard: exit immediately if cargo bin directory does not exist
[[ -d "$_cargo_dir/bin" ]] || return

# Shell files tracking - keep at the top (after guards)
zfile_track_start ${0:A}

# Rust environment detected (PATH priority is handled by inc/path.zsh)
export CARGO_HOME="$_cargo_dir"
export RUSTUP_HOME="${RUSTUP_HOME:-$HOME/.rustup}"

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
