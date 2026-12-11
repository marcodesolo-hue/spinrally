extends Node
## Game settings (T012). Registered as the autoload "GameConfig" (project.godot); menus (M7)
## will set these fields, the main scene reads them when it builds a match. Until the menus
## exist the command line sets them:
##   Godot --path godot -- --venue=snow_lodge --mode=match --level=1 --style=allround
##        --best-of=3 --quality=medium --sensitivity=1.0 --assist=0.6 --shake=1.0 --seed=0
##        --no-intro --no-sound
## Every value has a safe default, so a plain launch plays a match in the Grand Dome against
## the Club (level 1) all-round AI.
##
## T009 (menus): the menus set the match fields, and the player's settings live here too.
##   load_settings() / save_settings()   user://settings.cfg (ConfigFile, section "settings");
##                                       only the app (scenes/ui/app.tscn) calls them, so tests
##                                       and direct main.tscn runs keep the defaults below
##   apply_audio()                       master / sfx / crowd / music bus volumes
##   --profile=<name>                    keeps settings.cfg and tour.save in user://<name>/
##                                       (tests: a clean first launch without touching the
##                                       player's own files)
##   --short-game=N                      debug: games to N points (win by 1), for scripted runs
##   --menu                              open the menus even when other flags are given
##   --height-mode=auto|manual           T014: bat height mode (saved setting "height_mode")
##   --selftest=N                        T010: play N seconds of the AI against the scripted
##                                       player bot (quick match, no intro), print a summary
##                                       line "SELFTEST ..." and quit (exit 0 when it played)
## Preload it where the autoload may be missing (tests): const GameConfig := preload("res://scripts/game_config.gd")

const VENUES := ["neon_rooftop", "sunset_boardwalk", "snow_lodge", "grand_dome", "arcade_hall"]
const MODES := ["match", "practice", "launcher"]
const QUALITIES := ["low", "medium", "high"]
const STYLES := ["allround", "attacker", "defender"]
## Display names of the AI levels 0..3 in menus and the HUD (T009: Rookie / Club / Pro /
## Champion; the level files' own display_name is kept for the AI tools).
const LEVEL_NAMES := ["Rookie", "Club", "Pro", "Champion"]
## Display names of the styles for the HUD ("Club · All-round").
const STYLE_NAMES := {"allround": "All-round", "attacker": "Attacker", "defender": "Defender"}

## Venue id (res://scenes/venues/<id>.tscn); "" = the T001 placeholder court.
var venue := "grand_dome"
var mode := "match"
## AI level 0..3 (res://ai/levels/level_<n>.tres) and style.
var ai_level := 1
var ai_style := "allround"
var best_of := 3
## Cursor sensitivity (Tuning.cursor_sensitivity) and aim assist 0..1 (Tuning.aim_assist).
var sensitivity := 1.0
var assist := 0.6
## "low" | "medium" | "high" (PLAN section 6).
var quality := "medium"
## Camera shake strength 0..1 (0 = off).
var shake := 1.0
## Match-start / between-games camera fly-in.
var intro := true
var sound := true
## Match RNG seed; 0 = random.
var seed_value := 0

# ---------------------------------------------------------------- T009 settings (saved)
## Aim assist choices (Settings): Off / Low / Medium / High -> Tuning.aim_assist.
const ASSIST_LEVELS := {"off": 0.0, "low": 0.3, "medium": 0.6, "high": 0.9}
const ASSIST_NAMES := ["off", "low", "medium", "high"]
const BALL_COLOURS := ["white", "orange"]
## T014 bat height modes (Tuning.height_mode): auto (default) / manual (the T003 control).
const HEIGHT_MODES := ["auto", "manual"]
## Default full-power swipe speed (Tuning.swipe_full_speed); calibration replaces it.
const DEFAULT_FULL_SPEED := 5.0
const VOLUME_BUSES := {"master": "Master", "sfx": "Sfx", "crowd": "Crowd", "music": "Music"}
const SETTINGS_FILE := "settings.cfg"
const TOUR_FILE := "tour.save"
## Settings that are saved (and their keys in settings.cfg).
const SAVED := ["sensitivity", "assist_name", "quality", "quality_auto", "shake_on", "vol_master",
		"vol_sfx", "vol_crowd", "vol_music", "ball_colour", "landing_marker", "swipe_full_speed",
		"calibrated", "calibration_speeds", "tutorial_done", "first_launch_done", "height_mode"]

var assist_name := "medium"
## True until the player picks a quality: the app measures the frame rate once and picks one.
var quality_auto := true
var shake_on := true
var vol_master := 1.0
var vol_sfx := 1.0
var vol_crowd := 1.0
var vol_music := 1.0
var ball_colour := "white"
var landing_marker := false
var swipe_full_speed := DEFAULT_FULL_SPEED
var calibrated := false
## The bat speeds (m/s) measured by the last calibration.
var calibration_speeds: Array = []
var tutorial_done := false
var first_launch_done := false
## T014: "auto" = the cursor moves the bat side to side and forward / back and its height
## follows the ball; "manual" = the T003 slanted hitting surface.
var height_mode := "auto"

# ---------------------------------------------------------------- T009 session (not saved)
## user:// sub-folder for settings and the tour save ("" = user:// itself).
var profile := ""
## Debug: games to this many points, win by 1 (0 = the real rules: 11, win by 2).
var short_game := 0
## Open the menus even when match flags were given on the command line.
var force_menu := false
## T010: seconds of bot-vs-AI self-test, then quit (0 = off).
var selftest := 0.0
## Opponent name for the HUD (World Tour); "" = "<level> · <style>".
var opponent_display := ""
## Practice: the target-ring mode (3 gold rings on the far half).
var practice_targets := false
var drill := "mixed"

## Settings given on the command line (key without "--" -> true). The main scene lets these
## override its own exported defaults (tests set the exports and pass no arguments).
var explicit := {}


func _ready() -> void:
	apply_cmdline()


## Reads the user command-line arguments (after "--") once. Returns the unknown ones.
## T010: the game's own flags, also accepted without the "--" separator (the exported app:
## SpinRally.app/Contents/MacOS/SpinRally --selftest=10).
const GAME_FLAGS := ["--venue", "--mode", "--level", "--style", "--best-of", "--quality", "--sensitivity",
		"--assist", "--shake", "--seed", "--no-intro", "--no-sound", "--profile", "--short-game", "--menu",
		"--selftest", "--show", "--height-mode"]


## User arguments (after "--") plus any game flag given before it / without it.
static func game_args() -> PackedStringArray:
	var out := OS.get_cmdline_user_args()
	for a in OS.get_cmdline_args():
		if a.get_slice("=", 0) in GAME_FLAGS and not a in out:
			out.append(a)
	return out


func apply_cmdline(args: PackedStringArray = game_args()) -> Array:
	var unknown: Array = []
	for a in args:
		var k := a
		var v := ""
		if "=" in a:
			k = a.substr(0, a.find("="))
			v = a.substr(a.find("=") + 1)
		match k:
			"--venue":
				venue = v if (v in VENUES or v == "none") else venue
				if v == "none":
					venue = ""
			"--mode":
				if v in MODES:
					mode = v
			"--level":
				ai_level = clampi(int(v), 0, 3)
			"--style":
				if v in STYLES:
					ai_style = v
			"--best-of":
				if int(v) in [1, 3, 5]:
					best_of = int(v)
			"--quality":
				if v in QUALITIES:
					quality = v
			"--sensitivity":
				sensitivity = clampf(float(v), 0.3, 3.0)
			"--assist":
				assist = clampf(float(v), 0.0, 1.0)
			"--shake":
				shake = clampf(float(v), 0.0, 1.0)
			"--seed":
				seed_value = int(v)
			"--no-intro":
				intro = false
			"--no-sound":
				sound = false
			"--profile":
				profile = v.validate_filename()
			"--short-game":
				short_game = clampi(int(v), 0, 11)
			"--menu":
				force_menu = true
			"--selftest":
				selftest = clampf(float(v) if v != "" else 10.0, 1.0, 600.0)
			"--height-mode":
				if v in HEIGHT_MODES:
					height_mode = v
			_:
				unknown.append(a)
				continue
		explicit[k.trim_prefix("--")] = true
	return unknown


## HUD name of the opponent: the tour opponent's name, else "<LEVEL> · <STYLE>" (T010: one
## spelling everywhere, e.g. "CLUB · ALL-ROUND"; opponent_label()).
func opponent_name(level_name: String) -> String:
	if opponent_display != "":
		return opponent_display.to_upper()
	return "%s · %s" % [level_name.to_upper(), style_label(ai_style)]


## T010 canonical naming: "CLUB · ALL-ROUND" for level 1, style "allround" (HUD, hint pill,
## results, tour ladder, quick match all use this spelling).
static func opponent_label(level: int, style: String) -> String:
	return "%s · %s" % [String(LEVEL_NAMES[clampi(level, 0, 3)]).to_upper(), style_label(style)]


static func style_label(style: String) -> String:
	return String(STYLE_NAMES.get(style, "All-round")).to_upper()


# ---------------------------------------------------------------- T009 settings file

## user:// folder of this profile (created on demand).
func user_dir() -> String:
	return "user://" if profile == "" else "user://%s/" % profile


func settings_path() -> String:
	return user_dir() + SETTINGS_FILE


func tour_path() -> String:
	return user_dir() + TOUR_FILE


## True when this profile has no settings file yet (first launch).
func is_first_launch() -> bool:
	return not FileAccess.file_exists(settings_path())


## Loads the saved settings (missing keys keep their defaults). Returns true if a file was read.
func load_settings(path: String = "") -> bool:
	if path == "":
		path = settings_path()
	var cf := ConfigFile.new()
	if cf.load(path) != OK:
		return false
	for k in SAVED:
		if cf.has_section_key("settings", k):
			var v = cf.get_value("settings", k)
			if typeof(v) == typeof(get(k)) or (typeof(get(k)) == TYPE_FLOAT and typeof(v) == TYPE_INT):
				set(k, v)
	_sanitize()
	return true


func save_settings(path: String = "") -> bool:
	if path == "":
		path = settings_path()
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var cf := ConfigFile.new()
	for k in SAVED:
		cf.set_value("settings", k, get(k))
	return cf.save(path) == OK


func _sanitize() -> void:
	sensitivity = clampf(sensitivity, 0.3, 3.0)
	if not assist_name in ASSIST_NAMES:
		assist_name = "medium"
	if not quality in QUALITIES:
		quality = "medium"
	if not ball_colour in BALL_COLOURS:
		ball_colour = "white"
	if not height_mode in HEIGHT_MODES:
		height_mode = "auto"
	for k in ["vol_master", "vol_sfx", "vol_crowd", "vol_music"]:
		set(k, clampf(float(get(k)), 0.0, 1.0))
	swipe_full_speed = clampf(swipe_full_speed, 2.0, 14.0)
	apply_derived()


## Fields derived from the saved settings: aim assist value and shake strength.
func apply_derived() -> void:
	assist = ASSIST_LEVELS.get(assist_name, 0.6)
	shake = 1.0 if shake_on else 0.0


## Bus volumes from the volume settings (0 mutes the bus).
func apply_audio() -> void:
	for k in VOLUME_BUSES:
		var idx := AudioServer.get_bus_index(VOLUME_BUSES[k])
		if idx < 0:
			continue
		var v: float = get("vol_" + k)
		AudioServer.set_bus_mute(idx, v <= 0.001)
		AudioServer.set_bus_volume_db(idx, _base_db(VOLUME_BUSES[k]) + linear_to_db(maxf(v, 0.001)))


## The bus layout's own level (default_bus_layout.tres) under the player's volume.
var _base_dbs := {}


func _base_db(bus: String) -> float:
	if not _base_dbs.has(bus):
		_base_dbs[bus] = AudioServer.get_bus_volume_db(AudioServer.get_bus_index(bus))
	return _base_dbs[bus]


func describe() -> String:
	return "venue=%s mode=%s level=%d style=%s best_of=%d quality=%s sensitivity=%.2f assist=%.2f shake=%.2f intro=%s sound=%s seed=%d" % [
			venue if venue != "" else "none", mode, ai_level, ai_style, best_of, quality, sensitivity,
			assist, shake, intro, sound, seed_value]
