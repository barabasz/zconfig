# zconfig: Function Library (fn.zsh)

Part of [zconfig](../README.md) documentation.
`fn.zsh` turns a few declarations into a complete command: help, version, options, arguments with checked types, and uniform error messages. All commands in `functions/` use it, and yours can too.

## Quick Start

```zsh
local -A _fn=(
    [info]="Print 'Hello, NAME!'"
    [version]="1.0.0"
)
local -a _fn_args=("name|A name to call|r")

local -A opts=() args=()
_fn_init "$@" || return $REPLY

print "Hello, ${args[name]}!"
```

This command already understands `--help`, `--version` and wrong input. `zconfig function <name>` creates a new command for you from one of two templates: a minimal one, and a full one that shows everything described here ([function-full](../templates/user/function-full)).

| Declaration | Holds | Required |
|-------------|-------|----------|
| `local -A _fn` | [Description of the command](#description-_fn) | Yes |
| `local -a _fn_args` | [Arguments](#arguments-_fn_args) | No |
| `local -a _fn_opts` | [Options](#options-_fn_opts) | No |
| `local -A _fn_defaults` | [Default values](#default-values-_fn_defaults) | No |
| `local -a _fn_conflicts` | [Options that exclude each other](#options-that-exclude-each-other-_fn_conflicts) | No |
| `local -a _fn_commands` | [Subcommands](#subcommands-_fn_commands) | No |
| `local -a _fn_examples` | [Examples](#examples-_fn_examples) | No |
| `local -A _fn_complete` | [Values offered by Tab](#completion) | No |
| `local -A opts=() args=()` | The results, filled by `_fn_init` | Yes |

Declare them in the command itself, before `_fn_init`. An optional array that you leave out is empty: one of a calling command or of the global scope is never used. `opts` and `args` are required also in a command that takes neither: without its own, it would overwrite those of the calling command, so this is an error.

## Description (_fn)

| Key | Meaning |
|-----|---------|
| `info` | One line, shown first in the help, and by `zman` and `zwhat` |
| `desc` | Longer description; can have several lines |
| `notes` | Notes at the end of the help |
| `version` | Version; adds `-v`, `--version` |
| `required` | External commands it needs, separated by spaces, e.g. `"yq jq"`. When one is missing, the command ends with an error and a hint how to install it |
| `author`, `license` | Shown in the last lines of the help |
| `created`, `modified` | Dates (`YYYY-MM-DD`, or only the year), shown there too |
| `name` | Name of the command; set by itself |

## Arguments (_fn_args)

`name|description|r or o|type`

```zsh
local -a _fn_args=(
    "input|Input file"                  # required, any text
    "count|Number of items|r|integer"   # required, with a type
    "output|Output file|o"              # optional
)
```

`r` (required) is the default, and the default [type](#types) is `string`. Optional arguments come after the required ones. The values are in `${args[input]}` and so on.

### Any Number of Values

`...` after the name of the last argument accepts any number of values, and after the value name of an option lets that option repeat:

```zsh
local -a _fn_args=("files...|Files to read|r|file")      # one or more; with o also none
local -a _fn_opts=("label|l|Add a label|text...")        # -l one -l two
```

The name in `args` and `opts` is without the dots. The values are separated with NUL, which the flag `(0)` of zsh splits, and each of them is checked against the type:

```zsh
for file in ${(0)args[files]}; do
    print -r -- "$file"
done
```

Without quotes empty values are skipped. To keep them, and to tell an empty value from none at all when the argument is optional, check that there is one and quote the expansion:

```zsh
if (( ${+args[files]} )); then
    for file in "${(@0)args[files]}"; do
        print -r -- "$file"
    done
fi
```

## Options (_fn_opts)

`long|short|description|value name|type`

```zsh
local -a _fn_opts=(
    "force|f|Force overwrite"           # a flag: no value name
    "count|n|Count|number|integer"      # with a value
    "test||Test mode"                   # only --test
)
```

The long name must differ from the names of the arguments, because defaults, completion and `_fn_given` take either by its name. The results always use the long name:

```zsh
(( ${+opts[force]} )) && print "Force mode"
print "Count: ${opts[count]:-not given}"
```

`-h`, `--help` and `-v`, `--version` are added for you. When your command uses `-h` or `-v` for something else, they become `-H` or `-V`, and if that is used too, only the long form remains.

### Option Syntax

For an option with a value (`num|n|Number|n|integer`) and a flag (`force|f|Force`):

| Input | Result |
|-------|--------|
| `--num 5`, `--num=5`, `-n 5`, `-n5`, `-n=5` | The value `5` |
| `-fn5` | The flag and the value: short options can be grouped, and the first one with a value takes the rest of the word |
| `--num -5`, `--text -fn`, `--text --foo=bar` | The whole next word is the value, also when it looks like an option |
| `--text=`, `--text ""` | An empty value; valid only for `string` |
| `-n 2 --num 7` | `7`: the last one wins, in either form, unless the option [can repeat](#any-number-of-values) |
| `--force=no`, `-f=1` | Error: a flag takes no value |
| `--num5`, `--nu 5` | Error: a long name is never shortened, and its value needs a space or `=` |
| `--num`, `--num -- 5` | Error: the value is missing |
| `-` | An argument, usually stdin; options can follow it |
| `-5`, `-.5` | Arguments, unless the digit is a short option (as in `myip -6`) |
| `-- --help` | Everything after the first `--` is an argument, exactly as given |

`--help` and `--version` (and their short forms), as separate words before `--`, win over everything else, also in the place of a value: `--text --help` shows the help, while `--text=--help` passes the text.

### Options That Exclude Each Other (_fn_conflicts)

`long|long|...`, one entry per group:

```zsh
local -a _fn_conflicts=("json|yaml|csv")
```

At most one option of a group can be used, in the short or long form. `_fn_init` reports the others as an error, the help lists the group below the options, and Tab no longer offers them.

### Default Values (_fn_defaults)

`[name]=value`, for an option with a value (by its long name) or an optional argument:

```zsh
local -A _fn_defaults=([port]=443 [format]=json)
```

When the user gives no value, `opts` or `args` holds the default, so the code needs no `${opts[port]:-443}`. The help and Tab add `(default: 443)` to the description, so do not write it there (a default with `|` is not shown). A default is checked against the type like any other value. It gives way to an option of the user that [excludes](#options-that-exclude-each-other-_fn_conflicts) it, so two options of one group cannot both have a default.

`${+opts[port]}` is then always 1. To learn whether the user gave the value, ask `_fn_given port`, for an option or an argument.

## Types

| Type | Accepts |
|------|---------|
| `string` | Any text (the default) |
| `char`, `digit` | One character, one digit |
| `integer`, `float` | `-5`, `+5`; also `1.5`, `.5`, `1e3` for `float` |
| `bool` | `true`, `false`, `yes`, `no`, `1`, `0` |
| `date`, `time`, `datetime` | `YYYY-MM-DD`, `HH:MM:SS`, `YYYY-MM-DDTHH:MM:SS`; the day must exist, so `2026-02-31` is refused |
| `ipv4`, `ipv6`, `domain`, `email` | An address or a name; only the form is checked |
| `enum[json,yaml,csv]` | One of these words, exactly as written; Tab offers them |
| `file` | An existing file that can be read |
| `directory` | An existing directory |
| `path` | An existing file or directory |
| `symlink` | A symbolic link, also a broken one |
| `command` | A name from [`_fn_commands`](#subcommands-_fn_commands); only for arguments |
| `url` | A URL of any scheme; `url[http,https]` allows only these |

An empty value is valid only for `string`.

Use the types of files only for what has to exist, not for a file that the command will create. A missing one is no wrong call: when it is the only problem, the command ends with 1 and without the usage reminder.

### Limits

`integer` and `float` can have limits of the value, and `string` of the length. A square bracket includes the limit, a round one excludes it, and a limit you leave out does not apply:

| Type | Accepts |
|------|---------|
| `integer[1;10]` | 1 to 10 |
| `float(0;1]` | More than 0, at most 1 |
| `float(0;]` | More than 0 |
| `integer(;10)` | Less than 10 |
| `string[1;]` | Text that is not empty |

### Your Own Types

A type is a regular expression, and its description is used in error messages. Add them in a file in your `lib/`:

```zsh
_FN_TYPES[hex]='^[0-9a-fA-F]+$'
_FN_TYPE_DESC[hex]="hexadecimal number"
```

## Subcommands (_fn_commands)

`name|description`

```zsh
local -a _fn_args=("command|Command to run|r")
local -a _fn_commands=(
    "start|Start something"
    "stop|Stop something"
)
local -A opts=() args=()
_fn_init "$@" || return $REPLY

case ${args[command]} in
    start) print "Starting" ;;
    stop)  print "Stopping" ;;
esac
```

`_fn_init` accepts only names from the list, before your code runs and before it looks for the [required](#description-_fn) commands. This works for a single required argument called `command`, as here, and for any other argument with the type `command`:

```zsh
local -a _fn_args=("action|What to do|r|command" "name|Name|o")
```

An optional one is checked only when it is given. Without the type, the names only appear in the help, and your code handles an unknown one, for example to accept more names than it shows:

```zsh
case ${args[command]:-help} in
    start) print "Starting" ;;
    help)  _fn_usage ;;          # the same as --help
    *)     _fn_cmd_error "${args[command]}"; return $REPLY ;;
esac
```

A name consists of letters, digits, `_`, `-`, `.` and `:`, begins with a letter, digit or `_`, and cannot repeat.

## Examples (_fn_examples)

`command|description`, where the description is optional:

```zsh
local -a _fn_examples=(
    "backup notes.txt|Back up one file"
    "backup -c data.db /backups"
)
```

## Completion

Commands in `functions/`, those of zconfig and yours, complete with Tab from the same declarations: options with their descriptions (by the long name only, so that none is listed twice), subcommands, and values. Where a subcommand is expected, the options are listed below the subcommands; elsewhere they appear after `-`. There is nothing to write for it.

A value completes by its type: `domain` offers host names, `url` URLs, `bool` and `enum` their words, `directory` directories, `symlink` symbolic links, any text and the other types of files all files, and the other types show what is expected. `_fn_complete` changes that for an argument or option, by its (long) name:

```zsh
local -A _fn_complete=(
    [format]="(json yaml csv)"         # these words
    [app]=get_recipe_ids               # lines printed by a function
    [folder]=_directories              # a completion function of zsh, or your own: a name with _
    [notes]="_files -g '*.md'"         # with its arguments
    [keyword]=""                       # nothing, only the description
)
```

An entry in `_fn_complete` comes first, also an empty one. Without it, the [subcommands](#subcommands-_fn_commands) are offered for the argument of the type `command`, or, when there is none, for the first argument if it has no type. Everything else completes by type.

It only helps while typing: `_fn_init` does not check the value against it. To find the declarations, zsh reads the statements before `_fn_init` that assign them, and never runs the command, so write them as plain `local` statements. A substitution in them runs at every Tab: `[info]="$(get_description)"` calls `get_description`. Keep the declarations free of such calls, and use a function in `_fn_complete` for values that change. A completion that you set for your command with `compdef` in `zshrc.zsh` takes precedence.

## Checks and Exit Codes

`_fn_init` checks, in this order: the declarations, help and version, the options and their conflicts, the number of arguments, the subcommand, the types (all wrong values are reported together), and the required commands. So a wrong declaration is reported even with `--help`, and help works without the required commands. `opts` and `args` are filled only when everything is correct.

| `$REPLY` | Meaning |
|----------|---------|
| `0` | Help or version was shown |
| `1` | A required command, or a file named by the user, is missing |
| `2` | Wrong input of the user |
| `3` | Wrong declaration in the command |

The status of `_fn_init` only says whether to continue: it is non-zero also after the help, which ends the command with 0. That is why the line is always `_fn_init "$@" || return $REPLY`.

Help goes to stdout, so `zget --help | less` works. Both the help and these errors have no color codes when they go to a file or a pipe, and when [`NO_COLOR`](https://no-color.org) is set to any text. The messages of your command follow [the same rule](ZSH.md#messages) when it prints them with `lib/print.zsh`. Errors go to stderr, with a short reminder:

```
Invalid value for argument <times>: 'x' is not an integer.
Usage: fntest [options] <input> <times> [output]
For more information use `fntest --help`
```

To see how the help is laid out and how every kind of declaration behaves, try `fntest --help` and `fntest -c 8 input.txt 3`.
