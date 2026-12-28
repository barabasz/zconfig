#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start ${0:A}

##
# Recipes of zapp (docs/ZAPP.md): finding, reading and validating the KDL files,
# and the links they manage. No messages for the user: zapp and zdotfiles print them.
# A recipe of the user in $ZCONFDIR/recipes comes before the one of zconfig with
# the same id, in every role. This file is the only place that knows it.
# Depends on: strings.zsh (str_json_flatten), files.zsh (resolve_link),
# system.zsh (is_macos), dasel
##

## Finding

# Get the file of a recipe or bundle: the user's one first, then the one of zconfig
# A broken symlink of the user is returned too, so that it is reported as an
# error instead of being passed over.
# Usage: get_recipe_file <id>
# Output: the path; also sets REPLY, and reply=(path origin overrides): origin is
# user or zconfig, overrides is 1 for a user recipe that hides one of zconfig
# Returns: 0 found, 1 not found or not a valid id, 2 invalid usage
get_recipe_file() {
    REPLY="" reply=()
    (( ARGC == 1 )) || return 2
    # The id becomes a part of a path
    [[ $1 =~ '^[[:alnum:]][[:alnum:]_-]*$' ]] || return 1
    local own=${ZSH_RECIPES_DIR:-$ZDOTDIR/recipes}/$1.kdl user=${ZCONFDIR:+$ZCONFDIR/recipes/$1.kdl}
    if [[ -n $user && ( -e $user || -L $user ) ]]; then
        reply=($user user 0)
        [[ -e $own ]] && reply[3]=1
    elif [[ -e $own ]]; then
        reply=($own zconfig 0)
    else
        return 1
    fi
    REPLY=${reply[1]}
    print -r -- $REPLY
}

# List the ids of all recipes and bundles, of zconfig and of the user
# Usage: get_recipe_ids
# Output: sorted ids, one per line; also sets reply
# Returns: 0 at least one found, 1 none, 2 invalid usage
get_recipe_ids() {
    reply=()
    (( ARGC == 0 )) || return 2
    reply=(${ZSH_RECIPES_DIR:-$ZDOTDIR/recipes}/*.kdl(N:t:r))
    [[ -n ${ZCONFDIR:-} ]] && reply+=($ZCONFDIR/recipes/*.kdl(N:t:r))
    reply=(${(uo)reply})
    (( ${#reply} )) || return 1
    print -rl -- $reply
}

# Get the id of a recipe that is the most similar to a mistyped one
# Usage: get_similar_recipe <id>
# Example: get_similar_recipe yzai -> yazi
# Output: the id; also sets REPLY
# Returns: 0 found, 1 none, 2 invalid usage
get_similar_recipe() {
    REPLY=""
    (( ARGC == 1 )) && [[ -n $1 ]] || return 2
    setopt localoptions extendedglob
    local id found=""
    get_recipe_ids >/dev/null || return 1
    # Shorter names differ from half of the recipes by one or two letters
    if (( ${#1} >= 3 )); then
        for id in $reply; do
            [[ $id == (#ia1)$1 ]] && found=$id && break
        done
        if [[ -z $found ]] && (( ${#1} >= 5 )); then
            for id in $reply; do
                [[ $id == (#ia2)$1 ]] && found=$id && break
            done
        fi
        if [[ -z $found ]]; then
            for id in $reply; do
                (( ${#id} >= 3 )) && [[ $id == (#i)*$1* || $1 == (#i)*$id* ]] && found=$id && break
            done
        fi
    fi
    REPLY=$found
    [[ -n $found ]] || return 1
    print -r -- $REPLY
}

## Reading

# Check the fields of one node against the schema (internal)
# Works on data and errors of read_recipe. A field is name[!]:type, where ! means
# required; types: text, bool, number, os, node (one at most), list (any number).
# Usage: _recipe_fields <path> <field>...
_recipe_fields() {
    local at=$1 field name kind type
    local -A known=()
    shift
    for field in $argv; do
        kind=${field#*:} name=${${field%%:*}%\!}
        known[$name]=1
        type=${data[$at.$name#]:-}
        if [[ -z $type ]]; then
            [[ $field == *\!:* ]] && errors+=("Missing required property: $at.$name")
            continue
        fi
        # dasel turns a repeated node into an array
        if [[ $type == array && $kind != list ]]; then
            errors+=("Given more than once: $at.$name")
            continue
        fi
        case $kind in
            text)   [[ $type == string && -n ${data[$at.$name]} ]] || errors+=("Invalid $at.$name: expected text") ;;
            bool)   [[ $type == bool ]] || errors+=("Invalid $at.$name: expected true or false") ;;
            number) [[ $type == number ]] || errors+=("Invalid $at.$name: expected a number") ;;
            node)   [[ $type == (object|null) ]] || errors+=("Unexpected value: $at.$name") ;;
        esac
    done
    for name in ${(f)data[$at#keys]:-}; do
        if [[ $name == '$args' ]]; then
            errors+=("Unexpected value: $at")
        elif (( ! ${+known[$name]} )); then
            errors+=("Unknown field: $at.$name")
        fi
    done
}

# Check a node that can be repeated, and copy its items to recipe (internal)
# dasel gives a single one as an object, and several as an array of objects
# Usage: _recipe_list <path> <name> <field>...
# Example: _recipe_list recipe.setup.run run 'command!:text' -> recipe[run.count], recipe[run.1.command]...
_recipe_list() {
    local at=$1 name=$2 type=${data[$1#]:-} item field
    local -i i
    shift 2
    local -a items=()
    case $type in
        "")     ;;
        array)  for (( i = 0; i < ${data[$at#count]}; i++ )); do items+=("${at}[$i]"); done ;;
        *)      items=($at) ;;
    esac
    recipe[$name.count]=${#items}
    for (( i = 1; i <= ${#items}; i++ )); do
        item=${items[i]}
        if [[ ${data[$item#]} != object ]]; then
            errors+=("Unexpected value: $item")
            continue
        fi
        _recipe_fields $item "$@"
        for field in $argv; do
            field=${${field%%:*}%\!}
            (( ${+data[$item.$field]} )) && recipe[$name.$i.$field]=${data[$item.$field]}
        done
    done
}

# Read and validate a recipe or bundle of schema 1
# The caller declares "local -A recipe=()". Keys: file, type (recipe or bundle),
# id, name, description, homepage, command, os (space-separated, empty for any),
# package, apt, method, cask (0 or 1), config.dir, config.auto (0 or 1), and lists
# with <list>.count and <list>.<n>.<field>: dependencies, extras, include, link,
# mkdir, run. Defaults are filled in.
# Usage: read_recipe <file>
# Sets: recipe, and reply to the errors
# Returns: 0 valid, 1 invalid, 2 invalid usage
read_recipe() {
    recipe=() reply=()
    (( ARGC == 1 )) || return 2
    local file=$1 json root value
    local -a errors=()
    local -A data=()
    local -i i
    recipe[file]=$file
    if [[ ! -f $file || ! -r $file ]]; then
        reply=("Cannot read the file")
        return 1
    fi
    if ! json=$(dasel -i kdl -o json < $file 2>/dev/null) || ! str_json_flatten "$json"; then
        reply=("Invalid KDL syntax")
        return 1
    fi
    data=("${(@)reply}")

    ## Root
    for value in ${(f)data[#keys]:-}; do
        if [[ $value == (recipe|bundle) && -z $root ]]; then
            root=$value
        elif [[ $value == (recipe|bundle) ]]; then
            errors+=("A file has one recipe or bundle, not both")
        else
            errors+=("Unknown node: $value")
        fi
    done
    [[ -n $root ]] || errors+=("No recipe or bundle in the file")
    [[ -n $root && ${data[$root#]} != object ]] && errors+=("A file has exactly one $root")
    if (( ! ${#errors} )) && [[ ${data[$root.schema]:-} != 1 ]]; then
        # Another schema can have other fields, so nothing else is checked
        if (( ${+data[$root.schema#]} )); then
            errors+=("Unsupported schema: ${data[$root.schema]:-none}")
        else
            errors+=("Missing required property: $root.schema")
        fi
    fi
    if (( ${#errors} )); then
        reply=("${errors[@]}")
        return 1
    fi
    recipe[type]=$root

    ## Fields of the root
    if [[ $root == bundle ]]; then
        _recipe_fields bundle 'id!:text' 'schema!:number' name:text description:text os:os 'include!:list'
    else
        _recipe_fields recipe 'id!:text' 'schema!:number' 'name!:text' description:text homepage:text \
            command:text os:os install:node dependencies:node extras:node config:node setup:node
    fi
    for value in id name description homepage command; do
        recipe[$value]=${data[$root.$value]:-}
    done
    if [[ -n ${recipe[id]} && ${recipe[id]} != ${file:t:r} ]]; then
        errors+=("Entry id '${recipe[id]}' does not match the file name '${file:t}'")
    elif [[ ! ${file:t:r} =~ '^[[:alnum:]][[:alnum:]_-]*$' ]]; then
        errors+=("Invalid id '${file:t:r}': letters, digits, '_' and '-', starting with a letter or digit")
    fi

    ## Platform: one value is text, several are the arguments of the node
    local -a systems=()
    local os_args=$root.os.'$args'
    case ${data[$root.os#]:-} in
        "")     ;;
        string) systems=("${data[$root.os]}") ;;
        *)
            for (( i = 0; i < ${data[$os_args#count]:-0}; i++ )); do
                systems+=("${data[${os_args}[$i]]:-}")
            done
            # No value, or something else than values
            [[ ${data[$root.os#keys]:-} == '$args' ]] || systems=("")
            ;;
    esac
    for value in "${systems[@]}"; do
        [[ $value == (macos|linux) ]] || errors+=("Unsupported $root.os: '$value' (macos or linux)")
    done
    recipe[os]=${(j: :)${(u)systems}}

    ## Bundle
    if [[ $root == bundle ]]; then
        _recipe_list bundle.include include 'id!:text'
        reply=("${errors[@]}")
        (( ! ${#errors} ))
        return
    fi

    ## Package
    recipe[package]="" recipe[apt]="" recipe[method]="" recipe[cask]=0
    if (( ${+data[recipe.install#]} )); then
        if [[ ${data[recipe.install#]} == null ]]; then
            errors+=("Missing required property: recipe.install.package")
        elif [[ ${data[recipe.install#]} == object ]]; then
            _recipe_fields recipe.install 'package!:text' apt:text method:text type:text
        fi
        recipe[package]=${data[recipe.install.package]:-}
        recipe[apt]=${data[recipe.install.apt]:-}
        recipe[method]=${data[recipe.install.method]:-brew}
        value=${data[recipe.install.type]:-}
        [[ ${recipe[method]} == (brew|apt|pipx) ]] ||
            errors+=("Unsupported recipe.install.method: '${recipe[method]}' (brew, apt or pipx)")
        if [[ -n $value ]]; then
            recipe[cask]=1
            [[ $value == cask ]] || errors+=("Unsupported recipe.install.type: '$value' (cask)")
            [[ ${recipe[method]} == brew ]] || errors+=("recipe.install.type works only with method brew")
        fi
        if [[ -n ${recipe[apt]} ]] && { [[ ${recipe[method]} != brew || -n $value ]] }; then
            errors+=("recipe.install.apt cannot be used with method ${recipe[method]}${value:+ and type $value}")
        fi
    fi

    ## Configuration
    (( ${+data[recipe.config#]} )) && _recipe_fields recipe.config dir:text auto:bool link:list
    recipe[config.dir]=${data[recipe.config.dir]:-${recipe[id]}}
    recipe[config.auto]=1
    [[ ${data[recipe.config.auto]:-} == false ]] && recipe[config.auto]=0
    _recipe_list recipe.config.link link 'source!:text' target:text

    ## Nested recipes
    for value in dependencies extras; do
        (( ${+data[recipe.$value#]} )) && _recipe_fields recipe.$value install:list
        _recipe_list recipe.$value.install $value 'id!:text'
    done

    ## Setup
    (( ${+data[recipe.setup#]} )) && _recipe_fields recipe.setup mkdir:list run:list
    _recipe_list recipe.setup.mkdir mkdir 'path!:text' when:text
    _recipe_list recipe.setup.run run 'command!:text' label:text when:text interactive:bool
    for json in mkdir run; do
        for (( i = 1; i <= ${recipe[$json.count]}; i++ )); do
            value=${recipe[$json.$i.when]:=always}
            [[ $value == (always|new|linked) ]] ||
                errors+=("Unsupported recipe.setup.$json.when: '$value' (always, new or linked)")
        done
    done

    reply=("${errors[@]}")
    (( ! ${#errors} ))
}

# Check whether the recipe read by read_recipe is for this system
# Usage: is_recipe_supported
# Reads: recipe of the caller
# Returns: 0 true, 1 false, 2 invalid usage
is_recipe_supported() {
    (( ARGC == 0 )) || return 2
    [[ -z ${recipe[os]} ]] && return 0
    local system=linux
    is_macos && system=macos
    [[ " ${recipe[os]} " == *" $system "* ]]
}

## Links

# Expand the variables allowed in the paths of a recipe (docs/ZAPP.md), as $NAME or ${NAME}
# Usage: expand_recipe_path <text>
# Output: the path; also sets REPLY
# Returns: 0 success, 1 the text needs DOTSDIR, which is not set, 2 invalid usage
expand_recipe_path() {
    REPLY=""
    (( ARGC == 1 )) || return 2
    local value=$1 name
    local -A values=(
        CONFDIR         "${CONFDIR:-${XDG_CONFIG_HOME:-$HOME/.config}}"
        XDG_CONFIG_HOME "${XDG_CONFIG_HOME:-${CONFDIR:-$HOME/.config}}"
        XDG_DATA_HOME   "${XDG_DATA_HOME:-$HOME/.local/share}"
        XDG_CACHE_HOME  "${XDG_CACHE_HOME:-$HOME/.cache}"
        XDG_STATE_HOME  "${XDG_STATE_HOME:-$HOME/.local/state}"
        VENVDIR         "${VENVDIR:-$HOME/.local/venv}"
        DOTSDIR         "${DOTSDIR:-}"
        HOME            "$HOME"
    )
    # An empty prefix would turn $DOTSDIR/x into /x
    [[ -z ${DOTSDIR:-} && $value == *\$(DOTSDIR|\{DOTSDIR\})* ]] && return 1
    for name in ${(k)values}; do
        value=${value//\$\{$name\}/${values[$name]}}
        value=${value//\$$name/${values[$name]}}
    done
    REPLY=$value
    print -r -- $REPLY
}

# Get the links of the recipe read by read_recipe, whether they exist or not
# Usage: get_recipe_links
# Reads: recipe of the caller
# Output: the path of a link and its source in DOTSDIR, one per line, the automatic
# link first; also sets reply
# Returns: 0 success (reply can be empty), 1 no dotfiles repository, 2 invalid usage
get_recipe_links() {
    reply=()
    (( ARGC == 0 )) || return 2
    [[ -n ${DOTSDIR:-} && -d $DOTSDIR ]] || return 1
    local source
    local -a links=()
    local -i i
    if (( recipe[config.auto] )); then
        expand_recipe_path '$CONFDIR'/${recipe[config.dir]} >/dev/null
        links+=($REPLY $DOTSDIR/${recipe[config.dir]})
    fi
    for (( i = 1; i <= recipe[link.count]; i++ )); do
        source=${recipe[link.$i.source]}
        expand_recipe_path "${recipe[link.$i.target]:-\$CONFDIR/$source}" >/dev/null
        links+=($REPLY $DOTSDIR/$source)
    done
    reply=("${links[@]}")
    (( ${#reply} )) && print -rl -- $reply
    return 0
}

# Check whether a path is in DOTSDIR, without following its last component: if a
# parent directory leads there, replacing or removing the path would change the
# repository
# Usage: is_in_dotfiles <path>
# Returns: 0 true, 1 false, 2 invalid usage
is_in_dotfiles() {
    (( ARGC == 1 )) && [[ -n $1 ]] || return 2
    [[ -n ${DOTSDIR:-} ]] || return 1
    local dots_root=${DOTSDIR:A} candidate=${1:h:A}/${1:t}
    [[ $candidate == $dots_root || $candidate == $dots_root/* ]]
}

# Get the state of a link managed by a recipe
# Usage: get_recipe_link_state <source> <link>
# Output: one of: no source, linked, missing, other link, file, directory, object;
# also sets REPLY, and reply=(state [where the link leads])
# Returns: 0 linked, 1 any other state, 2 invalid usage
get_recipe_link_state() {
    REPLY="" reply=()
    (( ARGC == 2 )) || return 2
    local source=${1:a} link=$2 current=""
    if [[ -L $link ]]; then
        # The text of the link, not where it ends: a link to the same files past
        # ~/.dotfiles would break when the repository moves
        resolve_link $link >/dev/null
        current=$REPLY
    fi
    if [[ ! -e $source && ! -L $source ]]; then
        reply=("no source")
    elif [[ -L $link && $current == $source ]]; then
        reply=(linked)
    elif [[ -L $link ]]; then
        reply=("other link")
    elif [[ -f $link ]]; then
        reply=(file)
    elif [[ -d $link ]]; then
        reply=(directory)
    elif [[ -e $link ]]; then
        reply=(object)
    else
        reply=(missing)
    fi
    [[ -n $current ]] && reply+=($current)
    REPLY=${reply[1]}
    print -r -- $REPLY
    [[ $REPLY == linked ]]
}

# Shell files tracking - keep at the end
zfile_track_end ${0:A}
