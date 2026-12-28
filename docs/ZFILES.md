# zconfig: File Tracking System

Part of [zconfig](../README.md) documentation. A system to monitor sourced files and their load times for performance optimization.

## Global Variables

```zsh
typeset -A ZFILES          # filepath → status (0=loading, or not loaded to the end, 1=loaded)
typeset -A ZFILES_TIME     # filepath → load time in ms
typeset -A ZFILES_START    # filepath → start time (EPOCHREALTIME)
typeset -a ZFILES_ORDER    # array of filepaths in load order
```

## Tracking Functions

```zsh
zfile_track_start ${0:A}   # Start tracking (top of file)
zfile_track_end ${0:A}     # End tracking (bottom of file)
zfile_track_end <file> $status  # The same, right after `source <file>`
```

With the status of `source`, a file with a syntax error (126) keeps the status 0, so `zfiles` and `zconfig status` show it as not loaded; its time is recorded all the same. Any other status is not an error: a file that ends with `[[ -f x ]] && source x` returns 1 although it has loaded.

Tracking works in interactive shells only. Which files use it, and the file templates, are described in [GUIDELINES.md](GUIDELINES.md#file-types-and-their-rules). The files of the user in `$ZCONFDIR` need no tracking calls: zconfig tracks them when it loads them ([USER.md](USER.md)).

`zfile_dir <file>` sets `REPLY` to the directory shown in reports: `user`, or `user/<subdir>`, for a file of the user, otherwise the name of the directory of the file. A file of the user can have the same name as one of zconfig (e.g. `zconfig.zsh`).

## Debug Output

When `ZSH_ZFILE_DEBUG=1`, each tracked file prints its load time:

```
user/zconfig.zsh     —     0.06 ms
zconfig.zsh          —     0.15 ms
modules.zsh          —     0.45 ms
user/lib/mylib.zsh   —     0.05 ms
```

## Reporting

```zsh
# Show full report
zfiles
```

Example output:

```
1. ✓ .zshenv                                    12.45 ms  zsh
2. ✓   zfiles.zsh                                0.23 ms  inc
3. ✓   env.zsh                                   1.12 ms  inc
4. ✓   zshrc.zsh                                 0.04 ms  user
5. ✓ .zshrc                                     67.94 ms  zsh
6. ✓   zsh-history-substring-search.plugin.zsh   1.87 ms  plugins
                                                80.39 ms  total
```

- **The status** of a file that did not load to the end is `✗`, and `zfiles` then returns 1.
- **The name column** is as wide as the longest name with its indent, so the times and directories stay in line.
- **The total** is the sum of the startup files (`.zshenv`, `.zshrc`, ...) only, as each of them includes the files it sources. `zinfo` shows the same value as `startup` ([INSTALL.md](INSTALL.md#describing-the-installation)); both use `get_startup_time`.
- **Times** follow `LC_NUMERIC`, e.g. `0,24 ms` in a Polish locale.
- The directory of the files of the user is shown in another color.

**Color coding:**
- Green: < 1ms
- White: 1-5ms
- Yellow: 5-10ms
- Red: > 10ms
