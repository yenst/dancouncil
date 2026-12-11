#!/usr/bin/env bash
# Links this repo into the WoW Forever install it finds as
# Interface/AddOns/Dancouncil, so edits show up in game after a /reload.
# Pass --copy to copy the addon files instead (no tests/tools/.git).
#   tools/install.sh [--copy] [WOW_DIR]
set -euo pipefail

mode=link
if [[ "${1:-}" == "--copy" ]]; then
    mode=copy
    shift
fi

repo="$(cd "$(dirname "$0")/.." && pwd)"
wow="${1:-${WOW_DIR:-$HOME/Games/battlenet/drive_c/Program Files (x86)/World of Warcraft}}"
installed=0

for flavor in _forever_; do
    [[ -d "$wow/$flavor" ]] || continue
    addons="$wow/$flavor/Interface/AddOns"
    mkdir -p "$addons"
    rm -rf "$addons/Dancouncil"
    if [[ $mode == link ]]; then
        ln -s "$repo" "$addons/Dancouncil"
    else
        mkdir "$addons/Dancouncil"
        cp -r "$repo"/Dancouncil.toc "$repo"/*.lua "$repo"/embeds.xml "$repo"/Media "$addons/Dancouncil/"
        if [[ -d "$repo/Libs" ]]; then
            cp -r "$repo/Libs" "$addons/Dancouncil/"
        fi
    fi
    echo "$mode: $addons/Dancouncil"
    installed=$((installed + 1))
done

if [[ $installed -eq 0 ]]; then
    echo "No _forever_ folder under: $wow" >&2
    exit 1
fi
