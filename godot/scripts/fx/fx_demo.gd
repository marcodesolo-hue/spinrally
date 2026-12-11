extends Node3D
## T008 feel-library demo (scenes/fx_demo.tscn): a scripted rally on a placeholder court that
## fires every effect and sound on a loop, for screenshots and the perf test. Nothing here is
## gameplay: the ball follows analytic parabolas between scripted contacts and the two floating
## bats (AGENTS 11: bats only) swing through them on a fixed curve.
##
## Loop (~4.8 demo-seconds): opponent drive -> bounce -> player drive (coral ribbon) -> bounce
## -> opponent lob -> bounce -> player SMASH (big FX, shake, slow-mo, cheer) -> bounce -> floor
## bounces -> opponent ball into the net (net puff + wobble, "ooh") -> reset.
##
## Time: the demo clock runs at real time x tuning.speed_scale, exactly as the ball sim would,
## so the slow-mo helper (which scales tuning.speed_scale) slows the rally; hit FX follow its
## factor through hit_fx.time_scale.
##
## Tests set autoplay = false and call tick(dt) / seek(t). stress_rate > 0 adds that many
## extra random hits/bounces per real second (perf test).

const TS := preload("res://scripts/sim/table_spec.gd")
const Tuning := preload("res://scripts/sim/tuning.gd")
const UiPalette := preload("res://scripts/ui/ui_palette.gd")
const HitSurface := preload("res://scripts/player/hit_surface.gd")
const BatController := preload("res://scripts/player/bat_controller.gd")
const BlobShadow := preload("res://scripts/player/blob_shadow.gd")
const PlayCamera := preload("res://scripts/view/play_camera.gd")
const BatRibbon := preload("res://scripts/fx/bat_ribbon.gd")
const BallTrail := preload("res://scripts/fx/ball_trail.gd")
const HitFx := preload("res://scripts/fx/hit_fx.gd")
const SlowMo := preload("res://scripts/fx/slowmo.gd")
const Sfx := preload("res://scripts/audio/sfx.gd")

const G := 9.81
const BY := TS.TOP_Y + TS.BALL_R ## ball centre height at a table bounce
const PLAYER_SCALE := 2.0 ## tuning.bat_visual_scale default (T003)
const OPP_SCALE := 1.5 ## opponent_bat.gd OPP_SCALE (T004)
const BLADE_EDGE := Vector3(0.0, 0.072, 0.0) ## top edge of the 0.15 m blade, model space

@export var autoplay := true
@export var stress_rate := 0.0
@export var sound := true
@export var fx_enabled := true:
	set(v):
		fx_enabled = v
		_apply_fx_enabled()

var tuning := Tuning.new()
var demo_t := 0.0
var loop_len := 0.0
var legs: Array = [] ## {t0, t1, p0, v0, end, speed_out, ...}
var contacts: Array = [] ## {t, pos, side, dir, amp, sigma}
var events_fired := 0
var stress_events := 0
var camera: Camera3D
var ball: Node3D
var player_bat: Node3D
var opp_bat: Node3D
var player_edge: Node3D
var opp_edge: Node3D
var ribbon_player: BatRibbon
var ribbon_opp: BatRibbon
var trail: BallTrail
var hit_fx: HitFx
var slowmo: SlowMo
var sfx: Sfx
var net_node: Node3D
var label: Label

var _shake := 0.0
var _shake_t := 0.0
var _wobble := 0.0
var _wobble_t := 0.0
var _rng := RandomNumberGenerator.new()
var _stress_acc := 0.0
var _ball_shadow: MeshInstance3D
var _built := false
var _real_clock := 0.0


func _ready() -> void:
	build()


func build() -> void:
	if _built:
		return
	_built = true
	_rng.seed = 808
	_build_world()
	_build_script()
	ball = _make_ball()
	add_child(ball)
	_ball_shadow = BlobShadow.make("BallShadow")
	add_child(_ball_shadow)
	player_bat = _make_bat("PlayerBat", PLAYER_SCALE)
	opp_bat = _make_bat("OpponentBat", OPP_SCALE)
	player_edge = player_bat.get_node("Pivot/BladeEdge")
	opp_edge = opp_bat.get_node("Pivot/BladeEdge")
	ribbon_player = BatRibbon.new()
	ribbon_player.autoplay = false
	ribbon_player.set_color(UiPalette.PLAYER)
	add_child(ribbon_player)
	ribbon_player.track(player_edge)
	ribbon_opp = BatRibbon.new()
	ribbon_opp.autoplay = false
	ribbon_opp.set_color(UiPalette.OPPONENT)
	ribbon_opp.width = 0.06
	add_child(ribbon_opp)
	ribbon_opp.track(opp_edge)
	trail = BallTrail.new()
	trail.autoplay = false
	add_child(trail)
	trail.track(ball)
	hit_fx = HitFx.new()
	hit_fx.autoplay = false
	add_child(hit_fx)
	hit_fx.shake_requested.connect(_on_shake)
	hit_fx.net_wobble.connect(_on_wobble)
	slowmo = SlowMo.new()
	slowmo.autoplay = false
	add_child(slowmo)
	slowmo.setup(tuning)
	sfx = Sfx.new()
	add_child(sfx)
	sfx.enabled = sound
	if sound:
		sfx.set_excitement(0.2)
	_build_label()
	_apply_fx_enabled()
	_pose(0.0)


func _apply_fx_enabled() -> void:
	if not _built:
		return
	ribbon_player.fx_enabled = fx_enabled
	ribbon_opp.fx_enabled = fx_enabled
	trail.fx_enabled = fx_enabled
	hit_fx.fx_enabled = fx_enabled


# ---------------------------------------------------------------- scripted rally

func _leg(p0: Vector3, p1: Vector3, dur: float, end: String) -> void:
	var t0: float = legs.back().t1 if legs.size() > 0 else 0.0
	var v0 := (p1 - p0) / dur + Vector3(0.0, 0.5 * G * dur, 0.0)
	legs.append({"t0": t0, "t1": t0 + dur, "p0": p0, "v0": v0, "p1": p1, "end": end})


func _pause(dur: float, at: Vector3) -> void:
	var t0: float = legs.back().t1
	legs.append({"t0": t0, "t1": t0 + dur, "p0": at, "v0": Vector3.ZERO, "p1": at, "end": "rest", "still": true})


func _build_script() -> void:
	var o1 := Vector3(-0.3, 0.95, -1.62)
	var b1 := Vector3(0.25, BY, 0.9)
	var p1 := Vector3(0.35, 1.0, 1.62)
	var b2 := Vector3(-0.3, BY, -0.8)
	var o2 := Vector3(-0.4, 0.98, -1.65)
	var b3 := Vector3(0.1, BY, 0.6)
	var p2 := Vector3(0.12, 1.2, 1.45)
	var b4 := Vector3(-0.45, BY, -0.9)
	var f1 := Vector3(-0.75, TS.BALL_R, -3.3)
	var f2 := Vector3(-0.95, TS.BALL_R, -4.2)
	var o3 := Vector3(0.25, 0.94, -1.6)
	var b5 := Vector3(0.18, BY, -0.75)
	var n1 := Vector3(0.12, TS.NET_TOP_Y - 0.035, -TS.BALL_R)
	var b6 := Vector3(0.1, BY, -0.12)
	_leg(o1, b1, 0.36, "table") # opponent drive
	_leg(b1, p1, 0.24, "player_hit")
	_leg(p1, b2, 0.33, "table") # player drive
	_leg(b2, o2, 0.26, "opp_hit")
	_leg(o2, b3, 0.47, "table") # opponent floats one up
	_leg(b3, p2, 0.32, "player_smash")
	_leg(p2, b4, 0.13, "table") # smash, ~19 m/s
	_leg(b4, f1, 0.32, "floor")
	_leg(f1, f2, 0.36, "floor")
	_pause(0.35, f2)
	_leg(o3, b5, 0.24, "table") # opponent ball into the net
	_leg(b5, n1, 0.2, "net")
	_leg(n1, b6, 0.2, "table")
	_pause(0.3, b6)
	loop_len = legs.back().t1
	# Bat contacts: each hit leg starts at a bat contact.
	_contact(legs[0].t0, o1, 1, legs[0].v0, 0.3, 0.07)
	_contact(legs[2].t0, p1, 0, legs[2].v0, 0.32, 0.055)
	_contact(legs[4].t0, o2, 1, legs[4].v0, 0.26, 0.08)
	_contact(legs[6].t0, p2, 0, legs[6].v0, 0.5, 0.045)
	_contact(legs[10].t0, o3, 1, legs[10].v0, 0.24, 0.08)


## A bat swing through `pos` at time t: offset(tau) = amp * tanh(tau / sigma) along the swing
## direction, so the bat speed at contact is amp / sigma (drive ~5.8 m/s, smash ~11 m/s).
func _contact(t: float, pos: Vector3, side: int, ball_v: Vector3, amp: float, sigma: float) -> void:
	var fwd := Vector3(0, 0, -1) if side == 0 else Vector3(0, 0, 1)
	var dir := (Vector3(ball_v.x * 0.03, 0.55, 0.0) + fwd).normalized()
	if ball_v.y < -1.0: # smash: forward and down
		dir = (fwd + Vector3(0.1, -0.35, 0.0)).normalized()
	contacts.append({"t": t, "pos": pos, "side": side, "dir": dir, "amp": amp, "sigma": sigma})


func ball_pos_at(t: float) -> Vector3:
	for l in legs:
		if t <= l.t1:
			var tt: float = t - l.t0
			if l.get("still", false):
				return l.p0
			return l.p0 + l.v0 * tt + Vector3(0.0, -0.5 * G * tt * tt, 0.0)
	return legs.back().p1


func _leg_at(t: float) -> Dictionary:
	for l in legs:
		if t <= l.t1:
			return l
	return legs.back()


func _bat_pos(side: int, t: float) -> Vector3:
	var idle := Vector3(0.25, TS.TOP_Y + 0.22, TS.HALF_L + 0.25) if side == 0 else Vector3(0.0, TS.TOP_Y + 0.12, -TS.HALF_L - 0.25)
	var best: Dictionary = {}
	var best_d := INF
	for c in contacts:
		if c.side != side:
			continue
		for wrap in [-loop_len, 0.0, loop_len]:
			var d := absf(t - (c.t + wrap))
			if d < best_d:
				best_d = d
				best = c.duplicate()
				best.t = c.t + wrap
	if best.is_empty():
		return idle
	var tau: float = t - best.t
	var swing: Vector3 = best.pos + best.dir * best.amp * tanh(tau / best.sigma)
	# Blend to idle well away from the contact (the blend itself stays slow: < 1.5 m/s).
	var w := 1.0 - smoothstep(0.22, 0.6, absf(tau))
	return idle.lerp(swing, w)


func _pose(t: float) -> void:
	var bp := ball_pos_at(t)
	ball.position = bp
	BlobShadow.place(_ball_shadow, bp, 0.05, 0.6)
	_place_bat(player_bat, 0, t)
	_place_bat(opp_bat, 1, t)


func _place_bat(bat: Node3D, side: int, t: float) -> void:
	var p := _bat_pos(side, t)
	bat.position = p
	# Face toward the other end, tilted by the swing; tip up and out (bat_controller pose).
	var close := deg_to_rad(22.0)
	var nf := Vector3(0.0, -sin(close), -cos(close))
	var tip := Vector3(0.5, 1.0, 0.0).normalized()
	if side == 1:
		nf = Vector3(nf.x, nf.y, -nf.z)
		tip = Vector3(-0.5, 1.0, 0.0).normalized()
	nf = nf.rotated(Vector3.UP, deg_to_rad(24.0) * (1.0 if side == 0 else -1.0))
	var z := nf
	var y := (tip - z * tip.dot(z)).normalized()
	var x := y.cross(z).normalized()
	var s: float = PLAYER_SCALE if side == 0 else OPP_SCALE
	(bat.get_node("Pivot") as Node3D).basis = Basis(x, y, z).scaled(Vector3.ONE * s)


# ---------------------------------------------------------------- frame

func _process(delta: float) -> void:
	if autoplay:
		tick(delta)


## One real frame of dt seconds.
func tick(dt: float) -> void:
	_real_clock += dt
	if not autoplay and sfx:
		# Hand-stepped (tests): cooldowns follow the demo's real-time clock, not the wall clock.
		sfx.clock_override_ms = int(_real_clock * 1000.0)
	slowmo.advance(dt)
	var sim_dt := dt * tuning.speed_scale
	var t0 := demo_t
	demo_t += sim_dt
	_fire_between(t0, demo_t)
	if demo_t >= loop_len:
		demo_t -= loop_len
		_fire_between(-0.0001, demo_t)
	_pose(demo_t)
	ribbon_player.tick(sim_dt)
	ribbon_opp.tick(sim_dt)
	trail.push(ball.global_position, sim_dt)
	# Hit FX slow down with the slow-mo, but only halfway (full-depth slow-mo kept the rings
	# on screen three times longer, over the ball's path).
	hit_fx.time_scale = 0.5 + 0.5 * slowmo.current_factor()
	if stress_rate > 0.0:
		_stress(dt)
	hit_fx.tick(dt)
	_camera_fx(dt)
	if label:
		label.text = "SLOW-MO x%.2f" % slowmo.current_factor() if slowmo.active else ""


## Jumps the demo clock to t (no events fired in between); FX state is cleared.
func seek(t: float) -> void:
	demo_t = fposmod(t, loop_len)
	trail.reset()
	_pose(demo_t)


func _fire_between(a: float, b: float) -> void:
	for i in legs.size():
		var l: Dictionary = legs[i]
		if l.t1 > a and l.t1 <= b:
			_fire(i)


func _fire(i: int) -> void:
	var l: Dictionary = legs[i]
	events_fired += 1
	var at: Vector3 = l.p1
	var vin: Vector3 = l.v0 + Vector3(0, -G * (l.t1 - l.t0), 0) if not l.get("still", false) else Vector3.ZERO
	var nxt: Dictionary = legs[(i + 1) % legs.size()]
	var vout: Vector3 = nxt.v0
	match l.end:
		"rest":
			# The ball reappears on the opponent's bat: clear the trail, then the opponent hits.
			trail.reset()
			hit_fx.hit(nxt.p0, vout.length(), vout, 1, false)
			if sound:
				sfx.bat_hit(clampf(vout.length() / 15.0, 0.0, 1.25))
				sfx.ui_click()
		"table":
			hit_fx.bounce(at, vin.length())
			if sound:
				sfx.table_bounce(vin.length())
				if i == 4:
					sfx.crowd_react(0.45) # long rally -> applause
		"floor":
			if sound:
				sfx.floor_bounce(vin.length())
				if i == 7:
					sfx.point_won()
					sfx.crowd_react(0.9, "cheer")
					sfx.set_excitement(0.75)
				else:
					sfx.serve_toss()
					sfx.ui_hover()
		"net":
			hit_fx.net_hit(at, vin.length())
			if sound:
				sfx.net_touch(vin.length())
				sfx.crowd_react(0.5, "ooh")
				sfx.point_lost()
				sfx.set_heartbeat(false)
				sfx.set_excitement(0.3)
		"player_hit", "opp_hit":
			var side := 0 if l.end == "player_hit" else 1
			hit_fx.hit(at, vout.length(), vout, side, false)
			if sound:
				sfx.bat_hit(clampf(vout.length() / 15.0, 0.0, 1.25))
		"player_smash":
			hit_fx.hit(at, vout.length(), vout, 0, false)
			slowmo.request(1.1, 0.3)
			if sound:
				sfx.bat_hit(1.25)
				sfx.set_heartbeat(true)


func _stress(dt: float) -> void:
	_stress_acc += dt * stress_rate
	while _stress_acc >= 1.0:
		_stress_acc -= 1.0
		stress_events += 1
		var p := Vector3(_rng.randf_range(-0.7, 0.7), BY, _rng.randf_range(-1.3, 1.3))
		if stress_events % 2 == 0:
			p.y = _rng.randf_range(0.85, 1.2)
			var v := Vector3(_rng.randf_range(-2, 2), _rng.randf_range(0, 3), -signf(p.z) * _rng.randf_range(6, 20))
			hit_fx.hit(p, v.length(), v, 0 if p.z > 0 else 1, stress_events % 10 == 0)
			if sound:
				sfx.bat_hit(clampf(v.length() / 15.0, 0.0, 1.25), stress_events % 14 == 0)
		else:
			hit_fx.bounce(p, _rng.randf_range(3, 16))
			if sound:
				sfx.table_bounce(8.0)


func _on_shake(strength: float, duration: float) -> void:
	_shake = maxf(_shake, strength)
	_shake_t = duration


func _on_wobble(_pos: Vector3, strength: float) -> void:
	_wobble = maxf(_wobble, strength)
	_wobble_t = 0.0


## Demo-only consumers of the two hooks (T012 wires the real camera and net).
func _camera_fx(dt: float) -> void:
	if camera == null:
		return
	var off := Vector3.ZERO
	if _shake_t > 0.0:
		_shake_t -= dt
		var a := _shake * 0.012 * clampf(_shake_t / 0.18, 0.0, 1.0)
		off = Vector3(_rng.randf_range(-a, a), _rng.randf_range(-a, a), 0.0)
	camera.h_offset = off.x
	camera.v_offset = off.y
	if net_node and _wobble > 0.0:
		_wobble_t += dt
		var amp := _wobble * exp(-_wobble_t / 0.25) * 0.08
		net_node.rotation.x = amp * sin(_wobble_t * 38.0)
		if _wobble_t > 1.2:
			_wobble = 0.0
			net_node.rotation.x = 0.0


# ---------------------------------------------------------------- world

func _build_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.04, 0.026, 0.09)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.58, 0.85)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.05
	env.tonemap_white = 6.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var key := DirectionalLight3D.new()
	key.light_energy = 1.25
	key.light_color = Color(1, 0.97, 0.92)
	key.shadow_enabled = true
	key.rotation_degrees = Vector3(-56, 32, 0)
	add_child(key)
	var spot := SpotLight3D.new()
	spot.position = Vector3(0, 5.5, 0)
	spot.rotation_degrees = Vector3(-90, 0, 0)
	spot.light_energy = 6.0
	spot.spot_range = 9.0
	spot.spot_angle = 38.0
	add_child(spot)
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(60, 60)
	floor_mi.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color("2a2f5e")
	fm.roughness = 0.4
	floor_mi.material_override = fm
	add_child(floor_mi)
	var table := _load_scene("res://assets/models/table.glb")
	if table:
		add_child(table)
	else:
		var box := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(TS.WIDTH, TS.TOP_THICKNESS, TS.LENGTH)
		box.mesh = bm
		box.position = Vector3(0, TS.TOP_Y - TS.TOP_THICKNESS * 0.5, 0)
		var tm := StandardMaterial3D.new()
		tm.albedo_color = Color("17245e")
		box.material_override = tm
		add_child(box)
	net_node = _load_scene("res://assets/models/net.glb")
	if net_node:
		add_child(net_node)
	camera = PlayCamera.new()
	camera.name = "PlayCamera"
	add_child(camera)
	camera.current = true


func _load_scene(path: String) -> Node3D:
	if ResourceLoader.exists(path):
		var ps = load(path)
		if ps is PackedScene:
			return ps.instantiate()
	return null


func _make_ball() -> Node3D:
	var mi := MeshInstance3D.new()
	mi.name = "Ball"
	var sm := SphereMesh.new()
	sm.radius = TS.BALL_R
	sm.height = TS.BALL_R * 2.0
	mi.mesh = sm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1, 1, 1)
	m.roughness = 0.35
	m.emission_enabled = true
	m.emission = Color(1, 1, 1)
	m.emission_energy_multiplier = 0.35
	mi.material_override = m
	return mi


func _make_bat(bat_name: String, s: float) -> Node3D:
	var root := Node3D.new()
	root.name = bat_name
	var pivot := Node3D.new()
	pivot.name = "Pivot"
	root.add_child(pivot)
	var bc := BatController.new()
	var model: Node3D = bc._load_model()
	bc.free()
	pivot.add_child(model)
	var edge := Marker3D.new()
	edge.name = "BladeEdge"
	edge.position = BLADE_EDGE
	pivot.add_child(edge)
	pivot.scale = Vector3.ONE * s
	add_child(root)
	return root


func _build_label() -> void:
	var cl := CanvasLayer.new()
	add_child(cl)
	label = Label.new()
	if ResourceLoader.exists("res://ui/theme.tres"):
		label.theme = load("res://ui/theme.tres")
	label.add_theme_font_size_override("font_size", UiPalette.SIZE_M)
	label.add_theme_color_override("font_color", UiPalette.GOLD)
	label.position = Vector2(UiPalette.GRID * 3, UiPalette.GRID * 3)
	cl.add_child(label)
