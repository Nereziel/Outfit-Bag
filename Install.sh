#!/usr/bin/env bash
# Outfit-Bag installer for Linux: for a Windows runner (.exe) under Proton or Wine, PengVIn's run.sh for example.
# Finds the runner and the game by itself, copies the mod there and, if needed, links the game folder.
# Works offline, needs no root and changes no game file. Start it with:   bash Install.sh
# Also: bash Install.sh --runner <folder> --game <folder> --yes (asks nothing)   --look <folder> (where to search, may be repeated)
set -u
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P) || exit 1
said=''
say() { printf '%b%s%b\n' "${2:-}" "$1" "${2:+\033[0m}"; said+="$1"$'\n'; }
RED='\033[31m' GREEN='\033[32m' CYAN='\033[36m' YELLOW='\033[33m'
# What happened, for asking for help. Your home folder's name is left out.
save_log() {
    local text=$said
    [ -n "${HOME:-}" ] && [ "$HOME" != / ] && text=${text//"$HOME"/'~'}
    { printf '%s' "$text" > "$here/install-log.txt"; } 2>/dev/null
    return 0
}
stop() {
    say ''
    say "$1" "$RED"
    say 'Need help? Send the file install-log.txt from this folder.'
    save_log
    exit 1
}
broken() { stop "Something went wrong: $1
Is the disk full, or is the folder not yours to write in? You can run the installer again; it does no harm."; }

runner='' game='' yes='' look=()
while [ $# -gt 0 ]; do
    case $1 in
        --yes | -y) yes=1 ;;
        --runner | --game | --look)
            [ $# -ge 2 ] || stop "$1 needs a folder after it."
            case $1 in --runner) runner=$2 ;; --game) game=$2 ;; *) look+=("$2") ;; esac
            shift ;;
        *) stop "Unknown option: $1
Use: bash Install.sh [--runner <folder>] [--game <folder>] [--yes]" ;;
    esac
    shift
done

# Linux tells "Plugins" from "plugins", Wine does not. Gives the path as it is really spelled.
real() {
    local at=$1 rest=$2 part hit
    while [ -n "$rest" ]; do
        part=${rest%%/*}
        if [ "$part" = "$rest" ]; then rest=''; else rest=${rest#*/}; fi
        if [ ! -e "$at/$part" ] && [ ! -L "$at/$part" ] && [ -d "$at" ]; then
            hit=$(find "$at/" -mindepth 1 -maxdepth 1 -iname "$part" -print -quit 2>/dev/null)
            [ -n "$hit" ] && part=${hit##*/}
        fi
        at=$at/$part
    done
    printf '%s' "$at"
}
has() { [ -e "$(real "$1" "$2")" ]; }
is_runner() { [ -d "$1" ] && has "$1" plugins/vise-luau.asi && [ -n "$(find "$1/" -maxdepth 1 -type f -iname '*.exe' -print -quit 2>/dev/null)" ]; }
is_native() { [ -d "$1" ] && has "$1" plugins/libvise-luau.so && ! has "$1" plugins/vise-luau.asi; }
is_game() { [ -d "$1" ] && has "$1" data/ttdb/props/ttdb_props_1_3.ttpf; }
full() { (cd -- "$1" 2>/dev/null && pwd -P); }
# A nearly right folder is good enough: the one above, "plugins", "data" and so on
near() { # test, folder, places below
    local test=$1 folder t b
    folder=$(full "$2") || return 1
    [ -n "$folder" ] || return 1
    shift 2
    for t in "$folder" "${@/#/$folder/}" "$(dirname -- "$folder")" "$(dirname -- "$(dirname -- "$folder")")"; do
        "$test" "$t" && { full "$t"; return 0; }
    done
    for t in "$folder"/*/; do
        for b in "${t%/}" "${@/#/$t}"; do
            "$test" "$b" && { full "$b"; return 0; }
        done
    done
    return 1
}
BELOW=(bin release target/x86_64-pc-windows-msvc/release target/release)
near_runner() { near is_runner "$1" "${BELOW[@]}"; }
near_native() { near is_native "$1" "${BELOW[@]}" target/x86_64-unknown-linux-gnu/release; }
near_game() { near is_game "$1" Game game; }

# Looks once through the usual places, for half a minute at most, and never follows links
looked='' runners=() natives=() games=()
search() {
    [ -n "$looked" ] && return
    looked=1
    local places=() p file dir more=()
    if [ ${#look[@]} -gt 0 ]; then
        places=("${look[@]}")
    else
        IFS=: read -ra more <<< "${VISE_LINUX_RUNNERS_DIR:-}"
        for p in "${PENGVIN_DIR:-}" "${more[@]}" "$(dirname -- "$here")" "${HOME:-}" /opt /run/media /media /mnt; do
            [ -n "$p" ] && [ "$p" != / ] && [ -d "$p" ] && places+=("$p")
        done
    fi
    [ ${#places[@]} -gt 0 ] || return
    say 'Looking for your runner and your game (up to half a minute)...'
    while IFS= read -r -d '' file; do
        dir=$(dirname -- "$(dirname -- "$file")")
        case ${file,,} in
            */vise-luau.asi) is_runner "$dir" && runners+=("$(full "$dir")") ;;
            */libvise-luau.so) is_native "$dir" && natives+=("$(full "$dir")") ;;
            *) dir=$(dirname -- "$(dirname -- "$dir")"); is_game "$dir" && games+=("$(full "$dir")") ;;
        esac
    done < <(timeout 30 find "${places[@]}" -maxdepth 10 \
        \( -type d \( -name node_modules -o -name .cache -o -name .git -o -name .cargo -o -name .rustup -o -name '.Trash*' -o -name proc -o -name sys \) -prune \) -o \
        -type f \( -ipath '*/plugins/vise-luau.asi' -o -ipath '*/plugins/libvise-luau.so' -o -ipath '*/data/ttdb/props/ttdb_props_1_3.ttpf' \) -print0 2>/dev/null)
    [ ${#runners[@]} -gt 0 ] && mapfile -t runners < <(printf '%s\n' "${runners[@]}" | sort -u)
    [ ${#games[@]} -gt 0 ] && mapfile -t games < <(printf '%s\n' "${games[@]}" | sort -u)
    return 0
}
answer=''
ask() {
    printf '%s ' "$1"
    IFS= read -r answer || { printf '\n'; stop 'No answer. Open a terminal in this folder and run:  bash Install.sh'; }
}
picked=''
pick() { # what, folders...
    local what=$1 i
    shift
    picked=''
    say ''
    if [ $# -eq 1 ]; then
        say "Found your $what:" "$CYAN"
        say "  $1"
        [ -n "$yes" ] || ask 'Use it? Press Enter for yes, or type N to choose another folder:'
        case $answer in [nN]*) answer='' ;; *) picked=$1 ;; esac
        return 0
    fi
    say "Found more than one $what:" "$CYAN"
    i=1
    for p in "$@"; do say "  $i  $p"; i=$((i + 1)); done
    [ -z "$yes" ] || stop "More than one $what, and nothing may be asked. Nothing was installed."
    while :; do
        ask 'Type its number and press Enter, or 0 to choose another folder:'
        [ "$answer" = 0 ] && return 0
        if [[ $answer =~ ^[1-9][0-9]?$ ]] && [ "$answer" -le $# ]; then picked=${!answer}; return 0; fi
    done
}
typed() { # text
    [ -z "$yes" ] || stop "$1
Not found, and nothing may be asked. Nothing was installed."
    say "$1" "$YELLOW"
    ask 'Type or drag the folder here and press Enter (nothing = stop):'
    [ -n "$answer" ] || stop 'Cancelled. Nothing was installed.'
    # dragged in: with quotes, a space at the end, or as an address
    answer=${answer%"${answer##*[![:space:]]}"}
    answer=${answer#file://}
    case $answer in \'*\' | \"*\") answer=${answer:1:${#answer}-2} ;; esac
    case $answer in '~' | '~/'*) answer=${HOME:-}${answer#'~'} ;; esac
    [ -d "$answer" ] || answer=${answer//\\ / }
}
NATIVE='This is the native Linux version of a runner. It can not show the bags yet: VISE has no Linux version of the two plugins
that load their models and colors (vise-vfs and vise-textures). The mod needs a Windows runner (.exe) under Proton or Wine.
Nothing was installed.'

version=$(sed -nE 's/.*log\("(Outfit-Bag|version) ([0-9.]+).*/\2/p' "$here/scripts/outfit_bag.luau" 2>/dev/null | tail -n 1)
say "Outfit-Bag ${version:-?}, Linux installer (Proton / Wine)"
parts=(mods/stream/addon mods/textures/outfit_bag scripts/outfit_bag scripts/outfit_bag.luau)
if [ -f "$here/plugins/outfit-bag-ammo.asi" ]; then parts+=(plugins/outfit-bag-ammo.asi); fi
for part in "${parts[@]}"; do
    [ -e "$here/$part" ] || stop "$part is missing beside the installer. Extract the whole ZIP, then run Install.sh in the new folder."
done

# ---- 1. The runner ----
if [ -n "$runner" ]; then
    found=$(near_runner "$runner") || {
        near_native "$runner" > /dev/null && stop "$NATIVE"
        stop "There is no Windows runner with VISE in $runner. Nothing was installed."
    }
    runner=$found
else
    search
    if [ ${#runners[@]} -gt 0 ]; then
        pick runner "${runners[@]}"
        runner=$picked
    elif [ ${#natives[@]} -gt 0 ]; then
        say "  ${natives[0]}"
        stop "$NATIVE"
    else
        say 'Your runner was not found by itself.' "$YELLOW"
    fi
    while [ -z "$runner" ]; do
        typed 'Which folder is your GTA VI runner in (the one with the .exe and "plugins")?'
        runner=$(near_runner "$answer") || {
            near_native "$answer" > /dev/null && stop "$NATIVE"
            say "There is no Windows runner with VISE in $answer. Try another folder." "$YELLOW"
        }
    done
fi
old=()
for f in plugins/vise-vfs.asi plugins/vise-textures.asi scripts/lib/body_prop.luau scripts/lib/ui_kit.luau; do
    has "$runner" "$f" || old+=("$f")
done
[ ${#old[@]} -eq 0 ] || stop "The VISE in this runner is too old or not complete. Install VISE 0.9.5 for Windows there first, then run this again.
Runner: $runner
Missing: ${old[*]}
Nothing was installed."
# Wine shows a program as Z:\home\you\...\runner.exe, or as it was started
for f in /proc/[0-9]*/cmdline; do
    line=$(tr '\0\\' ' /' 2>/dev/null < "$f") || continue
    case ${line,,} in *"${runner,,}"/*.exe*) stop 'The game is running. Close it, then run the installer again. Nothing was installed.' ;; esac
done
[ -w "$runner" ] || stop "You may not write in $runner. Nothing was installed."

# ---- 2. The game: vise-textures wants it beside the runner's .exe, or as a folder "game" next to the runner's folder ----
up=$(dirname -- "$runner")
link=$(real "$up" game)
make_link='' drop_link=''
if ! is_game "$runner" && ! is_game "$link"; then
    if [ -L "$link" ]; then
        drop_link=file # a link to nowhere, or to the wrong folder
    elif [ -d "$link" ] && [ -z "$(ls -A -- "$link" 2>/dev/null)" ]; then
        drop_link=folder
    elif [ -e "$link" ]; then
        stop "There is a folder called \"game\" next to your runner that is not GTA VI. Rename it, then run the installer again.
  $link
Nothing was installed."
    fi
    [ -w "$up" ] || stop "You may not write in $up, and a link to the game must go there. Nothing was installed."
    if [ -n "$game" ]; then
        found=$(near_game "$game") || stop "$game is not the GTA VI folder (data/ttdb is missing). Nothing was installed."
        game=$found
    else
        # the runner's own settings may say where it is; only believed when the game is really there
        dir=$runner
        for _ in 1 2 3 4 5; do
            for f in "$dir"/*.toml; do
                [ -f "$f" ] && [ -z "$game" ] || continue
                while IFS= read -r line; do
                    line=${line//\\\\/\\}
                    line=${line//\\//}
                    line=${line#[zZ]:}
                    case $line in /*) ;; *) line=$dir/$line ;; esac
                    [ -z "$game" ] && game=$(near_game "$line")
                done < <(sed -nE "s/^[[:space:]]*(game|game_dir|game_path|game_root)[[:space:]]*=[[:space:]]*[\"']([^\"']+)[\"'].*/\2/p" "$f" | tr -d '\r')
            done
            [ "$dir" = / ] && break
            dir=$(dirname -- "$dir")
        done
        if [ -n "$game" ]; then
            say ''
            say "Your game (from the runner's settings):" "$CYAN"
            say "  $game"
        else
            search
            if [ ${#games[@]} -gt 0 ]; then
                pick 'GTA VI folder' "${games[@]}"
                game=$picked
            else
                say 'Your game was not found by itself.' "$YELLOW"
            fi
        fi
        while [ -z "$game" ]; do
            typed 'Which folder is your GTA VI game in (the one with "data", "common.rpf" and "levels.rpf")?'
            game=$(near_game "$answer") || say "$answer is not the GTA VI folder. Try another one." "$YELLOW"
        done
    fi
    make_link=1
fi

# ---- 3. Copy ----
say ''
say 'Installing...'
script=$(real "$runner" scripts/outfit_bag.luau)
if [ -f "$script" ] && ! cmp -s -- "$script" "$here/scripts/outfit_bag.luau"; then
    cp -f -- "$script" "$script.old" || broken 'your previous script could not be kept.'
    say 'Your previous script is kept as scripts/outfit_bag.luau.old'
fi
count=0
for part in "${parts[@]}"; do
    to=$(real "$runner" "$part")
    if [ -f "$here/$part" ]; then
        files=("$here/$part")
        to=$(dirname -- "$to")
    else
        files=("$here/$part"/*)
    fi
    mkdir -p -- "$to" || broken "$to could not be made."
    for f in "${files[@]}"; do
        [ -f "$f" ] || continue
        new=$to/${f##*/}
        [ "$part" = scripts/outfit_bag.luau ] && new=$script
        { cp -f -- "$f" "$new" && cmp -s -- "$f" "$new"; } || broken "${f##*/} was not copied completely."
        count=$((count + 1))
    done
done
if [ -n "$make_link" ]; then
    # only ever a link or an empty folder: this can't delete files
    case $drop_link in file) rm -f -- "$link" ;; folder) rmdir -- "$link" ;; esac
    { ln -s -- "$game" "$link" && is_game "$link"; } || broken "the link to your game folder could not be made: $link"
    say 'Linked your game folder next to the runner, so the bags get their colors. To undo, delete only the link "game".'
fi

# ---- 4. Copied by hand to a wrong place before? Only this mod's own files are tidied, and they go into a folder, not away ----
moved=0
for d in . plugins scripts mods addon stream stream/addon plugins/addon plugins/stream plugins/stream/addon plugins/mods/stream/addon \
    scripts/addon scripts/stream scripts/stream/addon scripts/mods/stream/addon mods/addon mods/stream; do
    dir=$(real "$runner" "$d")
    [ -d "$dir" ] || continue
    for f in "$dir"/obag_*.zdr "$dir"/obag_*.ztyp "$dir"/obag_*.zcd "$dir"/outfit_bag.luau; do
        [ -f "$f" ] || continue
        [ "$d" = scripts ] && [ "${f##*/}" = outfit_bag.luau ] && continue
        mkdir -p -- "$runner/outfit-bag-misplaced/$d" && mv -f -- "$f" "$runner/outfit-bag-misplaced/$d/" || broken "${f##*/} is in the wrong place and could not be moved."
        moved=$((moved + 1))
    done
done
[ $moved -eq 0 ] || say "$moved of the mod's files were in the wrong place. They are now in outfit-bag-misplaced, which you can delete."

say ''
say "Done. Outfit-Bag ${version:-?} is installed ($count files)." "$GREEN"
say "  $runner"
say ''
say "Now start the game as you always do, open a car's trunk, stand at it and press B." "$GREEN"
save_log
exit 0
