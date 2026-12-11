extends Node3D
## Main court scene (T001): table, net and a ball driven by BallSim.
## mode (T004):
##   "match"    (default) a match: the player serves with a toss (click, or a small upward
##              flick) and a swipe; the opponent is a floating bat; the HUD
##              (scenes/ui/hud.tscn) shows the score bar and callouts.
##   "practice" T003 ball-machine practice (PracticeSession + PracticeHud).
##   "launcher" the T001 launcher loop (fires its presets every fire_interval seconds).
## The old `practice` flag still works (true = "practice", false = "launcher").
## Tests set autoplay = false and drive tick()/advance().
##
## T012 integration (the game you launch is the real thing):
##   - venue: res://scenes/venues/<id>.tscn (GameConfig.venue, or --venue=<id>, or the
##     `venue_id` export) supplies table, net, lights and environment; the T001 placeholder
##     court is built only when no venue is active (launcher mode keeps it by default);
##   - opponent: the T005 AI (level + style from GameConfig) through MatchSession's AI path,
##     drawn by opponent_bat_view.gd (floating bat only, AGENTS rule 11), celebrating / sulking
##     on points; the HUD names it "<level> · <style>". opponent = "wall" keeps the T004 wall bot;
##   - feel (T008): bat ribbons on both bats, ball trail, hit FX (big-shot variant + camera
##     shake), slow-mo on match-winning points and smashes >= SMASH_SLOWMO m/s, sounds through
##     the Sfx autoload, crowd excitement from rally length and big shots, cheers on points,
##     match-point heartbeat, net wobble;
##   - camera: T012 framing (play_camera.gd) and a fly-in from the venue's wide shot at match
##     start and between games;
##   - quality (GameConfig.quality): low / medium / high -> venue high quality (SSR, glow,
##     SSAO), key-light shadows, MSAA, hit-FX density.
## Geometry of the placeholder court is built in code from TableSpec with plain
## StandardMaterial3D placeholders (ART_BIBLE section 3 colours, "Grand Dome" palette).
##
## T009 (menus, scenes/ui/app.tscn runs this scene inside its World):
##   - managed = true: the app owns Esc (pause menu), the cursor and what follows the match
##     (results screen), so main ignores Esc and the "click to play again" restart;
##     pause_play() / resume_play() freeze / restart play and free / recapture the cursor;
##   - session_events(events) is emitted every frame with the session's events (match stats,
##     tutorial steps, target rings);
##   - apply_settings() pushes the GameConfig settings live: cursor sensitivity, aim assist,
##     calibrated swipe_full_speed, shake, quality, ball colour (white / orange), landing marker,
##     T014 bat height mode (auto / manual);
##   - GameConfig.short_game > 0 (debug) plays games to that many points (ShortMatchState);
##   - GameConfig.practice_targets adds three gold target rings on the far half in practice
##     (scripts/practice/target_rings.gd).

signal ball_events(events: Array)
## T009: every frame's session events (match or practice), after the HUD has seen them.
signal session_events(events: Array)

const TS := preload("res://scripts/sim/table_spec.gd")
const Launcher := preload("res://scripts/sim/launcher.gd")
const PracticeSession := preload("res://scripts/practice/practice_session.gd")
const BallMachine := preload("res://scripts/practice/ball_machine.gd")
const PracticeHud := preload("res://scripts/practice/practice_hud.gd")
const BatController := preload("res://scripts/player/bat_controller.gd")
const BlobShadow := preload("res://scripts/player/blob_shadow.gd")
const MatchSession := preload("res://scripts/match/match_session.gd")
const OpponentBat := preload("res://scripts/match/opponent_bat.gd")
const AiOpponent := preload("res://scripts/match/ai_opponent.gd")
const OpponentBatView := preload("res://scripts/ai/opponent_bat_view.gd")
const GameConfigScript := preload("res://scripts/game_config.gd")
const UiPalette := preload("res://scripts/ui/ui_palette.gd")
const BatRibbon := preload("res://scripts/fx/bat_ribbon.gd")
const HitSurfaceT010 := preload("res://scripts/player/hit_surface.gd")
const AutoHeight := preload("res://scripts/player/auto_height.gd")
const BallTrail := preload("res://scripts/fx/ball_trail.gd")
const HitFx := preload("res://scripts/fx/hit_fx.gd")
const SlowMo := preload("res://scripts/fx/slowmo.gd")
const SfxScript := preload("res://scripts/audio/sfx.gd")
const HUD_SCENE := preload("res://scenes/ui/hud.tscn")
const ShortMatchState := preload("res://scripts/tour/short_match_state.gd")
const TargetRings := preload("res://scripts/practice/target_rings.gd")
## Ball colours (ART_BIBLE section 4: white, or the orange option).
const BALL_COLOURS := {"white": Color(1, 1, 1), "orange": Color("ff8a1f")}

const LEVEL_PATH := "res://ai/levels/level_%d.tres"
const VENUE_PATH := "res://scenes/venues/%s.tscn"
## Top edge of the 0.15 m blade in bat.glb model space (the ribbon's anchor, T008).
const BLADE_EDGE := Vector3(0.0, 0.072, 0.0)
## T012: the ribbon anchor slides round the blade rim (radius, model space) to the trailing
## edge, opposite the bat's motion, so the trail streams out behind the blade (a comet tail)
## instead of lying across its face. Motion is smoothed over RIM_TAU seconds.
const BLADE_RIM := 0.072
const RIM_TAU := 0.03
## T010: weight of the blade-plane vertical motion when choosing the trailing rim point.
const RIM_UP_WEIGHT := 0.35
## Slow-mo: smashes at or above this ball speed (m/s), and match-winning points.
const SMASH_SLOWMO := 18.0
const SMASH_SLOWMO_T := 0.45
const SMASH_SLOWMO_SCALE := 0.35
const MATCH_SLOWMO_T := 0.6
const MATCH_SLOWMO_SCALE := 0.3
## Camera fly-in lengths (real s): match start, between games (starts this far into the pause).
const INTRO_MATCH := 2.4
const INTRO_GAME := 1.8
const INTRO_GAME_AFTER := 1.0

## Placeholder palette (ART_BIBLE section 2, Grand Dome: royal violet / gold).
const C_OUTER := Color("1a1138") ## surroundings, darker than the court
const C_COURT := Color("4a2fb4") ## lit court rectangle
const C_TABLE := Color("17245e") ## deep table top (contrast with the white ball)
const C_LINE := Color("f4f6ff")
const C_APRON := Color("ffcf3f")
const C_BASE := Color("23202e")
const C_NET := Color("121318")
const C_BARRIER := Color("2a1a5e")

@export var autoplay := true
@export var fire_interval := 1.5
@export_enum("match", "practice", "launcher") var mode := "match"
## T003 flag kept for old callers: true = "practice", false = "launcher".
var practice: bool:
	get:
		return mode == "practice"
	set(v):
		mode = "practice" if v else "launcher"
## Match settings (mode "match").
@export_enum("1:1", "3:3", "5:5") var best_of := 3
@export var first_server := 0
@export var drill := "mixed"
## Ball machine RNG seed; 0 = a new random drill order every run.
@export var machine_seed := 0
## Capture the cursor (confined, hidden) while playing; Esc releases it, a click recaptures.
@export var capture_mouse := true
## T012. Venue id; "" = GameConfig.venue in match / practice, none (placeholder court) in
## launcher mode; "none" = always the placeholder court.
@export var venue_id := ""
## "ai" (T005 AI, default) or "wall" (T004 wall bot).
@export_enum("ai", "wall") var opponent := "ai"
## AI level / style; -1 / "" = GameConfig.
@export var ai_level := -1
@export var ai_style := ""
## "low" | "medium" | "high"; "" = GameConfig.
@export var quality := ""
## Run the player's stroke solves and the AI's reads / serve plans on worker threads.
@export var async_solves := true
## FX (ribbons, trail, hit FX, shake) and sound; the intro fly-in (autoplay only).
@export var fx_enabled := true
@export var sound := true
@export var intro := true
## T009: the app (scenes/ui/app.tscn) runs the flow around this scene (see the header).
@export var managed := false

var sim: BallSim
var launcher
var shots_fired := 0
var session: PracticeSession
## Mode "match": the match session, the opponent's floating bat and the match HUD.
var match_session: MatchSession
## The opponent's bat node: OpponentBatView (AI) or OpponentBat (wall bot).
var opp_bat: Node3D
var ai_opp: AiOpponent
var match_hud
var bat: BatController
var hud: PracticeHud
var paused := false
var config: Node
var venue: Node3D
## T012 feel.
var ribbon_player: BatRibbon
var ribbon_opp: BatRibbon
var trail: BallTrail
var hit_fx: HitFx
var slowmo: SlowMo
var sfx: Node
## Sound requests by type (audio smoke test): {type: [requested, played]}.
var sound_counts := {}
## Crowd excitement 0..1 (rally length + big shots) and the hits in the current rally.
var excitement := 0.2
var rally_hits := 0
## Slow-mo requests by cause.
var slowmo_counts := {"smash": 0, "match": 0}
## Optional bat driver for headless runs: bat_driver.call(match_session, dt) -> Vector3 bat
## centre (bypasses the cursor; tests).
var bat_driver: Callable

var _since_fire := 0.0
var _next := 0
var _ball_shadow: MeshInstance3D
var _bonus := 0.0
var _intro_due := -1.0
var _wobble := 0.0
var _wobble_t := 0.0
var _quality := "medium"
var _last_bat := Vector3.ZERO
var _prewarm_saved: Array = []
var _bat_vel := Vector3.ZERO
var _opp_vel := Vector3.ZERO
## T009: landing marker (predicted first bounce of an incoming ball) and practice targets.
var landing_marker: MeshInstance3D
var show_landing_marker := false
var targets: TargetRings

@onready var ball: MeshInstance3D = $Ball
@onready var play_camera: Camera3D = $PlayCamera


func _ready() -> void:
	config = _get_config()
	_resolve_settings()
	if venue_id != "" and venue_id != "none":
		_load_venue(venue_id)
	else:
		_build_court()
	sim = BallSim.new()
	_apply_tuning()
	launcher = Launcher.new(sim.tuning)
	for k in Launcher.ORDER:
		launcher.solve(k) # solve every preset up front (cached, ~20 ms total)
	_ball_shadow = BlobShadow.make("BallShadow")
	add_child(_ball_shadow)
	_setup_feel()
	if mode == "match":
		_start_match()
		if autoplay and capture_mouse:
			Input.mouse_mode = Input.MOUSE_MODE_CONFINED_HIDDEN
		if autoplay and intro and config.intro:
			_start_intro(INTRO_MATCH)
	elif practice:
		var seed_value := machine_seed if machine_seed != 0 else randi() % 1000000 + 1
		session = PracticeSession.new(sim.tuning, drill, seed_value, sim)
		add_child(BallMachine.make_visual())
		bat = BatController.new()
		add_child(bat)
		bat.setup(play_camera, sim.tuning)
		session.reset_bat(bat.contact_pos, bat.swipe_pos)
		hud = PracticeHud.new()
		add_child(hud)
		hud.set_drill(drill)
		if config.practice_targets:
			targets = TargetRings.new()
			add_child(targets)
		if autoplay and capture_mouse:
			Input.mouse_mode = Input.MOUSE_MODE_CONFINED_HIDDEN
	elif autoplay:
		fire_next()
	_apply_quality(_quality)
	_make_landing_marker()
	apply_settings(false)
	_sync_ball()


func _exit_tree() -> void:
	if match_session:
		match_session.shutdown()
	# The Sfx autoload outlives main: stop the loops main started (a crowd loop still playing at
	# quit leaks its AudioStreamPlayback in the engine's teardown).
	if sfx != null and is_instance_valid(sfx):
		sfx.stop_ambience()
		sfx.set_heartbeat(false)


## The GameConfig autoload (a private instance when the autoload is missing, e.g. -s scripts).
func _get_config() -> Node:
	var c := get_node_or_null("/root/GameConfig")
	if c == null:
		c = GameConfigScript.new()
		c.name = "GameConfig"
		add_child(c)
	return c


## Exports win unless the setting was given on the command line; empty exports take GameConfig.
func _resolve_settings() -> void:
	var ex: Dictionary = config.explicit
	if ex.has("mode"):
		mode = config.mode
	if ex.has("best-of"):
		best_of = config.best_of
	if ex.has("seed") and config.seed_value != 0:
		machine_seed = config.seed_value
	if ex.has("venue"):
		venue_id = config.venue if config.venue != "" else "none"
	elif venue_id == "":
		venue_id = "none" if mode == "launcher" else config.venue
	if ai_level < 0:
		ai_level = config.ai_level
	if ai_style == "":
		ai_style = config.ai_style
	if quality == "":
		quality = config.quality
	_quality = quality
	if not config.sound:
		sound = false


func _process(delta: float) -> void:
	if not autoplay:
		return
	if play_camera.intro_active():
		play_camera.update_view(delta)
		return
	if mode != "launcher":
		if not paused:
			tick(delta)
		if _intro_due >= 0.0 and match_session != null and match_session.clock >= _intro_due:
			_intro_due = -1.0
			if intro and config.intro:
				_start_intro(INTRO_GAME)
		return
	_since_fire += delta
	if _since_fire >= fire_interval:
		_since_fire -= fire_interval
		fire_next()
	advance(delta)


## Builds the match: session, player bat, opponent bat, HUD. Called again to replay.
func _start_match() -> void:
	var seed_value := machine_seed if machine_seed != 0 else randi() % 1000000 + 1
	if match_session == null:
		bat = BatController.new()
		add_child(bat)
		bat.setup(play_camera, sim.tuning)
		_add_edge_marker(bat.get_node("Pivot"), "PlayerBladeEdge")
		if opponent == "ai":
			opp_bat = OpponentBatView.new()
		else:
			opp_bat = OpponentBat.new()
		add_child(opp_bat)
		match_hud = HUD_SCENE.instantiate()
		match_hud.managed = managed
		add_child(match_hud)
		if DisplayServer.get_name() != "headless":
			_prewarm_hud()
	else:
		match_session.shutdown()
	var opp_name := "Wall Bot"
	if opponent == "ai":
		var prof: Resource = load(LEVEL_PATH % clampi(ai_level, 0, 3))
		prof = prof.styled(ai_style)
		ai_opp = AiOpponent.new(prof, sim.tuning, seed_value * 2 + 1, async_solves)
		opp_name = config.opponent_name(config.LEVEL_NAMES[clampi(ai_level, 0, 3)])
	match_session = MatchSession.new(sim.tuning, best_of, first_server, seed_value, sim, ai_opp)
	if config.short_game > 0:
		match_session.score = ShortMatchState.new(best_of, first_server, config.short_game)
	match_session.async_solves = async_solves and opponent == "ai"
	if opponent == "ai":
		if opp_bat.ai == null:
			opp_bat.setup(ai_opp.ai, sim.tuning)
			# The test helpers skip the bat's blob shadow by this name (T004 capture).
			var sh := opp_bat.get_node_or_null("BatShadow")
			if sh:
				sh.name = "OpponentBatShadow"
			_add_edge_marker(opp_bat.get_node("Pivot"), "OpponentBladeEdge")
			if ribbon_opp:
				ribbon_opp.track(opp_bat.get_node("Pivot/OpponentBladeEdge"))
		else:
			opp_bat.ai = ai_opp.ai
	elif opp_bat.get_child_count() == 0:
		opp_bat.setup()
	match_hud.set_names("You", opp_name)
	match_session.reset_bat(bat.contact_pos, bat.swipe_pos)
	if ribbon_player:
		ribbon_player.track(bat.get_node("Pivot/PlayerBladeEdge"))
	rally_hits = 0
	_bonus = 0.0
	match_hud._shown = [-1, -1]
	match_hud.on_events(match_session.start(), match_session)


## One frame: bat under the cursor, then the session (practice: feed, swept contact, stroke;
## match: serve, rally, rules, score), then the feel layer (FX, sound, crowd, camera).
func tick(delta: float) -> Array:
	if mode == "match":
		if not autoplay and sfx:
			# Hand-stepped (tests): sound cooldowns follow the session clock, not the wall clock.
			sfx.clock_override_ms = int(match_session.clock * 1000.0)
		if slowmo:
			slowmo.advance(delta)
		var sw: Dictionary = match_session.current_swipe()
		bat.set_ball(sim, AutoHeight.context(match_session)) # T014 auto height
		if bat_driver.is_valid():
			bat.update_pose_at(bat_driver.call(match_session, delta), sw, delta)
		else:
			bat.update_pose(match_session.surface_shift, sw, delta)
		var mevs := match_session.update(delta, bat.contact_pos, bat.swipe_pos)
		bat.on_events(mevs) # T013: follow-through after the player's contact
		match_hud.on_events(mevs, match_session)
		if opponent == "ai":
			opp_bat.update_view(delta * sim.tuning.speed_scale)
		else:
			opp_bat.update_from(match_session, delta)
		_sync_ball()
		_feel(mevs, delta, sw)
		play_camera.update_view(delta)
		_update_landing_marker()
		session_events.emit(mevs)
		return mevs
	bat.set_ball(sim, AutoHeight.context(session)) # T014 auto height
	if bat_driver.is_valid():
		bat.update_pose_at(bat_driver.call(session, delta), session.current_swipe(), delta)
	else:
		bat.update_pose(session.surface_shift, session.current_swipe(), delta)
	var evs := session.update(delta, bat.contact_pos, bat.swipe_pos)
	bat.on_events(evs) # T013: follow-through after the player's contact
	hud.on_events(evs, session)
	if targets:
		targets.on_events(evs, session)
		targets.tick(delta)
	_sync_ball()
	_update_landing_marker()
	session_events.emit(evs)
	return evs


func _unhandled_input(event: InputEvent) -> void:
	if mode == "launcher" or not autoplay:
		return
	if mode == "match" and event is InputEventMouseButton and event.pressed and not paused \
			and event.button_index == MOUSE_BUTTON_LEFT:
		if play_camera.intro_active():
			play_camera.end_intro()
		elif match_session.phase == "serve_ready":
			match_session.toss()
		elif match_session.phase == "match_over" and not managed:
			_start_match()
		return
	if not capture_mouse or managed:
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		pause_play()
		if mode == "practice":
			hud.set_paused(true)
		else:
			match_hud.set_hint("Paused: click to play (the cursor is captured again)")
	elif event is InputEventMouseButton and event.pressed and paused:
		if mode != "practice":
			match_hud.set_hint("")
		resume_play()


## T009: stops play and frees the cursor (the app's pause menu; Esc without the app).
func pause_play() -> void:
	paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## T009: restarts play; recaptures the cursor and snaps the bat under it, so the jump back is
## not read as a swipe.
func resume_play() -> void:
	paused = false
	if autoplay and capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_CONFINED_HIDDEN
	if mode == "practice":
		hud.set_paused(false)
		bat.snap(session.surface_shift)
		session.reset_bat(bat.contact_pos, bat.swipe_pos) # no swipe from the jump back
	elif mode == "match":
		bat.snap(match_session.surface_shift)
		match_session.reset_bat(bat.contact_pos, bat.swipe_pos)


# ---------------------------------------------------------------- T009 settings

## Pushes the GameConfig settings into the running game (Settings screen, applied live).
func apply_settings(requality: bool = true) -> void:
	if config == null:
		return
	if sim:
		_apply_tuning()
	if play_camera:
		play_camera.shake_scale = config.shake
	if requality:
		quality = config.quality
		_apply_quality(config.quality)
	var mat := ball.get_surface_override_material(0) as StandardMaterial3D
	if mat:
		var c: Color = BALL_COLOURS.get(config.ball_colour, BALL_COLOURS.white)
		mat.albedo_color = c
		mat.emission = c
	show_landing_marker = config.landing_marker


func _apply_tuning() -> void:
	sim.tuning.cursor_sensitivity = config.sensitivity
	sim.tuning.aim_assist = config.assist
	sim.tuning.swipe_full_speed = config.swipe_full_speed
	sim.tuning.height_mode = config.height_mode # T014: "auto" / "manual"


## A flat ring where the incoming ball will first bounce on the player's half.
func _make_landing_marker() -> void:
	landing_marker = MeshInstance3D.new()
	landing_marker.name = "LandingMarker"
	var tm := TorusMesh.new()
	tm.inner_radius = 0.045
	tm.outer_radius = 0.06
	tm.rings = 24
	tm.ring_segments = 6
	landing_marker.mesh = tm
	landing_marker.scale = Vector3(1.0, 0.08, 1.0)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(1, 1, 1, 0.7)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	landing_marker.material_override = m
	landing_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	landing_marker.visible = false
	add_child(landing_marker)


## Every few frames: predict the incoming ball's first bounce on the player's half.
func _update_landing_marker() -> void:
	if landing_marker == null:
		return
	var incoming := false
	if show_landing_marker and sim.vel.z > 0.5 and sim.pos.z < 0.0:
		if mode == "match" and match_session != null:
			incoming = match_session.phase == "rally" and match_session.referee.last_hitter == 1
		elif session != null:
			incoming = session.state == "incoming" and not session.bounced
	if not incoming:
		landing_marker.visible = false
		return
	if Engine.get_process_frames() % 3 != 0 and landing_marker.visible:
		return
	var pr := sim.predict(1.2, "table")
	for e in pr.events:
		if e.type == "table":
			if e.side == TS.SIDE_PLAYER:
				landing_marker.position = Vector3(e.pos.x, TS.TOP_Y + 0.002, e.pos.z)
				landing_marker.visible = true
				return
			break
	landing_marker.visible = false


## Fires the next launcher preset in Launcher.ORDER. Returns the preset name.
func fire_next() -> String:
	var name: String = Launcher.ORDER[_next % Launcher.ORDER.size()]
	_next += 1
	fire(name)
	return name


func fire(preset: String) -> void:
	launcher.fire(sim, preset)
	shots_fired += 1
	_sync_ball()


## Steps the simulation by a frame and moves the ball mesh to the interpolated position.
func advance(delta: float) -> void:
	var evs := sim.step(delta)
	if not evs.is_empty():
		ball_events.emit(evs)
	_sync_ball()


# ---------------------------------------------------------------- T012 venue, quality, feel

func _load_venue(id: String) -> void:
	var ps: PackedScene = load(VENUE_PATH % id)
	if ps == null:
		push_warning("main: no venue %s, using the placeholder court" % id)
		venue_id = "none"
		_build_court()
		return
	venue = ps.instantiate()
	venue.quality_high = _quality == "high"
	add_child(venue)
	# The venue brings its own environment and lights: drop the placeholder ones.
	for n in ["WorldEnvironment", "KeyLight", "FillLight", "CourtSpot"]:
		var node := get_node_or_null(n)
		if node:
			remove_child(node)
			node.free()


## Low: no shadows, no MSAA, half the sparks. Medium: shadows, MSAA 2x. High: + venue SSR /
## glow / SSAO, MSAA 4x.
func _apply_quality(q: String) -> void:
	_quality = q
	var vp := get_viewport()
	if vp:
		vp.msaa_3d = {"low": Viewport.MSAA_DISABLED, "medium": Viewport.MSAA_2X,
				"high": Viewport.MSAA_4X}.get(q, Viewport.MSAA_2X)
	if venue:
		venue.set_quality_high(q == "high")
		if venue.key_light:
			venue.key_light.shadow_enabled = q != "low"
	var kl := get_node_or_null("KeyLight") as DirectionalLight3D
	if kl:
		kl.shadow_enabled = q != "low"
	if hit_fx:
		hit_fx.density = 0.5 if q == "low" else 1.0


func set_quality(q: String) -> void:
	_apply_quality(q)


func _add_edge_marker(pivot: Node, marker_name: String) -> void:
	var m := Marker3D.new()
	m.name = marker_name
	m.position = BLADE_EDGE
	pivot.add_child(m)


func _setup_feel() -> void:
	sfx = get_node_or_null("/root/Sfx")
	if sfx == null:
		sfx = SfxScript.new()
		sfx.name = "Sfx"
		add_child(sfx)
	sfx.enabled = sound
	if not autoplay:
		# Hand-stepped runs drive the cooldown clock from the session clock, which restarts at
		# 0 for every match: forget the previous match's stamps.
		sfx._last_play.clear()
	if mode != "match":
		return
	slowmo = SlowMo.new()
	slowmo.autoplay = false
	add_child(slowmo)
	slowmo.setup(sim.tuning)
	ribbon_player = BatRibbon.new()
	ribbon_player.autoplay = false
	ribbon_player.set_color(UiPalette.PLAYER)
	ribbon_player.squash_axis = HitSurfaceT010.up_dir()
	add_child(ribbon_player)
	ribbon_opp = BatRibbon.new()
	ribbon_opp.autoplay = false
	ribbon_opp.set_color(UiPalette.OPPONENT)
	ribbon_opp.width = 0.1
	add_child(ribbon_opp)
	trail = BallTrail.new()
	trail.autoplay = false
	add_child(trail)
	hit_fx = HitFx.new()
	hit_fx.autoplay = false
	add_child(hit_fx)
	hit_fx.shake_requested.connect(func(strength: float, duration: float) -> void:
		play_camera.shake(strength, duration))
	hit_fx.net_wobble.connect(func(_p: Vector3, strength: float) -> void:
		_wobble = maxf(_wobble, strength)
		_wobble_t = 0.0)
	play_camera.shake_scale = config.shake
	for n in [ribbon_player, ribbon_opp, trail, hit_fx]:
		n.fx_enabled = fx_enabled
	if sound:
		sfx.set_excitement(excitement)


## Draws every HUD label once (invisible) with the characters the callouts, tags and scores
## use, so their glyphs are rasterised at load instead of in the frame a callout first appears
## (soak: 11-16 ms draw spikes in the post-point pause without it).
const PREWARM_CHARSET := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789!·:,.'-"


func _prewarm_hud() -> void:
	_prewarm_saved = []
	for n in match_hud.find_children("*", "Control", true, false):
		var c := n as Control
		var e := [c, c.visible, c.modulate]
		c.visible = true
		if c is Label:
			e.append((c as Label).text)
			(c as Label).text = PREWARM_CHARSET
		_prewarm_saved.append(e)
	var root_c: Control = match_hud.get_node("Root")
	_prewarm_saved.append([root_c, root_c.visible, root_c.modulate])
	root_c.modulate.a = 0.0
	# A method (not a lambda): the connection dies with main if it is freed before a draw.
	RenderingServer.frame_post_draw.connect(_end_prewarm_hud, CONNECT_ONE_SHOT)


func _end_prewarm_hud() -> void:
	for i in range(_prewarm_saved.size() - 1, -1, -1):
		var e: Array = _prewarm_saved[i]
		if not is_instance_valid(e[0]):
			continue
		e[0].visible = e[1]
		e[0].modulate = e[2]
		# Only labels still showing the warm-up charset go back: anything set since (names,
		# scores, hints from _start_match) stays.
		if e.size() > 3 and e[0].text == PREWARM_CHARSET:
			e[0].text = e[3]
	_prewarm_saved = []


func _snd(kind: String, played: bool) -> void:
	var c: Array = sound_counts.get(kind, [0, 0])
	c[0] += 1
	if played:
		c[1] += 1
	sound_counts[kind] = c


## FX, sound, crowd and slow-mo from one frame's session events and sim events.
func _feel(mevs: Array, dt: float, sw: Dictionary) -> void:
	var sim_dt := dt * sim.tuning.speed_scale
	var snd := sound and sfx != null
	for e in match_session.frame_sim_events:
		var sp: float = (e.vel as Vector3).length() if e.has("vel") else 0.0
		match e.type:
			"table":
				hit_fx.bounce(e.pos, sp)
				if snd:
					_snd("bounce", sfx.table_bounce(sp))
			"net":
				hit_fx.net_hit(e.pos, sp)
				if snd:
					_snd("net", sfx.net_touch(sp))
			"floor":
				if snd and sp > 0.8:
					_snd("floor", sfx.floor_bounce(sp))
			"table_side":
				if snd:
					_snd("bounce", sfx.table_bounce(sp * 0.5))
	var m = match_session.score
	for e in mevs:
		match e.type:
			"hit":
				var shot: Dictionary = e.shot
				var v: Vector3 = shot.get("vel", Vector3.ZERO)
				var c: Dictionary = shot.get("contact", {})
				var at: Vector3 = c.get("pos", sim.pos)
				var speed := v.length()
				var side: int = e.id
				hit_fx.hit(at, speed, v, side, false)
				if snd:
					_snd("hit", sfx.bat_hit(clampf(speed / 15.0, 0.0, 1.25)))
				rally_hits += 1
				if speed >= SMASH_SLOWMO and not e.get("serve", false):
					slowmo.request(SMASH_SLOWMO_T, SMASH_SLOWMO_SCALE)
					slowmo_counts.smash += 1
					_bonus = minf(0.6, _bonus + 0.35)
					if snd:
						_snd("crowd", sfx.crowd_react(0.6, "ooh"))
			"toss", "bot_toss":
				trail.reset()
				if snd:
					_snd("toss", sfx.serve_toss())
			"serve_ready", "retoss", "bot_retoss", "whiff":
				trail.reset()
				rally_hits = 0
				if snd:
					sfx.set_heartbeat(m.tag() == "MATCH POINT")
			"let":
				if snd:
					_snd("crowd", sfx.crowd_react(0.35, "ooh"))
			"point":
				var aw: Dictionary = e.award
				var you: bool = int(e.winner) == 0
				if opponent == "ai":
					if you:
						opp_bat.sulk()
					else:
						opp_bat.celebrate()
				if aw.match_over:
					slowmo.request(MATCH_SLOWMO_T, MATCH_SLOWMO_SCALE)
					slowmo_counts.match += 1
				elif aw.game_over:
					_intro_due = match_session.clock + INTRO_GAME_AFTER
				var x := clampf(excitement + (0.25 if aw.game_over else 0.0), 0.0, 1.0)
				if snd:
					_snd("sting", sfx.point_won() if you else sfx.point_lost())
					var kind := "cheer" if (you or x >= 0.6 or aw.game_over) else ("ooh" if e.reason in ["net", "serve_net"] else "applause")
					_snd("crowd", sfx.crowd_react(maxf(x, 0.45), kind))
					sfx.set_heartbeat(false)
				_bonus = minf(0.6, _bonus + (0.3 if you else 0.15))
	# Crowd: rally length + big-shot bonus (decays), cheers raise it.
	_bonus *= exp(-dt / 2.0)
	var goal := clampf(0.2 + 0.05 * rally_hits + _bonus, 0.0, 1.0)
	if match_session.phase in ["serve_ready", "bot_serve"]:
		goal = clampf(0.2 + _bonus, 0.0, 1.0)
	var nx := lerpf(excitement, goal, 1.0 - exp(-dt / 0.4))
	if absf(nx - excitement) > 0.005:
		excitement = nx
		if venue:
			venue.set_excitement(excitement)
		if snd:
			sfx.set_excitement(excitement)
	# Ribbons: the player's from the swipe speed (real time), the AI's from its swing speed;
	# both anchored on the trailing rim of the blade.
	if dt > 0.0:
		var bv := (bat.global_position - _last_bat) / dt
		_last_bat = bat.global_position
		_bat_vel = _bat_vel.lerp(bv, 1.0 - exp(-dt / RIM_TAU))
		_steer_rim(bat.get_node("Pivot"), "PlayerBladeEdge", _bat_vel)
		if opponent == "ai" and ai_opp != null:
			_opp_vel = _opp_vel.lerp(ai_opp.ai.swing_vel + ai_opp.ai.anchor_vel, 1.0 - exp(-dt / RIM_TAU))
			_steer_rim(opp_bat.get_node("Pivot"), "OpponentBladeEdge", _opp_vel)
	ribbon_player.set_speed((sw.get("vel", Vector3.ZERO) as Vector3).length())
	ribbon_player.tick(dt)
	if opponent == "ai" and ai_opp != null:
		ribbon_opp.set_speed(ai_opp.ai.swing_vel.length())
		ribbon_opp.tick(sim_dt)
	trail.set_speed(sim.vel.length())
	trail.push(ball.global_position, sim_dt)
	hit_fx.time_scale = 0.5 + 0.5 * slowmo.current_factor()
	hit_fx.tick(dt)
	_net_wobble(dt)


## T010: a camera fly-in clears any point callout still fading (the T012 intro capture showed a
## "NET / POINT TO YOU" ghost floating over the fly-in).
func _start_intro(kind) -> void:
	if match_hud:
		match_hud.clear_callout()
	play_camera.start_intro(kind)


## Moves the ribbon marker to the blade rim point opposite the motion (in the blade plane).
func _steer_rim(pivot: Node3D, marker_name: String, vel: Vector3) -> void:
	var mk := pivot.get_node_or_null(marker_name) as Node3D
	if mk == null or vel.length() < 0.5:
		return
	var local := pivot.global_transform.basis.inverse() * vel
	var d := Vector2(local.x, local.y)
	if d.length() < 1e-4:
		return
	# T010: steer mostly by the sideways motion (the swing's up component would put the anchor
	# on the bottom rim and stream the tail down the screen).
	d = Vector2(d.x, d.y * RIM_UP_WEIGHT)
	if d.length() < 1e-4:
		return
	d = -d.normalized() * BLADE_RIM
	mk.position = Vector3(d.x, d.y, 0.0)


func _net_wobble(dt: float) -> void:
	var net_node: Node3D = venue.net if venue and venue.net else null
	if net_node == null or _wobble <= 0.0:
		return
	_wobble_t += dt
	var amp := _wobble * exp(-_wobble_t / 0.25) * 0.08
	net_node.rotation.x = amp * sin(_wobble_t * 38.0)
	if _wobble_t > 1.2:
		_wobble = 0.0
		net_node.rotation.x = 0.0


func _sync_ball() -> void:
	ball.position = sim.get_render_position()
	# No ball before the first machine feed (or a launcher shot fired by a test).
	ball.visible = mode == "match" or session == null or session.feeds > 0 or shots_fired > 0
	BlobShadow.place(_ball_shadow, ball.position, 0.05, 0.6)
	_ball_shadow.visible = _ball_shadow.visible and ball.visible


# ---------------------------------------------------------------- placeholder court

func _mat(c: Color, rough: float = 0.5, metal: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


func _box(parent: Node3D, name: String, size: Vector3, center: Vector3, mat: Material,
		shadows := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = name
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = center
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _build_court() -> void:
	var court := Node3D.new()
	court.name = "Court"
	add_child(court)
	# Floor: dark surroundings, lighter glossy court rectangle.
	_box(court, "FloorOuter", Vector3(40, 0.02, 40), Vector3(0, -0.01, 0), _mat(C_OUTER, 0.45), false)
	_box(court, "CourtRect", Vector3(7.0, 0.004, 12.0), Vector3(0, 0.002, 0), _mat(C_COURT, 0.22), false)
	var line_m := _mat(C_LINE, 0.4)
	_box(court, "CourtEdgeL", Vector3(0.05, 0.005, 12.0), Vector3(-3.475, 0.0025, 0), line_m, false)
	_box(court, "CourtEdgeR", Vector3(0.05, 0.005, 12.0), Vector3(3.475, 0.0025, 0), line_m, false)
	_box(court, "CourtEdgeN", Vector3(7.0, 0.005, 0.05), Vector3(0, 0.0025, 5.975), line_m, false)
	_box(court, "CourtEdgeF", Vector3(7.0, 0.005, 0.05), Vector3(0, 0.0025, -5.975), line_m, false)
	# Barriers around the court (dark, gold top stripe), so the background is not a void.
	var bar_m := _mat(C_BARRIER, 0.6)
	var stripe_m := _mat(C_APRON, 0.5)
	for b in [[Vector3(8.0, 0.75, 0.12), Vector3(0, 0.375, -6.4)],
			[Vector3(0.12, 0.75, 12.8), Vector3(-4.0, 0.375, 0)],
			[Vector3(0.12, 0.75, 12.8), Vector3(4.0, 0.375, 0)]]:
		var bx := _box(court, "Barrier", b[0], b[1], bar_m)
		_box(court, "BarrierStripe", Vector3(b[0].x + 0.01, 0.06, b[0].z + 0.01),
				b[1] + Vector3(0, 0.33, 0), stripe_m, false)
	# Dark tiered stands behind the barriers (placeholder silhouettes for the crowd, T006).
	var stand_m := _mat(Color("150d30"), 0.8)
	for i in 4:
		var h := 1.0 + i * 0.9
		_box(court, "StandFar", Vector3(14.0, h, 1.2), Vector3(0, h * 0.5, -7.2 - i * 1.2), stand_m)
		_box(court, "StandL", Vector3(1.2, h, 16.0), Vector3(-5.0 - i * 1.2, h * 0.5, -1.0), stand_m)
		_box(court, "StandR", Vector3(1.2, h, 16.0), Vector3(5.0 + i * 1.2, h * 0.5, -1.0), stand_m)
	_build_table(court)
	_build_net(court)


func _build_table(parent: Node3D) -> void:
	var t := Node3D.new()
	t.name = "Table"
	parent.add_child(t)
	var top_c := Vector3(0, TS.TOP_Y - TS.TOP_THICKNESS * 0.5, 0)
	_box(t, "Top", Vector3(TS.WIDTH, TS.TOP_THICKNESS, TS.LENGTH), top_c, _mat(C_TABLE, 0.3))
	# 2 cm white lines on the playing surface (edges + centre line), 1 mm proud.
	var lm := _mat(C_LINE, 0.35)
	var y := TS.TOP_Y + 0.0005
	var lw := TS.LINE_W
	_box(t, "LineSideL", Vector3(lw, 0.001, TS.LENGTH), Vector3(-TS.HALF_W + lw * 0.5, y, 0), lm, false)
	_box(t, "LineSideR", Vector3(lw, 0.001, TS.LENGTH), Vector3(TS.HALF_W - lw * 0.5, y, 0), lm, false)
	_box(t, "LineEndNear", Vector3(TS.WIDTH, 0.001, lw), Vector3(0, y, TS.HALF_L - lw * 0.5), lm, false)
	_box(t, "LineEndFar", Vector3(TS.WIDTH, 0.001, lw), Vector3(0, y, -TS.HALF_L + lw * 0.5), lm, false)
	# Centre line: ITTF says 3 mm; 12 mm keeps it from breaking up into aliased dashes at distance.
	_box(t, "LineCentre", Vector3(0.012, 0.001, TS.LENGTH), Vector3(0, y, 0), lm, false)
	# White edge strip around the slab.
	var edge_y := TS.TOP_Y - TS.TOP_THICKNESS * 0.5
	_box(t, "EdgeNear", Vector3(TS.WIDTH + 0.01, TS.TOP_THICKNESS, 0.006), Vector3(0, edge_y, TS.HALF_L + 0.003), lm, false)
	_box(t, "EdgeFar", Vector3(TS.WIDTH + 0.01, TS.TOP_THICKNESS, 0.006), Vector3(0, edge_y, -TS.HALF_L - 0.003), lm, false)
	_box(t, "EdgeL", Vector3(0.006, TS.TOP_THICKNESS, TS.LENGTH), Vector3(-TS.HALF_W - 0.003, edge_y, 0), lm, false)
	_box(t, "EdgeR", Vector3(0.006, TS.TOP_THICKNESS, TS.LENGTH), Vector3(TS.HALF_W + 0.003, edge_y, 0), lm, false)
	# Chunky base: venue-colour apron under the top, two leg frames.
	var ap := _mat(C_APRON, 0.45)
	var under := TS.TOP_Y - TS.TOP_THICKNESS
	_box(t, "ApronNear", Vector3(TS.WIDTH - 0.2, 0.09, 0.04), Vector3(0, under - 0.045, TS.HALF_L - 0.12), ap)
	_box(t, "ApronFar", Vector3(TS.WIDTH - 0.2, 0.09, 0.04), Vector3(0, under - 0.045, -TS.HALF_L + 0.12), ap)
	var base := _mat(C_BASE, 0.5, 0.3)
	for zs in [-1.0, 1.0]:
		for xs in [-1.0, 1.0]:
			_box(t, "Leg", Vector3(0.08, under, 0.08), Vector3(xs * (TS.HALF_W - 0.15), under * 0.5, zs * (TS.HALF_L - 0.35)), base)
		_box(t, "Foot", Vector3(TS.WIDTH - 0.2, 0.06, 0.1), Vector3(0, 0.03, zs * (TS.HALF_L - 0.35)), base)


func _build_net(parent: Node3D) -> void:
	var n := Node3D.new()
	n.name = "Net"
	parent.add_child(n)
	var mesh_m := _mat(C_NET, 0.8)
	mesh_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mesh_m.albedo_color.a = 0.78
	var band := TS.NET_H * 0.12
	var w := TS.NET_HALF_W * 2.0
	_box(n, "Mesh", Vector3(w, TS.NET_H - band, 0.004), Vector3(0, TS.TOP_Y + (TS.NET_H - band) * 0.5, 0), mesh_m)
	_box(n, "Tape", Vector3(w, band, 0.008), Vector3(0, TS.NET_TOP_Y - band * 0.5, 0), _mat(C_LINE, 0.4))
	var post := _mat(C_BASE, 0.4, 0.5)
	for xs in [-1.0, 1.0]:
		_box(n, "Post", Vector3(0.025, TS.NET_H + 0.02, 0.05), Vector3(xs * (TS.NET_HALF_W + 0.0125), TS.TOP_Y + (TS.NET_H + 0.02) * 0.5, 0), post)
