# zconfig: Application Recipes (zapp)

Part of [zconfig](../README.md) documentation.
`zapp` installs applications and connects them to their configuration, using one declarative recipe per application. It is how a new machine goes from "zconfig installed" to "all my tools work the way I expect".

A recipe can manage a package, dependencies, configuration symlinks, setup actions, or any combination of them. Bundles group recipes.

## Components

| Component | Role |
|-----------|------|
| `functions/zapp` | User command: runs actions and prints all messages |
| `lib/recipes.zsh` | Finds, reads and validates recipes, and finds their links and the state of these; also for `zdotfiles` |
| `recipes/<id>.kdl` | Recipes and bundles of zconfig ([KDL 2](https://kdl.dev/) files) |
| `$ZCONFDIR/recipes/<id>.kdl` | [Your own ones](#your-own-recipes) |
| `lib/apps.zsh` | Non-interactive package-manager layer (`app_install`, `app_upgrade`, `app_remove`, ...) and the Python environment (`app_python_env_sync`); no user output, no config handling |
| `functions/lns` | Creates symlinks, backing up an existing target to `<target>.bak`, or `<target>.bak.<timestamp>` if that name is taken |
| `$DOTSDIR` | Dotfiles repository, the source of linked configuration: one directory per program, as in `~/.config` |

## Requirements

- [dasel](https://github.com/TomWright/dasel) 3.10 or newer reads the KDL files. It is required for every action, and `install.sh` installs it.
- `$DOTSDIR` (`~/.dotfiles`) is optional. Any dotfiles repository works, and [`zdotfiles`](INSTALL.md#dotfiles-repository) clones it. The variable is always set, so check the directory. Without it, `install` and `remove` still handle packages, and `link`/`unlink` fail with an error.
- `$ZSH_RECIPES_DIR` overrides the directory of the recipes of zconfig (default: `$ZDOTDIR/recipes`).

## Usage

```zsh
zapp [options] <action> [<app>]
```

See `zapp --help` for options and examples.

| Action | Dependencies | Package | Extras | Config links | Setup |
|--------|--------------|---------|--------|--------------|-------|
| `install` | installed first | installed | installed | created | run |
| `upgrade` | - | upgraded | - | - | - |
| `remove` | preserved | removed | preserved | removed | - |
| `link` | - | - | - | created | only `when="linked"` |
| `unlink` | - | - | - | removed | - |

`install` runs the steps in the column order above. `remove` removes the package first, then the links. `link` with nothing to link, because the dotfiles have no such files or the recipe manages none, is an error. `upgrade` needs an installed application; to update the whole system, use [`zupdate`](INSTALL.md#updating).

These actions change nothing, and work on every system:

| Action | Shows |
|--------|-------|
| `list [<text>]` | All recipes and bundles, or those with the text in the ID, name or description: where each comes from (`zconfig` or `user`), and its limits. It asks no package manager |
| `status [<app>]` | What is installed, by which manager, and the state of the links: for every recipe, or for one recipe or the elements of a bundle |
| `show <app>` | The parsed recipe or bundle |
| `verify [<app>]` | Mistakes in all recipes, or in one: KDL syntax, the schema with unknown fields, and dependencies or includes that do not exist |

In `status`, `installed (not by brew)` means that the command exists, but the manager of the recipe does not have the package. Recipes for another system are skipped.

The first run of [`zdotfiles`](INSTALL.md#dotfiles-repository) calls `link` for `git` and the utilities of the installer. A recipe is used there when its ID is the name of the command in `install.sh`.

`--test` shows what would be done and changes nothing.

`install` and `upgrade` show the version of the application at the end, and only when its links are in place: showing it runs the program, which can write its default configuration.

`--quiet` hides routine output; the output of a failed child command is still shown. Nested recipes always run quietly.

Without a recipe, `install` only suggests what to do: a similar ID, the command of the package manager, and `zconfig recipe <app>`.

## Your Own Recipes

`zconfig recipe <name>` creates or opens `$ZCONFDIR/recipes/<name>.kdl` (see [USER.md](USER.md#managing-with-zconfig)). A recipe there comes before the one of zconfig with the same ID, in every role: as the given application, a dependency, an extra or an element of a bundle. Recipes and bundles share one set of IDs. An invalid recipe of yours is an error: the one of zconfig is not used instead.

## Recipe Format (schema 1)

The file name must match the `id`: `recipes/example.kdl` contains `recipe id="example"`. An ID has letters, digits, `_` and `-`. This recipe shows all nodes; real recipes are usually much shorter.

```kdl
/- kdl-version 2

recipe id="example" schema=1 {
    name "Example"
    description "Short description"
    homepage "https://example.com/"
    command "example"
    os "macos" "linux"

    dependencies {
        install id="python"
    }

    install package="example-package" apt="example"

    extras {
        install id="ripgrep"
    }

    config {
        link source="example/themes" target="$XDG_DATA_HOME/example/themes"
    }

    setup {
        mkdir path="$XDG_STATE_HOME/example"
        run label="First run setup" when="new" command="example --init"
        run label="Log in" interactive=#true command="example login"
    }
}
```

| Node | Required | Description |
|------|----------|-------------|
| `recipe id schema` | Yes | `id` must match the file name; `schema` must be `1` |
| `name` | Yes | Display name |
| `description`, `homepage` | No | Shown by `show` |
| `command` | No | Executable checked after installation; a missing command is an error |
| `os` | No | `"macos"`, `"linux"` or both; without it, every system. Also in a bundle. See [Platforms](#platforms) |
| `install package` | No | Package to manage. A recipe without it manages configuration or setup only |
| `install method` | No | `brew` (default), `apt` or `pipx` |
| `install apt` | No | Name of the package in `apt`, for Linux; only with method `brew`, also for a `cask` |
| `install type` | No | `cask`; Homebrew recipes only |
| `dependencies { install id }` | No | Recipes or bundles installed before the package; each must exist |
| `extras { install id }` | No | Installed after the package: as a recipe if there is one with this ID, otherwise as a package of that name |
| `config dir` | No | Directory for the automatic link (default: `id`) |
| `config auto` | No | `false` disables the automatic link (default: `true`) |
| `config { link source target }` | No | Additional link; `target` defaults to `$CONFDIR/<source>` |
| `setup { mkdir path when }` | No | Directory to create |
| `setup { run command label when interactive }` | No | Command run with `eval` in the current shell |

`when` is one of:

- `always` (default): with every `install`.
- `new`: with `install`, if the package was installed during this run.
- `linked`: with `install` and `link`, if at least one link of the recipe leads to `$DOTSDIR` afterwards.

A command can leave messages in the array `setup_warnings`. `zapp` shows them as warnings, also in quiet mode and for nested recipes, where the output of a successful command is hidden. The `python` recipe reports this way what it could not restore when it [rebuilds its environment](INSTALL.md#python-environment).

`interactive=#true` is for commands that ask questions. Such a command uses the terminal also in quiet mode and in a bundle; without a terminal it is skipped with a warning.

### Platforms

On a system that is not in `os`, `install`, `upgrade`, `remove`, `link` and `unlink` end with an error, also with `--test`. A bundle and `extras` skip such a recipe and go on; as a dependency, it is an error.

### Package Manager Selection

- The default method is `brew` on every platform. With the `apt` attribute, Linux uses `apt`, as the installer does for its [utilities](INSTALL.md#quick-install-recommended).
- With the `apt` attribute, a package that Linux already has from the other manager counts as installed, and `upgrade` and `remove` use that manager.
- `type="cask"` with the `apt` attribute is for an application that is a cask on macOS and an `apt` package on Linux. The type is used only with Homebrew: also on Linux, for a cask installed there.
- `--brew` and `--apt` override all this for system-package recipes, and are passed on to nested recipes. `--apt` uses the name in `apt`, or in `package` without it. `--brew` keeps the type, so it installs the cask.
- `pipx` recipes are not overridden; they still pass the option on to their dependencies.
- A `cask` recipe without the `apt` attribute cannot be forced to `--apt`.

### Configuration Links

The automatic link is `$CONFDIR/<dir>` → `$DOTSDIR/<dir>`. If the source does not exist, the application keeps its default configuration.

Links go through `~/.dotfiles`, also when it is a symlink to a repository elsewhere, so that moving the repository means changing one link. `link` replaces a link that reaches the same directory another way, and `unlink` leaves it alone.

`source` of an additional link is relative to `$DOTSDIR`. It can be a single file, for an application that keeps something private to the machine next to its settings: the `gh` recipe links only `config.yml`, because `hosts.yml` in the same folder is the login.

These variables are expanded in `target` and `mkdir path`, as `$NAME` or `${NAME}`: `HOME`, `CONFDIR`, `DOTSDIR`, `VENVDIR`, `XDG_CONFIG_HOME`, `XDG_DATA_HOME`, `XDG_CACHE_HOME`, `XDG_STATE_HOME`.

## Bundle Format (schema 1)

```kdl
/- kdl-version 2

bundle id="terminal" schema=1 {
    name "Terminal tools"
    description "Terminal utilities and file managers"

    include id="cli"
    include id="mc"
    include id="yazi"
}
```

At least one `include` is required. Includes may be recipes or other bundles, and the action is applied to each of them.

Elements with nothing to link, or not installed for `upgrade`, are skipped and listed at the end; when there are no others, it is an error.

Within one run, every recipe is processed once. Circular dependencies are detected and reported as an error.

## Safety Rules

These rules protect the dotfiles repository. Any change to `zapp` must keep them.

- `remove` and `unlink` never remove or modify real files.
- Only a symlink verified to point at its expected source in `$DOTSDIR` is removed. Anything else is preserved.
- `rm` is never recursive, and it never receives a source path. The one exception is outside of links: `app_python_env_sync`, which the `python` recipe calls, removes only `$VENVDIR/python` and `$VENVDIR/python.old` (see [INSTALL.md](INSTALL.md#python-environment)).
- A source must be inside `$DOTSDIR`, and a link path must be outside it.
- All managed paths are checked before any action that changes state.
- `install` and `link` back up an existing file or directory with `lns` before linking.

## Adding a Recipe

1. Create `recipes/<id>.kdl`; use the simplest existing recipe with the same features as a starting point. For a recipe of your own, use `zconfig recipe <id>`.
2. Use `config auto=false` when the application has no configuration in `$DOTSDIR`.
3. Run `zapp verify <id>`, `zapp show <id>` and `zapp -t install <id>`.

## Known Gaps

- The tests use stand-ins for the package managers, so real installations are not tested.
- `status` finds an application installed without the package manager only by its command, so not one without a `command` in `PATH`.
