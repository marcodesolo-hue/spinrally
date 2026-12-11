#!/bin/sh
# SpinRally T009: render the venue thumbnails for the menus (Quick Match venue cards, World Tour
# cup cards) into godot/assets/ui/venue_thumbs/<venue>.png, then import them.
# Renders in a minimized window (needs a display; not headless). Do not run with the Godot
# editor open (the import step), AGENTS.md rule 9.
#   tools/make_venue_thumbs.sh [--show]
set -e
REPO="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
"$GODOT" --path "$REPO/godot" -s res://scripts/ui/venue_thumb_tool.gd -- "$@"
"$GODOT" --headless --path "$REPO/godot" --import
ls -l "$REPO/godot/assets/ui/venue_thumbs/"
