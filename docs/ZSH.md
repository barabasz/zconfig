# zconfig: Zsh Idiomatic Coding Guidelines

Part of [zconfig](../README.md) documentation. 
Guidelines for writing idiomatic zsh code (not bash).

---

## Core Principle

**Write for zsh exclusively** - no bash/POSIX compatibility. Use zsh-native constructs, variables, and builtins.

The only exception is `install.sh`, which is written in bash because it runs before zsh is installed.

---

## Comments

All comments are in English. Non-English text is allowed only as literal data, for example in a usage example.

| Marker | Use |
|--------|-----|
| `#!/bin/zsh` + `# Part of zconfig · ...` | File header; see the templates in [GUIDELINES.md](GUIDELINES.md#adding-components) |
| `##` / `# text` / `##` | File description block in `lib/` and `inc/` |
| `## Section name` | Section header (logical level, not Markdown syntax) |
| `# Text` | Regular comment |

- Write section names in sentence case, without a period: `## Whitespace`
- Don't use banners such as `# --- Name ---` or `# === Name ===`
- Start a comment with a capital letter, after one space; end it without a period, unless it has several sentences
- Explain why, not what: describe intent, traps and non-obvious behavior
- Mark guards with `# Guard: ...`, and keep the fixed tracking comments from the templates
- Every `lib/` function has a header comment, as defined in [GUIDELINES.md](GUIDELINES.md#helper-functions-lib); mark private functions with `(internal)` in the first line

## Special Variables

Use zsh-native special variables instead of POSIX equivalents:

```zsh
# ✅ Good - zsh native
ARGC                   # number of arguments (not $#)
argv                   # array of arguments (not $*)
argv[1]                # first argument (not $1)
argv[-1]               # last argument
status                 # exit code of last command (not $?)

# ❌ Bad - POSIX/bash style
$#                     # use ARGC instead
$*                     # use argv instead
$?                     # use status instead
```

**Note:** `$1`, `$2` etc. are acceptable when clearer (e.g., in simple 2-3 arg functions), and `"$@"` is the standard way to forward arguments (e.g., `_fn_init "$@"`). `ARGC` is always preferred over `$#`.

**Elegant arithmetic with `status`:** Inside `(( ))`, variables don't need `$` prefix, making exit code checks particularly clean:

```zsh
# ✅ Elegant - no $ needed in (( ))
command
if (( status != 0 )); then
    print -u2 "Command failed with exit code $status"
fi

# Also valid but less elegant
if (( $? != 0 )); then
    print -u2 "Failed"
fi
```

---

## Conditional Tests: `[[ ]]` vs `(( ))`

### Numeric Operations → `(( ))`

Use `(( ))` for **all** numeric operations - comparisons, arithmetic, counters:

```zsh
# Numeric comparisons - always (( )) with mathematical operators
(( ARGC < 2 ))         # argument count
(( count > 0 ))        # variable comparison
(( exit_code == 0 ))   # exit code check
(( ${#array} >= 5 ))   # array length
(( i++ ))              # increment
(( total += n ))       # arithmetic assignment

# Checking if variable is set (numeric context)
(( ${+var} ))          # 1 if var is set, 0 otherwise
(( ${+functions[fn]} )) # check if function exists
(( ${+commands[cmd]} )) # check if command exists
```

### String and File Tests → `[[ ]]`

Use `[[ ]]` **only** for string and file tests:

```zsh
# File tests - require [[ ]]
[[ -f $file ]]         # is regular file
[[ -d $path ]]         # is directory
[[ -e $path ]]         # exists
[[ -r $file ]]         # is readable

# String tests - require [[ ]]
[[ -n $var ]]          # string is non-empty
[[ -z $var ]]          # string is empty
[[ $str == pattern* ]] # pattern matching
[[ $a == $b ]]         # string equality
[[ $OSTYPE == darwin* ]] # OS detection
```

### FORBIDDEN - POSIX Numeric Operators

**Never use these in `[[ ]]`:**

```zsh
# ❌ WRONG - bashisms, never use these
[[ $# -lt 2 ]]         # use: (( ARGC < 2 ))
[[ $count -gt 0 ]]     # use: (( count > 0 ))
[[ $? -eq 0 ]]         # use: (( status == 0 ))
[[ $x -ne $y ]]        # use: (( x != y ))
[[ $a -le $b ]]        # use: (( a <= b ))
[[ $a -ge $b ]]        # use: (( a >= b ))
```

### Quick Reference

| Operation | Correct | Wrong |
|-----------|---------|-------|
| less than | `(( a < b ))` | `[[ $a -lt $b ]]` |
| greater than | `(( a > b ))` | `[[ $a -gt $b ]]` |
| equal (numeric) | `(( a == b ))` | `[[ $a -eq $b ]]` |
| not equal (numeric) | `(( a != b ))` | `[[ $a -ne $b ]]` |
| less or equal | `(( a <= b ))` | `[[ $a -le $b ]]` |
| greater or equal | `(( a >= b ))` | `[[ $a -ge $b ]]` |

---

## Parameter Expansion Flags

Zsh expansion flags `${(flags)var}` replace external tools like `cut`, `tr`, `sort`, `uniq`.

**Rule:** Before using a pipe (`|`), check if an expansion flag can do it.

```zsh
local str="apple,banana,cherry"
local -a fruits

# (s:x:) - Split by delimiter
fruits=( ${(s:,:)str} )        # → (apple banana cherry)

# (j:x:) - Join with delimiter
print ${(j:--:)fruits}         # → apple--banana--cherry

# (U) / (L) - Uppercase / Lowercase
print ${(U)str}                # → APPLE,BANANA,CHERRY

# (u) - Unique, (o) - sort ascending, (O) - descending
local -a nums=(3 1 2 1 3)
print ${(uo)nums}              # → 1 2 3

# (q) - Quote special characters
local file="File With * Spaces"
print -r -- ${(q)file}         # → File\ With\ \*\ Spaces
```

---

## Path Modifiers

Use modifiers instead of `dirname`, `basename`, `realpath`.

```zsh
local file="./src/main.c"

${file:A}      # Absolute path   → /home/user/project/src/main.c
${file:t}      # Tail (basename) → main.c
${file:r}      # Root (no ext)   → ./src/main
${file:e}      # Extension       → c
${file:h}      # Head (dirname)  → ./src
${file:t:r}    # Combine them    → main
${file:s/src/bin/}  # Substitution → ./bin/main.c

# Works on arrays too
print $argv:A  # Absolute paths of all arguments
```

---

## Globbing Qualifiers

Filter files directly in glob patterns instead of `find` + `grep`.

```zsh
# Type qualifiers
*(/)           # directories only
*(.)           # regular files only
*(^/)          # NOT directories
*(.x)          # executable files

# Size and time
*(Lm+5)        # files > 5MB
*(om[1,3])     # 3 newest files (ordered by mtime)

# Example: find vs zsh
# BASH: find . -maxdepth 1 -type d -not -name '.*'
# ZSH:
print -l *(/)
```

---

## Tied Parameters (PATH arrays)

Operate on arrays (`path`, `fpath`, `cdpath`) instead of colon-separated strings.

```zsh
# ❌ Bash style
export PATH=$PATH:/opt/new/bin

# ✅ Zsh style
path+=(/opt/new/bin)

# Remove duplicates automatically
typeset -U path
```

### ⚠️ DANGER: Reserved Variable Names

**Never use these names for local variables** - they are special arrays tied to environment variables:

| Variable | Tied to | Effect if shadowed |
|----------|---------|-------------------|
| `path` | `PATH` | Commands not found |
| `fpath` | `FPATH` | Autoload functions fail |
| `cdpath` | `CDPATH` | `cd` behavior breaks |
| `mailpath` | `MAILPATH` | Mail checks fail |
| `manpath` | `MANPATH` | `man` can't find pages |

```zsh
# ❌ WRONG - shadows PATH, breaks command lookup!
my_function() {
    local path="/some/path"        # PATH is now empty!
    whence -p brew                 # fails - PATH is gone
}

# ✅ CORRECT - use different name
my_function() {
    local file_path="/some/path"   # safe
    local found_path=""            # safe
}
```

This is a subtle bug that can be hard to diagnose - commands work outside the function but fail inside.

---

## Messages

Say what is known at that moment, and no more:

- The first line of an operation names what is done now: `Checking...` until it is known that there is something to update.
- The result tells a change from no change: `updated` or `already up to date`. Never report a success without checking the exit codes, and never leave a failure without a message and a non-zero exit code.
- A summary is only for more than one step; a single step has already said how it ended.
- Results use `prints`, information `printi`, warnings `printw` and errors `printe`. In a function whose output is a value, messages go to stderr.
- A sentence ends with a period. A text that ends with a value after a colon (`File not found: $file`), a path or a command to copy does not, and neither do the short labels of a checklist (`zcheck`).
- Count with `str_plural`, not with `file(s)`.

---

## Colors

Commands of zconfig are colorful and readable on a terminal, and leave no color codes in files and pipes. One rule covers both: **text with color variables or icons is printed by a function of `lib/print.zsh`, never by the plain `print` or `printf`.** `tests/structure.test.zsh` checks it.

| To print | Use |
|----------|-----|
| A message | `printe`, `printw`, `printi`, `prints`, `printd` |
| A heading | `printh` (underlined), or `printc "Title" $y` |
| `Label: value` | `printkv` |
| Any other text with colors | `printc`, which takes `-n`, `-r`, `-u<fd>` and `-f <format>` like `print` |
| What the command is waiting for | `printwait "Fetching..."`, and `printwait` to clear it: on stderr, only on a terminal |
| A question | `yesno`, `confirm`, `printq` |
| Plain text, or a value for other commands | `print` |

```zsh
printc "Run ${g}zupdate${x} to update."
printc -r -- "${c}$file${x}"                    # A path may hold backslashes
printc -f "${c}%-12s${x} %s\n" "$name" "$value" # Columns, like printf
```

They all follow `is_color_output [fd]`: colors only on a terminal, never with [`NO_COLOR`](https://no-color.org), and always with [`FORCE_COLOR`](https://force-color.org), e.g. `FORCE_COLOR=1 zman | less -R`. The codes are removed from the finished text, so a command builds its text with colors and does not check anything itself. Ask `is_color_output` only when more than colors depends on it.

Each color has one meaning:

| Color | Meaning |
|-------|---------|
| `y` yellow | Headings, questions, highlighted values, warnings |
| `c` cyan | Labels, names, paths, addresses |
| `g` green | Commands to run, success |
| `p` purple | Options of commands, states that need no action |
| `r` red | Errors |
| `w` white | Less important details |
| `b` blue | Only decoration, such as bullets: it is hard to read on a dark background |

---

## Print Command

Use `print` instead of `echo`. More predictable, more options.

```zsh
# To stderr (errors for the user: printe)
print -u2 -- "$details"        # Safe with variables starting with -

# Safe printing (prevents -flags interpretation)
local input="-v"
print -r -- $input             # Works correctly, prints "-v"

# Formatted output
print -f "Name: %s, Count: %d\n" "$name" "$count"
```

---

## Associative Arrays

```zsh
local -A config
config[host]="localhost"
config[port]="8080"

# Access
print "Connect to $config[host]:$config[port]"

# Check if key exists
(( ${+config[user]} )) && print "User is set"

# Iterate (k=keys, v=values)
for key val in ${(kv)config}; do
    print "$key → $val"
done
```

---

## Short Loop Syntax

```zsh
# Standard
for f in *.txt; do
    print -r -- $f
done

# Short form (single command)
for f (*.txt) print -r -- $f

# With modifiers
for f in *.txt; do
    mv -- $f $f:r.md    # rename .txt → .md
done
```

---

## Useful Special Variables

```zsh
$funcstack     # Array of function names on call stack (debugging)
$pipestatus    # Array of exit codes from pipeline commands
$status        # Exit code of last command (same as $?)
$match         # Regex match results (with =~ operator)
```

---

## Returning Values (`$REPLY` / `$reply`)

Avoid slow subshells `$(...)` for capturing function output. Use reference variables instead.

```zsh
# ❌ Slow - subshell
get_data() {
    print "result"
}
result=$(get_data)

# ✅ Fast - reference variable
get_data() {
    REPLY="result"           # scalar
    reply=(apple banana)     # array
}

get_data
print $REPLY      # → result
print $reply[2]   # → banana
```

**Trap:** a builtin that writes to a parameter can create it with a type. `strftime -r -s REPLY` creates a missing `REPLY` as an integer, and from then on every string assigned to it in the shell is evaluated as arithmetic. Write such results to a local scalar first, then copy it to `REPLY` (see `_date_parse` in `lib/date.zsh`).

---

## Reading Files (`zsh/mapfile`)

For reasonable-sized files, `mapfile` is cleaner and faster than `cat` in subshell.

```zsh
zmodload zsh/mapfile

# Read file
local content=$mapfile[file.txt]

# Write file
mapfile[log.txt]="New log entry"
```

---

## Parsing Options (`zparseopts`)

Built-in option parser for `lib/` functions. Replaces `getopt` and manual `case` loops. Commands in `functions/` use [fn.zsh](FN.md) instead.

```zsh
zmodload zsh/zutil
local -A opts

# -D removes parsed flags from $@
# -A stores flags in associative array
zparseopts -D -A opts v=verbose -verbose=v h=help

(( ${+opts[-v]} )) && print "Verbose mode"
(( ${+opts[-h]} )) && print "Help requested"
```

---

## Code Examples

### Good - Zsh Native

```zsh
is_file() {
    (( ARGC == 1 )) && [[ -f $1 ]]
}

process_args() {
    (( ARGC < 2 )) && { print -u2 "Usage: $0 arg1 arg2"; return 1 }
    local first=$1
    local last=${argv[-1]}
    # ...
}
```

### Bad - Bash-Compatible

```zsh
is_file() {
    if [ $# -eq 1 ] && [ -f "$1" ]; then
        return 0
    else
        return 1
    fi
}
```

---

## Exit Codes

Use standard exit codes to distinguish between different error conditions.

### Standard Codes

| Code | Meaning | When to use |
|------|---------|-------------|
| 0 | Success / true | Operation completed successfully |
| 1 | General error / false | Operation failed, or predicate returned false |
| 2 | Invalid usage | Wrong arguments, missing required params |
| 127 | Not found | Command, file, or resource not found |

### Important Rules

1. **Never use `1` for invalid usage** - use `2` instead. This allows callers to distinguish between "operation failed" and "function called incorrectly".

2. **Use `127` for "not found"** - consistent with shell's behavior when command is not found.

3. **Predicates (true/false functions)** should use:
   - `0` = true (condition met)
   - `1` = false (condition not met)
   - `2` = invalid usage (wrong arguments)

### Examples

```zsh
# ❌ Bad - can't distinguish failure from misuse
str_contains() {
    (( ARGC == 2 )) || return 1    # Wrong: 1 for invalid usage
    [[ "$1" == *"$2"* ]]
}

# ✅ Good - clear distinction
str_contains() {
    (( ARGC == 2 )) || return 2    # Invalid usage
    [[ "$1" == *"$2"* ]]           # Returns 0 (true) or 1 (false)
}

# ✅ Good - using 127 for not found
get_config() {
    local file="$1"
    [[ -f "$file" ]] || return 127  # File not found
    # ... process file
}
```

### Checking Exit Codes

```zsh
some_function "$arg"
case $status in
    0)   print "Success" ;;
    1)   print "Failed" ;;
    2)   print "Invalid usage" ;;
    127) print "Not found" ;;
esac
```

---

## Do's and Don'ts

### Do's ✅

- Use `(( ))` for all numeric comparisons
- Use `[[ ]]` for file and string tests
- Use `ARGC` for argument count, `argv` for argument array
- Use `print` for plain output, and [`printc`, `printe` and the like](#colors) for colors and messages
- Use expansion flags instead of pipes (`${(s:,:)str}` not `echo $str | cut`)
- Use path modifiers (`${file:t}` not `basename $file`)
- Use glob qualifiers (`*(/)` not `find -type d`)
- Use `path+=()` not `PATH=$PATH:...`
- Keep functions small and focused

### Don'ts ❌

- **Never** use `$#` for argument count (use `ARGC`)
- **Never** use `$?` for exit status (use `status`)
- **Never** use `-lt`, `-gt`, `-eq`, `-ne`, `-le`, `-ge`
- **Never** use `[ ]` (use `[[ ]]`)
- **Never** use `echo` (use `print`)
- **Never** call `dirname`, `basename`, `realpath` (use `:h`, `:t`, `:A`)
- **Never** call external commands where a zsh builtin exists (`stat` → `zstat`)
- **Never** use `return $?` (plain `return` keeps the last status)
- **Never** use `exit` in functions (use `return`)
- **Never** write bash-compatible code
