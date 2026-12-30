#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start ${0:A}

##
# Aliases
# Depends on: lib/aliases.zsh
# One alias per line, with a description at its end, in a section: zalias shows
# them. An alias of a program that may be missing is defined with alias_if.
##

## Shell

alias cls='clear' # Clear the screen
alias help='zhelp' # Show the commands of zconfig
alias history='history_list' # Whole history; history 20 shows the last 20 entries
alias lanip='myip -l' # Local (LAN) IP address
alias path='path_print' # Directories in PATH, one per line
alias ports='get_open_ports' # Listening TCP ports
alias reload='reload_shell' # Restart the shell
alias wanip='myip -w' # Public (WAN) IP address

## Directories

alias cd..='cd ..' # One level up
alias ...='cd ../..' # Two levels up
alias ....='cd ../../..' # Three levels up
alias md='mkdir -p' # Create a directory with its parents

## Files

alias_if eza ls='eza_ls' # List files with eza on a terminal
alias l='ls -1' # One name per line
alias ll='ls -lh' # Long list
alias la='ls -lhA' # Long list with hidden files
alias lt='ls -lhtr' # Long list, the newest last
alias_if eza eza='eza --icons' # eza with icons
alias_if eza tree='eza --tree' # Directory tree
alias_if bat cat='bat_cat' # Show files with bat on a terminal
alias_if bat bat='bat -n' # bat with line numbers
alias df='df -h' # Disk space in readable units
alias grep='grep --color=auto' # Highlight matches
alias_if 7zz 7z='7zz' # Official 7-Zip

## Git

alias_if git gaa='git add --all' # Stage all changes
alias_if git gb='git branch' # List or manage branches
alias_if git gc='git commit -v' # Commit, with the diff in the editor
alias_if git gd='git diff' # Changes not staged
alias_if git gds='git diff --staged' # Staged changes
alias_if git gf='git fetch' # Fetch
alias_if git glg='git log --oneline -n 10' # Last 10 commits
alias_if git gp='git push' # Push
alias_if git gsb='git status -sb' # Short status with the branch
alias_if git gst='git status -s' # Short status
alias_if git gsw='git switch' # Switch branches
alias_if git gup='git pull --rebase' # Pull with rebase

## Editors

alias_if nvim vi='nvim' # Neovim
alias_if nvim vim='nvim' # Neovim
alias_if nvim neovim='nvim' # Neovim
alias_if nvim view='nvim -R' # Neovim, read-only
alias_if nvim vimdiff='nvim -d' # Neovim, diff mode

## Programming

alias_if node js='node' # JavaScript
(( ${+commands[ts]} )) || alias_if npx ts='npx tsx' # TypeScript, unless ts of moreutils is installed
alias_if python3 python='python3' # Python 3
alias_if python3 py='python3' # Python 3
alias_if pip3 pip='pip3' # pip of Python 3
alias_if pip3 pipi='pip3 install' # Install a Python package
alias_if pip3 pipu='pip3 uninstall' # Uninstall a Python package
alias_if pip3 pipf='pip3 freeze' # List installed Python packages

## Other programs

# doctor runs also after a failed update, and reports missing dependencies too
alias_if brew brewu='zupdate --brew; brew doctor' # Update Homebrew packages, then check Homebrew
alias_if cal cal='cal_months' # Three months; with arguments, plain cal
alias_if gdate date='gdate' # GNU date
alias_if mc mc='mc --nosubshell' # Midnight Commander without a subshell
alias_if oh-my-posh omp='oh-my-posh' # Oh My Posh

## System-specific

if is_macos; then
    alias o='open' # Open a file, directory or URL in its application (macOS)
    alias flushdns='sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder' # Clear the DNS cache (macOS)
    alias_if gsed sed='gsed' # GNU sed (macOS)
elif is_linux; then
    # Only with systemd-resolved: the default on Ubuntu, optional on Debian
    alias_if resolvectl flushdns='sudo resolvectl flush-caches' # Clear the DNS cache (Linux)
fi

## Completion

# The functions behind aliases complete like the commands they replace
if (( ${+functions[compdef]} )); then
    () {
        local name cmd
        for name cmd in eza_ls ls bat_cat cat cal_months cal history_list history; do
            (( ${+_comps[$cmd]} )) && compdef $name=$cmd
        done
    }
fi

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
