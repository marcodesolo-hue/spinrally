#!/bin/sh
# SpinRally: launch the game in a normal window (T012; header updated T010).
#   tools/play.sh                                  the menus (title screen; first launch offers
#                                                  the tutorial and swing calibration)
#   tools/play.sh --venue=snow_lodge --level=2 --style=attacker
#                                                  any match flag skips the menus and starts that
#                                                  quick match directly (results -> menus)
#   tools/play.sh --mode=practice                  straight into practice (ball machine)
#   tools/play.sh --menu --venue=arcade_hall       --menu: open the menus even with match flags
#                                                  (the flags preset the Quick Match choices)
#   tools/play.sh --selftest=10                    T010: 10 s of the AI against the scripted
#                                                  player bot, prints "SELFTEST PASS|FAIL ..."
#                                                  and quits (exit 0 = played cleanly)
# Match flags (any of these means "play now"):
#   --venue=neon_rooftop|sunset_boardwalk|snow_lodge|grand_dome|arcade_hall
#   --mode=match|practice|launcher   --level=0..3 (Rookie, Club, Pro, Champion;
#                                    ai/levels/level_N.tres)   --style=allround|attacker|defender
#   --best-of=1|3|5
# Other options (combine freely; they override the saved Settings for this launch only):
#   --quality=low|medium|high   --sensitivity=0.3..3   --assist=0..1   --shake=0..1
#   --seed=N   --no-intro   --no-sound   --venue=none (placeholder court)
#   --profile=<name>   settings and tour save in user://<name>/ (a clean first launch)
#   --short-game=N     debug: games to N points
#   --show             with --selftest: keep the window on screen (default minimized)
# The exported app takes the same flags:
#   build/SpinRally.app/Contents/MacOS/SpinRally --selftest=10
# Uses `open -n -a` (a fresh Godot instance per launch); the Godot editor need not be open.
set -e
REPO="$(cd "$(dirname "$0")/.." && pwd)"
GODOT_APP="${GODOT_APP:-/Applications/Godot.app}"
if [ ! -d "$GODOT_APP" ]; then
	echo "Godot not found at $GODOT_APP (set GODOT_APP)" >&2
	exit 1
fi
if [ "$#" -gt 0 ]; then
	exec open -n -a "$GODOT_APP" --args --path "$REPO/godot" -- "$@"
fi
exec open -n -a "$GODOT_APP" --args --path "$REPO/godot"
