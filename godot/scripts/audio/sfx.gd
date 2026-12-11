extends Node
## Sound bank (T008). Autoload-ready (T012 registers it, e.g. as "Sfx"); also works as a plain
## child node. All sounds are project-original, synthesised by tools/audio/synth_sfx.py into
## res://assets/audio/ (assets/CREDITS.md).
##
## Buses (res://default_bus_layout.tres, Godot's default layout path, so project.godot needs no
## change): Master (hard limiter, ceiling -1 dB) <- Sfx, Music, Crowd. A missing bus falls back
## to Master.
##
## Polyphony is pooled: a fixed set of AudioStreamPlayers per bus, created once in _ready();
## when all voices of a pool are busy the oldest is stolen. Every event has a cooldown (ms):
## a second request inside it is dropped (two bat hits 20 ms apart play once).
##
## API (all return true when a sound actually started)
##   bat_hit(power 0..1.25, edge = false)    pitch and volume rise with power
##   table_bounce(speed), net_touch(speed), floor_bounce(speed), serve_toss()
##   point_won(), point_lost(), ui_click(), ui_hover()
##   crowd_react(excitement 0..1, kind = "")  kind "cheer" | "ooh" | "applause"; "" picks by
##                                            excitement (>= 0.7 cheer, >= 0.3 applause)
##   set_excitement(x)       crowd ambience level (starts the loop if needed)
##   start_ambience() / stop_ambience()
##   set_heartbeat(on)       match-point heartbeat loop
##   set_menu_music(on)      T010: the menu loop on the Music bus (fades in / out; the app
##                           turns it on in menus and off when a match or practice starts)
##   play(event, volume_db = 0, pitch = 1) generic
##   enabled = false         nothing plays
##
## Preload it: const Sfx := preload("res://scripts/audio/sfx.gd")

const AUDIO_DIR := "res://assets/audio/"

## event -> files (random pick), bus, cooldown ms, base volume dB, random pitch +-
const EVENTS := {
	"bat_hit": {"files": ["bat_hit_rubber_1", "bat_hit_rubber_2", "bat_hit_rubber_3"], "bus": "Sfx", "cooldown": 40, "db": 0.0, "jitter": 0.03},
	"bat_edge": {"files": ["bat_hit_edge_1", "bat_hit_edge_2"], "bus": "Sfx", "cooldown": 40, "db": -1.0, "jitter": 0.03},
	"table_bounce": {"files": ["table_bounce_1", "table_bounce_2", "table_bounce_3"], "bus": "Sfx", "cooldown": 30, "db": -2.0, "jitter": 0.04},
	"net_touch": {"files": ["net_touch"], "bus": "Sfx", "cooldown": 80, "db": -2.0, "jitter": 0.05},
	"floor_bounce": {"files": ["floor_bounce_1", "floor_bounce_2"], "bus": "Sfx", "cooldown": 40, "db": -6.0, "jitter": 0.05},
	"serve_toss": {"files": ["serve_toss"], "bus": "Sfx", "cooldown": 150, "db": -6.0, "jitter": 0.04},
	"point_won": {"files": ["point_won"], "bus": "Music", "cooldown": 300, "db": -3.0, "jitter": 0.0},
	"point_lost": {"files": ["point_lost"], "bus": "Music", "cooldown": 300, "db": -4.0, "jitter": 0.0},
	"cheer": {"files": ["crowd_cheer"], "bus": "Crowd", "cooldown": 600, "db": -2.0, "jitter": 0.05},
	"ooh": {"files": ["crowd_ooh"], "bus": "Crowd", "cooldown": 600, "db": -3.0, "jitter": 0.05},
	"applause": {"files": ["crowd_applause"], "bus": "Crowd", "cooldown": 600, "db": -2.0, "jitter": 0.03},
	"ui_click": {"files": ["ui_click"], "bus": "Sfx", "cooldown": 30, "db": -4.0, "jitter": 0.0},
	"ui_hover": {"files": ["ui_hover"], "bus": "Sfx", "cooldown": 50, "db": -8.0, "jitter": 0.0},
}
const LOOPS := {"ambience": "crowd_ambience_loop", "heartbeat": "heartbeat_loop", "music": "music_menu_loop"}

## Voices per bus (fixed; the pool never grows).
const VOICES := {"Sfx": 12, "Music": 2, "Crowd": 4}

## Crowd ambience level at excitement 0 and 1 (dB).
## T010: -26 / -9 -> -20 / -7 (the bed was inaudible at low excitement; listen_proxy.py).
const AMBIENCE_DB_MIN := -20.0
const AMBIENCE_DB_MAX := -7.0
## T010 menu music (Music bus, which sits at -4 dB): level and fade time.
const MUSIC_DB := -14.0
const MUSIC_FADE := 0.6

var enabled := true
## Tests set this (ms) to drive cooldowns deterministically; < 0 uses the real clock.
var clock_override_ms := -1
var plays_total := 0
var cooldown_skips := 0
var steals := 0
var excitement := 0.0
var last_pitch := 1.0
var last_volume_db := 0.0
var last_file := ""

var streams := {} ## file name -> AudioStream
var load_report := [] ## [{name, source, length}]
var _voices := {} ## bus -> Array[AudioStreamPlayer]
var _next_voice := {} ## bus -> int (round-robin steal index)
var _last_play := {} ## event -> ms
var _ambience: AudioStreamPlayer
var _heartbeat: AudioStreamPlayer
var _music: AudioStreamPlayer
var _music_tween: Tween
var music_on := false
var _rng := RandomNumberGenerator.new()
var _ready_done := false


func _ready() -> void:
	_setup()


func _setup() -> void:
	if _ready_done:
		return
	_ready_done = true
	name = name if name != "" else "Sfx"
	_rng.seed = 2008
	var all_files: Array = []
	for ev in EVENTS.values():
		for f in ev.files:
			if not all_files.has(f):
				all_files.append(f)
	for f in LOOPS.values():
		all_files.append(f)
	for f in all_files:
		var s := load_stream(f)
		if s != null:
			streams[f] = s
	for f in LOOPS.values():
		var s = streams.get(f)
		if s is AudioStreamWAV:
			_make_loop(s)
	for bus in VOICES:
		var arr: Array = []
		for i in VOICES[bus]:
			var p := AudioStreamPlayer.new()
			p.name = "%s_voice_%d" % [bus, i]
			p.bus = _bus(bus)
			add_child(p)
			arr.append(p)
		_voices[bus] = arr
		_next_voice[bus] = 0
	_ambience = AudioStreamPlayer.new()
	_ambience.name = "Ambience"
	_ambience.bus = _bus("Crowd")
	_ambience.stream = streams.get(LOOPS.ambience)
	add_child(_ambience)
	_heartbeat = AudioStreamPlayer.new()
	_heartbeat.name = "Heartbeat"
	_heartbeat.bus = _bus("Sfx")
	_heartbeat.stream = streams.get(LOOPS.heartbeat)
	_heartbeat.volume_db = -3.0
	add_child(_heartbeat)
	_music = AudioStreamPlayer.new()
	_music.name = "MenuMusic"
	_music.bus = _bus("Music")
	_music.stream = streams.get(LOOPS.music)
	_music.volume_db = -60.0
	add_child(_music)


## Loads res://assets/audio/<name>.wav: the imported resource if the editor has imported it,
## else straight from the .wav file at run time (the files are added without an editor import
## in T008; T012 / the next editor scan imports them).
func load_stream(file_name: String) -> AudioStream:
	var path := AUDIO_DIR + file_name + ".wav"
	var s: AudioStream = null
	var source := ""
	if ResourceLoader.exists(path):
		s = load(path)
		source = "imported"
	if s == null:
		var abs_path := ProjectSettings.globalize_path(path)
		if FileAccess.file_exists(path) or FileAccess.file_exists(abs_path):
			s = AudioStreamWAV.load_from_file(abs_path)
			source = "wav file (runtime)"
	if s == null:
		push_warning("Sfx: missing sound %s" % path)
		return null
	load_report.append({"name": file_name, "source": source, "length": s.get_length()})
	return s


static func _make_loop(s: AudioStreamWAV) -> void:
	var frames := int(round(s.get_length() * s.mix_rate))
	s.loop_mode = AudioStreamWAV.LOOP_FORWARD
	s.loop_begin = 0
	s.loop_end = frames


static func _bus(name: String) -> StringName:
	return StringName(name) if AudioServer.get_bus_index(name) >= 0 else &"Master"


func _now_ms() -> int:
	return clock_override_ms if clock_override_ms >= 0 else Time.get_ticks_msec()


# ---------------------------------------------------------------- mapping

## Bat-hit pitch from power (0..1.25): monotonic, 0.9 at a block, 1.12 at a full smash.
static func hit_pitch(power: float) -> float:
	return lerpf(0.9, 1.12, clampf(power / 1.25, 0.0, 1.0))


## Bat-hit volume (dB) from power: monotonic, -12 dB at a block, 0 dB at full power.
static func hit_volume_db(power: float) -> float:
	var k := clampf(power / 1.25, 0.0, 1.0)
	return lerpf(-12.0, 0.0, sqrt(k))


# ---------------------------------------------------------------- events

func play(event: String, volume_db: float = 0.0, pitch: float = 1.0) -> bool:
	_setup()
	if not enabled or not EVENTS.has(event):
		return false
	var ev: Dictionary = EVENTS[event]
	var now := _now_ms()
	if _last_play.has(event) and now - int(_last_play[event]) < int(ev.cooldown):
		cooldown_skips += 1
		return false
	_last_play[event] = now
	var files: Array = ev.files
	var f: String = files[_rng.randi() % files.size()]
	var s: AudioStream = streams.get(f)
	if s == null:
		return false
	var bus: String = ev.bus
	var pool: Array = _voices[bus]
	var p: AudioStreamPlayer = null
	for v in pool:
		if not v.playing:
			p = v
			break
	if p == null:
		p = pool[_next_voice[bus]]
		_next_voice[bus] = (int(_next_voice[bus]) + 1) % pool.size()
		steals += 1
	var j: float = ev.jitter
	p.stream = s
	p.pitch_scale = maxf(0.05, pitch * (1.0 + _rng.randf_range(-j, j)))
	p.volume_db = float(ev.db) + volume_db
	p.play()
	plays_total += 1
	last_pitch = p.pitch_scale
	last_volume_db = p.volume_db
	last_file = f
	return true


func bat_hit(power: float, edge: bool = false) -> bool:
	if edge:
		return play("bat_edge", hit_volume_db(power) * 0.5, hit_pitch(power) * 0.97)
	# Cooldown is per surface hit: an edge and a rubber event share the "bat_hit" clock.
	if _last_play.has("bat_edge") and _now_ms() - int(_last_play["bat_edge"]) < 40:
		cooldown_skips += 1
		return false
	return play("bat_hit", hit_volume_db(power), hit_pitch(power))


func table_bounce(speed: float = 6.0) -> bool:
	var k := clampf(speed / 14.0, 0.0, 1.0)
	return play("table_bounce", lerpf(-9.0, 0.0, k), lerpf(0.95, 1.06, k))


func net_touch(speed: float = 5.0) -> bool:
	return play("net_touch", lerpf(-8.0, 0.0, clampf(speed / 10.0, 0.0, 1.0)))


func floor_bounce(speed: float = 4.0) -> bool:
	return play("floor_bounce", lerpf(-10.0, 0.0, clampf(speed / 8.0, 0.0, 1.0)))


func serve_toss() -> bool:
	return play("serve_toss")


func point_won() -> bool:
	return play("point_won")


func point_lost() -> bool:
	return play("point_lost")


func ui_click() -> bool:
	return play("ui_click")


func ui_hover() -> bool:
	return play("ui_hover")


func crowd_react(p_excitement: float, kind: String = "") -> bool:
	var x := clampf(p_excitement, 0.0, 1.0)
	if kind == "":
		if x >= 0.7:
			kind = "cheer"
		elif x >= 0.3:
			kind = "applause"
		else:
			return false
	return play(kind, lerpf(-10.0, 0.0, x))


func set_excitement(x: float) -> void:
	_setup()
	excitement = clampf(x, 0.0, 1.0)
	if _ambience == null:
		return
	_ambience.volume_db = lerpf(AMBIENCE_DB_MIN, AMBIENCE_DB_MAX, excitement)
	if enabled and not _ambience.playing and _ambience.stream != null:
		_ambience.play()


func start_ambience() -> void:
	set_excitement(excitement)


func stop_ambience() -> void:
	if _ambience:
		_ambience.stop()


func set_heartbeat(on: bool) -> void:
	_setup()
	if _heartbeat == null or _heartbeat.stream == null:
		return
	if on and enabled and not _heartbeat.playing:
		_heartbeat.play()
	elif not on:
		_heartbeat.stop()


func set_menu_music(on: bool) -> void:
	if _music == null or _music.stream == null or on == music_on:
		return
	music_on = on
	if _music_tween:
		_music_tween.kill()
	if on and enabled:
		if not _music.playing:
			_music.volume_db = -40.0
			_music.play()
		_music_tween = create_tween()
		_music_tween.tween_property(_music, "volume_db", MUSIC_DB, MUSIC_FADE)
	elif _music.playing:
		_music_tween = create_tween()
		_music_tween.tween_property(_music, "volume_db", -60.0, MUSIC_FADE * 0.5)
		_music_tween.tween_callback(_music.stop)


func music_playing() -> bool:
	return _music != null and _music.playing


func heartbeat_playing() -> bool:
	return _heartbeat != null and _heartbeat.playing


func ambience_playing() -> bool:
	return _ambience != null and _ambience.playing


## Total pooled voices (fixed after _ready).
func voice_count() -> int:
	var n := 0
	for bus in _voices:
		n += (_voices[bus] as Array).size()
	return n
