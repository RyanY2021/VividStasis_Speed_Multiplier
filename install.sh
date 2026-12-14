#!/usr/bin/env bash
# Installs the mods of this release into vivid/stasis, the Windows game, when it
# runs through Steam (Proton) on Linux or a Steam Deck, or through Wine on a Mac.
# On Windows, use install-windows.bat instead.
#
#   bash install.sh [game folder or its data.win]              install or update
#   bash install.sh --uninstall [game folder or its data.win]  put the original back
#
# Options: --force applies the mods again when they are already installed;
#          --yes answers yes to every question.
#
# Without a folder, the game is looked for in the Steam libraries. The game's own
# data.win is kept as data.win.original, the mods in mods/ are applied to it, and
# the result becomes the new data.win. Saves are not touched.
#
# Mods from another download (for example Break Skip) that are in the game now
# are not in the new data.win unless their folder is in mods/ here: the
# installer says so and asks before it goes on.
#
# The mods are applied with UndertaleModTool's command-line tool, version 0.9.2.0.
# When it is not in UTMT_CLI/ yet, it is downloaded from its GitHub release and
# its SHA-256 is checked (VSMODS_UTMT_ZIP=<file> uses a zip you downloaded).
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RELEASE="$(tr -d ' \r\n' < "$HERE/VERSION")"
# What the installer's notes in the game folder call this release. (Not the bare
# version: another mod's installer must never take it for its own release.)
RELEASE_ID="VividStasis_Speed_Multiplier $RELEASE"
MODS_DIR="$HERE/mods"
LOADER="$HERE/tools/mods/apply_mods.csx"
CLI_DIR="$HERE/UTMT_CLI"
LOG="$HERE/install.log"
UTMT_VERSION="0.9.2.0"
UTMT_DOWNLOADS="https://github.com/UnderminersTeam/UndertaleModTool/releases/download/$UTMT_VERSION"

# The game's own data.win (SHA-256) for the versions these mods were made for.
known_game() {
    case "$1" in
        73e98f6c77f66675af9ce5cc52e4710457e4eefc82e91ef245b7d9ba12c15e45) echo "6.2.2.2 (Steam)" ;;
        84129efbcf0085fb11bd505fc4bde8c3b91fee3832e13abef728f9e9eaa5ef2c) echo "1.0.0 (offline release)" ;;
        *) return 1 ;;
    esac
}

say() { printf '%s\n' "$*"; }
die() { printf '\nError: %s\n' "$*" >&2; exit 1; }

MODE=install
FORCE=0
YES=0
GAME_ARG=""
for arg in "$@"; do
    case "$arg" in
        --uninstall) MODE=uninstall ;;
        --force) FORCE=1 ;;
        --yes) YES=1 ;;
        -h|--help) sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        -*) die "unknown option: $arg (see: bash install.sh --help)" ;;
        *) GAME_ARG="$arg" ;;
    esac
done

# ask "question" y|n: the answer typed in the terminal, or the default without one.
ask() {
    local answer=""
    if [ "$YES" = 1 ]; then return 0; fi
    if [ -t 0 ]; then read -r -p "$1 " answer || true; fi
    case "${answer:-$2}" in [Yy]*) return 0 ;; *) return 1 ;; esac
}
sha256() {
    if command -v sha256sum > /dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1
    else shasum -a 256 "$1" | cut -d' ' -f1; fi
}
file_size() { stat -c %s "$1" 2> /dev/null || stat -f %z "$1"; }
marker_get() { sed -n "s/^$1=//p" "$MARKER" 2> /dev/null | head -1; }
game_running() { pgrep -fi 'vividstasis\.exe' > /dev/null 2>&1; }

# The mods in mods/ that the loader applies (their mod.json says "enabled":
# true), one "id version" per line, the way the loader and the notes in the game
# folder name them.
release_mods() {
    local file id version
    for file in "$MODS_DIR"/*/mod.json; do
        [ -f "$file" ] || continue
        grep -Eq '"enabled"[[:space:]]*:[[:space:]]*true' "$file" || continue
        id="$(sed -n 's/.*"id"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$file" | head -1)"
        version="$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$file" | head -1)"
        if [ -n "$id" ]; then printf '%s %s\n' "$id" "$version"; fi
    done
}
# The mods the notes in the game folder say are in data.win, one "id version" per line.
installed_mods() {
    marker_get mods | tr ',' '\n' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//' | grep . || true
}
# has_line <lines> <line>: is <line> one of <lines>?
has_line() { printf '%s\n' "$1" | grep -qxF -- "$2"; }
# other_mods <installed lines> <release lines>: the installed mods whose id is
# not one of the release's, as "a 1.0, b 2.0".
other_mods() {
    local line ids out=""
    ids="$(printf '%s\n' "$2" | cut -d' ' -f1)"
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        if ! has_line "$ids" "${line%% *}"; then out="${out:+$out, }$line"; fi
    done <<< "$1"
    printf '%s' "$out"
}
join_lines() { printf '%s\n' "$1" | paste -sd, - | sed 's/,/, /g'; }

# Steam library folders: Steam's own folder and those in its libraryfolders.vdf.
steam_libraries() {
    local root
    for root in "$HOME/.steam/steam" "$HOME/.local/share/Steam" \
                "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam"; do
        [ -d "$root/steamapps" ] || continue
        printf '%s\n' "$root"
        if [ -f "$root/steamapps/libraryfolders.vdf" ]; then
            sed -n 's/^[[:space:]]*"path"[[:space:]]*"\(.*\)"[[:space:]]*$/\1/p' "$root/steamapps/libraryfolders.vdf"
        fi
    done
}

# Game folders found in the Steam libraries: a data.win next to VIVIDSTASIS.exe.
find_games() {
    local lib dir
    steam_libraries | while IFS= read -r lib; do
        for dir in "$lib"/steamapps/common/*/; do
            [ -f "$dir/data.win" ] || continue
            if ls "$dir" | grep -qix 'vividstasis\.exe'; then (cd "$dir" && pwd -P); fi
        done
    done | awk '!seen[$0]++'
}

# Sets GAME, the game folder: from the argument, the Steam libraries or a question.
find_game() {
    local arg="$1" found count
    if [ -z "$arg" ]; then
        found="$(find_games)"
        count="$(printf '%s' "$found" | grep -c . || true)"
        if [ "$count" = 1 ]; then
            GAME="$found"
            say "Found the game: $GAME"
            return
        fi
        if [ "$count" -gt 1 ]; then
            say "The game is in more than one place:"
            printf '%s\n' "$found" | sed 's/^/  /'
        fi
        [ -t 0 ] || die "give the game folder: bash install.sh \"/path/to/the game folder\""
        say "Type or paste the game folder (the one with VIVIDSTASIS.exe and data.win),"
        say "or drag it into this window, then press Enter."
        read -r -p "Game folder: " arg || true
        # Drag and drop may add quotes, escape the spaces or leave a space at the end.
        arg="${arg%"${arg##*[![:space:]]}"}"
        arg="${arg#\'}"; arg="${arg%\'}"; arg="${arg#\"}"; arg="${arg%\"}"; arg="${arg//\\ / }"
    fi
    if [ -f "$arg" ] && [ "$(basename "$arg")" = data.win ]; then arg="$(dirname "$arg")"; fi
    [ -d "$arg" ] || die "not a folder: $arg"
    GAME="$(cd "$arg" && pwd -P)"
    [ -f "$GAME/data.win" ] || die "there is no data.win in $GAME"
}

unpack() {  # unpack <zip> <folder>
    if command -v unzip > /dev/null 2>&1; then unzip -q -o "$1" -d "$2"
    elif command -v bsdtar > /dev/null 2>&1; then bsdtar -xf "$1" -C "$2"
    elif command -v python3 > /dev/null 2>&1; then python3 -m zipfile -e "$1" "$2"
    else return 1; fi
}

# Sets CLI: UndertaleModCli in UTMT_CLI/, downloaded first when it is not there.
get_cli() {
    local asset sum zip
    CLI="$(find "$CLI_DIR" -type f -name UndertaleModCli 2> /dev/null | head -1)"
    if [ -n "$CLI" ]; then chmod +x "$CLI"; return; fi
    case "$(uname -s)-$(uname -m)" in
        Linux-x86_64)  asset="UTMT_CLI_v$UTMT_VERSION-Ubuntu.zip";    sum=d182f00c0e5ced8d9252aa1f796374cfee077a3889a658e70b68685f9cd559c7 ;;
        Darwin-arm64)  asset="UTMT_CLI_v$UTMT_VERSION-macOS.zip";     sum=03042fa77f93e9b7fcb06592b77fb8369876e6d6fff7680a63dc0fa2df5444ef ;;
        Darwin-x86_64) asset="UTMT_CLI_v$UTMT_VERSION-macOS-x86.zip"; sum=8c210151736d828a6fa47bcf86e1365c20d1f2d587a0341274490e6026c09ee6 ;;
        *) die "UndertaleModTool has no command-line tool for $(uname -s) $(uname -m)" ;;
    esac
    say ""
    say "The mods are applied with UndertaleModTool's command-line tool, version"
    say "$UTMT_VERSION, which is not in UTMT_CLI/ yet."
    ask "Download it from GitHub (UnderminersTeam/UndertaleModTool, $asset)? [Y/n]" y \
        || die "put the contents of $asset from $UTMT_DOWNLOADS/ into $CLI_DIR"
    mkdir -p "$CLI_DIR"
    zip="$CLI_DIR/$asset"
    if [ -n "${VSMODS_UTMT_ZIP:-}" ]; then
        cp "$VSMODS_UTMT_ZIP" "$zip"
    elif command -v curl > /dev/null 2>&1; then
        curl -fL --progress-bar -o "$zip" "$UTMT_DOWNLOADS/$asset" || { rm -f "$zip"; die "the download failed"; }
    elif command -v wget > /dev/null 2>&1; then
        wget -O "$zip" "$UTMT_DOWNLOADS/$asset" || { rm -f "$zip"; die "the download failed"; }
    else
        die "curl or wget is needed to download $asset"
    fi
    if [ "$(sha256 "$zip")" != "$sum" ]; then
        rm -f "$zip"
        die "$asset is not the expected file (its SHA-256 differs), so it was deleted. Try again."
    fi
    unpack "$zip" "$CLI_DIR" || die "could not unpack $zip (unzip is needed)"
    rm -f "$zip"
    CLI="$(find "$CLI_DIR" -type f -name UndertaleModCli 2> /dev/null | head -1)"
    [ -n "$CLI" ] || die "UndertaleModCli is not in $asset"
    chmod +x "$CLI"
    say "UndertaleModTool's command-line tool is ready."
}

install_mods() {
    local data orig new cur src src_sha version status last size_src size_new mod_sha
    local mine have others missing line
    find_game "$GAME_ARG"
    data="$GAME/data.win"
    orig="$GAME/data.win.original"
    new="$GAME/data.win.new"
    MARKER="$GAME/data.win.mods.txt"
    mine="$(release_mods)"
    [ -n "$mine" ] || die "there is no mod to install in $MODS_DIR"
    if game_running; then die "close the game first"; fi
    rm -f "$new"
    say "Checking the game files (this takes a moment)..."
    cur="$(sha256 "$data")"
    if [ -f "$MARKER" ] && [ "$(marker_get modded_sha256)" = "$cur" ]; then
        # data.win is a file an installer made: start again from the original.
        [ -f "$orig" ] || die "data.win has the mods, but data.win.original is missing. In Steam: Properties > Installed Files > Verify integrity of game files, then run this again."
        have="$(installed_mods)"
        missing=0
        while IFS= read -r line; do
            has_line "$have" "$line" || missing=1
        done <<< "$mine"
        if [ "$missing" = 0 ] && [ "$FORCE" = 0 ]; then
            say "Already installed in $GAME: $(join_lines "$mine")."
            say "(bash install.sh --force applies it again.)"
            return
        fi
        others="$(other_mods "$have" "$mine")"
        if [ -n "$others" ]; then
            say ""
            say "Also installed in the game: $others."
            say "This installer only has the mods in its own mods folder, so going on removes"
            say "the other one. To keep both, copy the other mod's folder (mods/<its id> in"
            say "its own download) into $MODS_DIR"
            say "and run this again."
            ask "Install without $others? [y/N]" n || die "stopped; nothing was changed"
        fi
        src="$orig"
        src_sha="$(sha256 "$orig")"
    else
        if [ -f "$orig" ] && [ ! -f "$MARKER" ]; then
            say "There is already a data.win.original in this folder that this installer did not make."
            say "It will be replaced by the current data.win, which must be the game's own."
            ask "Continue? [y/N]" n || die "stopped; nothing was changed"
        fi
        src="$data"
        src_sha="$cur"
    fi
    if version="$(known_game "$src_sha")"; then
        say "Game version: $version"
    else
        say "This version of the game has not been tested with these mods."
        say "The installer can try: if a mod does not fit, it stops and changes nothing."
        ask "Try anyway? [y/N]" n || die "stopped; nothing was changed"
    fi
    get_cli
    say "Applying the mods; this can take a minute or two (log: $LOG)..."
    status=0
    VS_MODS_DIR="$MODS_DIR" DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=1 \
        "$CLI" load "$src" -s "$LOADER" -o "$new" -f < /dev/null > "$LOG" 2>&1 || status=$?
    last="$(grep '^\[mods\]' "$LOG" | tail -1 | tr -d '\r' || true)"
    if [ "$status" != 0 ] || [ "$last" != "[mods] OK" ] || [ ! -s "$new" ]; then
        rm -f "$new"
        grep '^\[mods\]' "$LOG" | tail -3 >&2 || true
        if grep -q 'already has a script named vsmod_' "$LOG"; then
            die "this data.win already has mods in it. Put the game's own data.win back first (rename data.win.original to data.win, or in Steam: Properties > Installed Files > Verify integrity of game files), then run this again. Nothing was changed."
        fi
        die "the mods could not be applied, so nothing was changed. The full log is $LOG"
    fi
    size_src="$(file_size "$src")"
    size_new="$(file_size "$new")"
    if [ $((size_new * 100)) -lt $((size_src * 95)) ] || [ $((size_new * 100)) -gt $((size_src * 105)) ]; then
        rm -f "$new"
        die "the new data.win has an unexpected size, so it was not used. Nothing was changed. The full log is $LOG"
    fi
    if [ "$src" = "$data" ]; then mv -f "$data" "$orig"; fi
    mv -f "$new" "$data"
    mod_sha="$(sha256 "$data")"
    {
        echo "# Written by the installer of VividStasis_Speed_Multiplier: which data.win is the modded one."
        echo "release=$RELEASE_ID"
        echo "original_sha256=$src_sha"
        echo "modded_sha256=$mod_sha"
        echo "mods=$(grep '^\[mods\] applied ' "$LOG" | tr -d '\r' | sed 's/^\[mods\] applied //' | paste -sd, - | sed 's/,/, /g')"
    } > "$MARKER"
    grep '^\[mods\] applied ' "$LOG" | tr -d '\r' | sed 's/^\[mods\] applied /Installed: /'
    say "Done. Start the game as usual: Song Speed is in the Rhythm Play song panel, under Scroll Speed."
    say "To remove the mods: bash install.sh --uninstall"
}

uninstall_mods() {
    local data orig have others
    find_game "$GAME_ARG"
    data="$GAME/data.win"
    orig="$GAME/data.win.original"
    MARKER="$GAME/data.win.mods.txt"
    if game_running; then die "close the game first"; fi
    rm -f "$GAME/data.win.new"
    if [ ! -f "$orig" ]; then
        rm -f "$MARKER"
        say "There is no data.win.original in $GAME, so there is nothing to put back."
        say "If the game still has the mods, let Steam put its own files back:"
        say "Properties > Installed Files > Verify integrity of game files."
        return
    fi
    say "Checking the game files (this takes a moment)..."
    if [ -f "$MARKER" ] && [ "$(sha256 "$data")" = "$(marker_get modded_sha256)" ]; then
        have="$(installed_mods)"
        others="$(other_mods "$have" "$(release_mods)")"
        if [ -n "$others" ]; then
            say ""
            say "Putting the game's own data.win back also removes: $others."
            say "To keep that mod, run its own installer afterwards."
            if ! ask "Remove all the mods? [y/N]" n; then
                say "Nothing was changed."
                return
            fi
        fi
        mv -f "$orig" "$data"
        rm -f "$MARKER"
        if [ -n "$have" ]; then say "Removed: $(join_lines "$have")"; fi
        say "Done: data.win is the game's own again."
        return
    fi
    say "data.win is not the file this installer made: the game was updated or its files"
    say "were checked by Steam since, or the mods were copied in by hand."
    if ask "Put data.win.original back in its place anyway? [y/N]" n; then
        mv -f "$orig" "$data"
        rm -f "$MARKER"
        say "Done: data.win.original is back as data.win."
    else
        say "Nothing was changed. In Steam, Properties > Installed Files > Verify integrity"
        say "of game files gives the game its own data.win back."
    fi
}

say "VividStasis Speed Multiplier $RELEASE"
if [ "$MODE" = uninstall ]; then uninstall_mods; else install_mods; fi
