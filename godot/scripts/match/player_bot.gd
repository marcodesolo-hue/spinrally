extends RefCounted
## Scripted stand-in for the player's hand (T004 tests and captures; same approach as the T003
## practice bot): decides where the player's bat is each frame of a MatchSession.
##   serve_ready: holds the bat still for a moment, then tosses (session.toss());
##   toss: once the ball falls, swipes up the hitting surface through the falling ball;
##   rally: when the player's bat is armed, predicts the crossing of the hitting surface after
##   the bounce and swipes through it at a random angle and speed, with timing/position error.
## Errors (skill) are seeded, so a match replays identically.
##
## T014: height_mode "auto" (set `camera` too): the bot moves a cursor only (screen px through
## the play camera) and the bat follows the T014 auto height exactly as the game's bat does
## (AutoHeight + HitSurface.auto_point); it picks a strike point on the ball's path after the
## bounce, puts the cursor over it at the planned time and swipes the cursor through it (the
## swipe planned on the T003 plane, as in manual mode, converted to cursor px/s). swipe_pos is
## the brush point: pass it to session.update(dt, bat, bot.swipe_pos). "manual" (default): the
## T004 behaviour, the bat placed on the hitting surface (swipe_pos = the bat).
## Preload it: const PlayerBot := preload("res://scripts/match/player_bot.gd")

const TS := preload("res://scripts/sim/table_spec.gd")
const HitSurface := preload("res://scripts/player/hit_surface.gd")
const AutoHeight := preload("res://scripts/player/auto_height.gd")
## T014 auto mode: preferred strike depth (m, behind the end line) on the path after the bounce.
const STRIKE_Z := TS.HALF_L + 0.3

var rng := RandomNumberGenerator.new()
## Position error sigma (m), timing error sigma (s), swipe angle range (deg), speed range (m/s).
var pos_sigma := 0.02
var time_sigma := 0.008
var angle_deg := 20.0
var speed_range := Vector2(2.5, 3.5)
## Serve swipe speed range (m/s) and angle range (deg).
var serve_speed := Vector2(1.6, 3.2)
var serve_angle_deg := 15.0
## Chance per stroke of a clear mistake: a late swing (the ball gets past) or a wild swipe
## (fast and sideways, beyond what aim assist saves). Rallies end through these.
var miss_chance := 0.0
var wild_chance := 0.0
## Seconds to hold before tossing.
var toss_wait := 0.35

var plan := {}
var _plan_key := ""
var _ready_since := -1.0
var rest := HitSurface.point_at(0.0, TS.TOP_Y + 0.25)
## T014: "manual" | "auto" (needs camera), the auto height state, cursor and swipe point.
var height_mode := "manual"
var camera: Camera3D
var auto: AutoHeight
var cursor := Vector2.ZERO
var swipe_pos := Vector3.INF
var _rest_cursor := Vector2.INF
var _toss_y := NAN


func _init(seed_value: int = 7) -> void:
	rng.seed = seed_value


## Bat position for the frame that ends at session.clock + dt. Call before session.update(),
## and pass swipe_pos as its third argument (T014).
func bat_for(session, dt: float) -> Vector3:
	if height_mode == "auto":
		return _auto_bat_for(session, dt)
	swipe_pos = _manual_bat_for(session, dt)
	return swipe_pos


func _manual_bat_for(session, dt: float) -> Vector3:
	var t_end: float = session.clock + dt
	var shift: float = session.surface_shift
	match session.phase:
		"serve_ready":
			plan = {}
			if _ready_since < 0.0:
				_ready_since = session.clock
				rest = HitSurface.point_at(rng.randf_range(-0.3, 0.3), TS.TOP_Y + rng.randf_range(0.12, 0.22))
			if session.clock - _ready_since >= toss_wait:
				session.toss()
				_ready_since = -1.0
			return HitSurface.clamp_point(rest, shift)
		"toss":
			if plan.is_empty() and session.sim.vel.y < 0.0:
				_plan_serve(session)
		"rally":
			if session.armed_id == 0:
				var key := "%d" % session.hits[1]
				if _plan_key != key:
					_plan_key = key
					plan = {}
					var c: Dictionary = session.predict_crossing()
					if c.get("ok", false):
						var phi := deg_to_rad(rng.randf_range(-angle_deg, angle_deg))
						var dir := (HitSurface.up_dir() * cos(phi) + Vector3.RIGHT * sin(phi))
						var err := Vector3.RIGHT * rng.randfn(0.0, pos_sigma) + HitSurface.up_dir() * rng.randfn(0.0, pos_sigma)
						plan = {"c": c.pos + err, "tc": c.t + rng.randfn(0.0, time_sigma), "dir": dir,
								"speed": rng.randf_range(speed_range.x, speed_range.y)}
						var roll := rng.randf()
						if roll < miss_chance:
							plan.tc += 0.3 # far too late
							plan["mistake"] = "late"
						elif roll < miss_chance + wild_chance:
							var wa := deg_to_rad(rng.randf_range(55.0, 80.0) * (1.0 if rng.randf() < 0.5 else -1.0))
							plan.dir = HitSurface.up_dir() * cos(wa) + Vector3.RIGHT * sin(wa)
							plan.speed = rng.randf_range(5.0, 7.0)
							plan["mistake"] = "wild"
		_:
			_ready_since = -1.0
	if not plan.is_empty() and t_end > float(plan.tc) + 0.4:
		plan = {} # swing finished: recover to the ready position
	if plan.is_empty():
		return HitSurface.clamp_point(rest, shift)
	return swipe_at(plan, t_end, shift)


## The ball falls straight down through its hold point (on the hitting surface): swipe up
## through that point as it gets there.
func _plan_serve(session) -> void:
	var sim: BallSim = session.sim
	# Time for the ball to fall from its height to the hold height.
	var hold: Vector3 = session.hold_position(session._bat)
	var drop := maxf(0.0, sim.pos.y - hold.y)
	var g: float = BallSim.G * session.tuning.gravity_scale
	var vy := -sim.vel.y
	var tf: float = (-vy + sqrt(vy * vy + 2.0 * g * drop)) / g
	var phi := deg_to_rad(rng.randf_range(-serve_angle_deg, serve_angle_deg))
	var dir := (HitSurface.up_dir() * cos(phi) + Vector3.RIGHT * sin(phi))
	plan = {"c": Vector3(sim.pos.x, sim.pos.y - drop, sim.pos.z), "tc": session.clock + tf,
			"dir": dir, "speed": rng.randf_range(serve_speed.x, serve_speed.y), "serve": true}


## Bot bat position at session time t: waits at the swipe start, swipes through the planned
## point at the planned time, holds at the end (T003 test's _bot_bat).
static func swipe_at(p: Dictionary, t: float, shift: float) -> Vector3:
	var lead := 0.1
	var tt := clampf(t - float(p.tc), -lead, 0.08)
	var pos: Vector3 = p.c + p.dir * p.speed * tt
	return HitSurface.clamp_point(pos, shift)


# ---------------------------------------------------------------- T014 auto height mode

func _auto_bat_for(session, dt: float) -> Vector3:
	if auto == null:
		auto = AutoHeight.new(session.tuning)
	var t_end: float = session.clock + dt
	match session.phase:
		"serve_ready":
			plan = {}
			if _ready_since < 0.0:
				_ready_since = session.clock
				_rest_cursor = camera.unproject_position(Vector3(rng.randf_range(-0.3, 0.3),
						auto.neutral(), STRIKE_Z - rng.randf_range(0.0, 0.2)))
			if session.clock - _ready_since >= toss_wait:
				session.toss()
				_toss_y = session.sim.pos.y
				_ready_since = -1.0
		"toss":
			if plan.is_empty() and session.sim.vel.y < 0.0:
				_plan_serve_auto(session)
		"rally":
			if session.armed_id == 0:
				var key := "%d" % session.hits[1]
				if _plan_key != key:
					_plan_key = key
					plan = {}
					_plan_rally_auto(session)
		_:
			_ready_since = -1.0
	if not plan.is_empty() and t_end > float(plan.tc) + 0.4:
		plan = {}
	if _rest_cursor == Vector2.INF:
		_rest_cursor = camera.unproject_position(Vector3(0.0, auto.neutral(), STRIKE_Z))
	cursor = _rest_cursor if plan.is_empty() else cursor_at(plan, t_end)
	var o := camera.project_ray_origin(cursor)
	var d := camera.project_ray_normal(cursor)
	var p := auto.step(dt, o, d, session.sim, AutoHeight.context(session))
	swipe_pos = HitSurface.brush_point(o, d)
	return p


## Cursor of an auto-mode plan at time t: waits at the swipe start, swipes through the strike
## point's screen position at the planned time, holds at the end.
## A late plan ("wait_off") waits off the ball's line until its swing starts.
static func cursor_at(p: Dictionary, t: float) -> Vector2:
	var tt := clampf(t - float(p.tc), -0.1, 0.08)
	if t - float(p.tc) < -0.1 and p.has("wait_off"):
		return p.s + p.cv * tt + p.wait_off
	return p.s + p.cv * tt


## Cursor velocity (px/s) that moves the brush point (the cursor ray on the T003 plane) at
## `speed` m/s along `dir` (in that plane) from screen point s.
static func cursor_vel(cam: Camera3D, s: Vector2, dir: Vector3, speed: float) -> Vector2:
	var b := HitSurface.brush_point(cam.project_ray_origin(s), cam.project_ray_normal(s))
	var eps := 0.01
	return (cam.unproject_position(b + dir * eps) - cam.unproject_position(b)) / eps * speed


## Strike point on the predicted path after the bounce on the player's half (before a second
## bounce or the floor), inside the auto reach, nearest z_pref in depth: {ok, pos, sim_t}.
## bounced: the ball already bounced (the path is hittable from now).
static func strike_point(sim: BallSim, bounced: bool = false, z_pref: float = STRIKE_Z) -> Dictionary:
	var pr := sim.predict(2.0)
	var start_t := -INF if bounced else INF
	var end_t := INF
	for e in pr.events:
		if e.type == "floor":
			end_t = minf(end_t, e.t)
			break
		if e.type == "table" and e.side == TS.SIDE_PLAYER:
			if start_t == INF:
				start_t = e.t
			else:
				end_t = minf(end_t, e.t)
				break
	var best := {"ok": false}
	var best_d := INF
	for i in pr.points.size():
		var t: float = pr.times[i]
		if t <= start_t:
			continue
		if t >= end_t:
			break
		var q: Vector3 = pr.points[i]
		if q.z < HitSurface.AUTO_Z_NEAR + 0.05 or q.z > HitSurface.AUTO_Z_FAR - 0.05:
			continue
		if q.y < HitSurface.auto_y_min(q.z) + 0.04 or q.y > HitSurface.AUTO_Y_MAX - 0.05:
			continue
		if absf(q.x) > HitSurface.X_MAX - 0.05:
			continue
		var dz := absf(q.z - z_pref)
		if dz < best_d:
			best_d = dz
			best = {"ok": true, "pos": q, "sim_t": t}
	return best


func _plan_rally_auto(session) -> void:
	var sim: BallSim = session.sim
	var c := strike_point(sim, session.referee.landed)
	if not c.get("ok", false):
		return
	var tc: float = session.clock + (float(c.sim_t) - sim.get_time()) / session.tuning.speed_scale
	var phi := deg_to_rad(rng.randf_range(-angle_deg, angle_deg))
	var dir := HitSurface.up_dir() * cos(phi) + Vector3.RIGHT * sin(phi)
	var err := Vector3.RIGHT * rng.randfn(0.0, pos_sigma) + HitSurface.up_dir() * rng.randfn(0.0, pos_sigma)
	var speed := rng.randf_range(speed_range.x, speed_range.y)
	plan = {"c": c.pos + err, "tc": tc + rng.randfn(0.0, time_sigma), "dir": dir, "speed": speed}
	var roll := rng.randf()
	if roll < miss_chance:
		plan.tc += 0.3
		plan["mistake"] = "late"
	elif roll < miss_chance + wild_chance:
		var wa := deg_to_rad(rng.randf_range(55.0, 80.0) * (1.0 if rng.randf() < 0.5 else -1.0))
		plan.dir = HitSurface.up_dir() * cos(wa) + Vector3.RIGHT * sin(wa)
		plan.speed = rng.randf_range(5.0, 7.0)
		plan["mistake"] = "wild"
	plan["s"] = camera.unproject_position(plan.c)
	plan["cv"] = cursor_vel(camera, plan.s, plan.dir, plan.speed)
	if plan.get("mistake", "") == "late":
		# A late hand is not waiting on the ball's line (in auto mode a still cursor on it
		# would block the ball): it waits 0.45 m to the side until its late swing.
		var side := 1.0 if plan.c.x < 0.0 else -1.0
		plan["wait_off"] = camera.unproject_position(plan.c + Vector3.RIGHT * 0.45 * side) - plan.s


## Serve: the bat sits in the toss's column under the cursor (AutoHeight TOSS), so the cursor
## swipes up through the ball's screen position as it falls back to its launch height.
func _plan_serve_auto(session) -> void:
	var sim: BallSim = session.sim
	var y0: float = _toss_y if not is_nan(_toss_y) else sim.pos.y - float(session.tuning.toss_height)
	var drop := maxf(0.0, sim.pos.y - y0)
	var g: float = BallSim.G * session.tuning.gravity_scale
	var vy := -sim.vel.y
	var tf: float = (-vy + sqrt(vy * vy + 2.0 * g * drop)) / g
	var phi := deg_to_rad(rng.randf_range(-serve_angle_deg, serve_angle_deg))
	var dir := HitSurface.up_dir() * cos(phi) + Vector3.RIGHT * sin(phi)
	plan = {"c": Vector3(sim.pos.x, sim.pos.y - drop, sim.pos.z), "tc": session.clock + tf,
			"dir": dir, "speed": rng.randf_range(serve_speed.x, serve_speed.y), "serve": true}
	plan["s"] = camera.unproject_position(plan.c)
	plan["cv"] = cursor_vel(camera, plan.s, plan.dir, plan.speed)
