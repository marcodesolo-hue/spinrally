extends RefCounted
## Automatic bat height (T014, Tuning.height_mode = "auto"). Node-free, so the game's bat
## (bat_controller.gd), the scripted player bot and the headless tests run the same logic.
##
## The cursor ray (from the play camera through the cursor) is the set of bat positions that
## sit under the cursor; the bat's height h picks one of them (HitSurface.auto_point), so the
## cursor's screen x / y move the bat side to side and forward / back while h is chosen here:
##   - no ball coming (ctx NONE): h eases to the neutral height (table + auto_neutral_height);
##   - a ball coming to the player (ctx INCOMING / INCOMING_BOUNCED): BallSim.predict gives the
##     ball's path (cached; re-predicted only when the ball leaves the cached path, i.e. after a
##     launch or a hit). The part of it the player may hit is the stretch after the bounce on
##     the player's half, up to a second bounce, the floor or the end of the reach. The goal is
##     the ball's height where that stretch crosses the cursor ray (seen side-on: the ray's
##     height at the ball's depth equals the ball's height), the earliest such crossing still
##     ahead of the ball. If the crossing falls outside the depth reach the bat is clamped
##     there and the goal is the ball's height at the clamped depth. If the ray does not cross
##     the path the goal is the height of the path point nearest the ray (vertically); once the
##     ball has passed the bat the height is held until the ball is PASSED_HOLD beyond it, then
##     the goal is the neutral height again;
##   - the serve toss (ctx TOSS): the toss rises and falls straight down, so its path is a
##     vertical line at the ball's (x, z); the goal is the height where the cursor ray meets
##     that line (the ray's height at the ball's depth), clamped to the toss's span (TOSS_BELOW
##     under the ball's launch height .. its apex). The bat sits in the ball's column, under the
##     cursor; the falling ball meets it as its image reaches the cursor, and a cursor swipe up
##     through the ball moves the bat up through it (a topspin serve). Same rule as in a rally:
##     the bat goes where the ball's path crosses the cursor ray.
##   - h = goal + e: while the goal moves continuously (the cursor sweeping along the path, the
##     toss falling) the bat follows it exactly, with no lag (a lagging height would put the bat
##     off the ball in depth too, since it sits on the cursor ray: ~2.5 cm of depth per cm of
##     height). A jump of the goal (a new ball, the ball gone past, the ray switching to another
##     crossing, a change of context) goes into the offset e, which a critically damped spring
##     eases to 0 (90 % in auto_height_t90, never overshooting), shown auto_height_lead seconds
##     ahead along its own decay (a small lead: settles a little sooner, still no overshoot).
##     The lead in time is also built in: the goal is where the ball WILL meet the bat, not
##     where it is now. The goal is clamped to the reach (HitSurface.AUTO_Y_MIN .. AUTO_Y_MAX,
##     never into the table).
## Preload it: const AutoHeight := preload("res://scripts/player/auto_height.gd")

const TS := preload("res://scripts/sim/table_spec.gd")
const Tuning := preload("res://scripts/sim/tuning.gd")
const HitSurface := preload("res://scripts/player/hit_surface.gd")

## What the ball is doing, from the player's point of view (context()).
enum { NONE, INCOMING, INCOMING_BOUNCED, TOSS, INCOMING_NO_BOUNCE }

## Prediction horizon (s). A goal change per step larger than JUMP + GOAL_VEL_MAX * dt (or a
## change of goal source) is a jump, eased by the spring; smaller changes are followed.
const PREDICT_T := 2.0
const JUMP := 0.02
const GOAL_VEL_MAX := 8.0
## Once the ball is past the bat's depth the height is held until it is this far past (m).
const PASSED_HOLD := 0.5
## Serve toss: lowest goal below the ball's launch height (m).
const TOSS_BELOW := 0.3

var tuning: Tuning
## Current height (m, bat centre before the reach clamp), its velocity, and the goal.
var h := 0.0
var v := 0.0
var goal := 0.0
var goal_vel := 0.0
## Last goal source: "neutral", "crossing", "clamped", "nearest", "held", "passed", "toss".
var source := "neutral"
## Path crossing used for the goal (world), when source is "crossing" / "clamped".
var crossing := Vector3.INF
## Number of predictions made (cache misses), for tests.
var predictions := 0

var _prev_goal := NAN
var _prev_group := ""
## Spring offset (h - goal) and its velocity.
var _e := 0.0
var _ev := 0.0
var _pts := PackedVector3Array()
var _times := PackedFloat64Array()
var _ticks0 := -1
var _p0 := Vector3.INF
var _seg_a := 0
var _seg_b := -1
var _kind := -1
## Serve toss: launch height, apex, and the sim tick last seen (a lower tick = a new toss).
var _toss_y0 := 0.0
var _toss_top := 0.0
var _toss_ticks := -1


func _init(p_tuning: Tuning = null) -> void:
	tuning = p_tuning if p_tuning != null else Tuning.new()
	h = neutral()
	goal = h


func neutral() -> float:
	return TS.TOP_Y + tuning.auto_neutral_height


## Resets to a height (default neutral) at rest and drops the cached path.
func reset(height: float = NAN) -> void:
	h = neutral() if is_nan(height) else height
	v = 0.0
	goal = h
	goal_vel = 0.0
	_prev_goal = NAN
	_prev_group = ""
	_e = 0.0
	_ev = 0.0
	_ticks0 = -1
	source = "neutral"


## The ball context of a session (PracticeSession or MatchSession) for the player's bat.
static func context(session) -> int:
	if session == null:
		return NONE
	if "phase" in session: # MatchSession
		if session.phase == "toss":
			return TOSS
		if session.phase == "rally" and session.armed_id == 0:
			return INCOMING_BOUNCED if session.referee.landed else INCOMING
		return NONE
	if session.state == "incoming": # PracticeSession
		return INCOMING_BOUNCED if session.bounced else INCOMING
	return NONE


## One frame: updates the height for the cursor ray (o, unit d) and returns the bat centre.
## dt <= 0 snaps the height to the goal (settled pose).
func step(dt: float, o: Vector3, d: Vector3, sim: BallSim, ctx: int) -> Vector3:
	goal = _goal(o, d, sim, ctx)
	var group := _group(source)
	if dt <= 0.0:
		h = goal
		v = 0.0
		goal_vel = 0.0
		_e = 0.0
		_ev = 0.0
	else:
		var dg := 0.0 if is_nan(_prev_goal) else goal - _prev_goal
		if is_nan(_prev_goal) or group != _prev_group or absf(dg) > JUMP + GOAL_VEL_MAX * dt:
			# Jump: keep the bat where it is; the spring eases the new offset away.
			_e = h - goal
			goal_vel = 0.0
		else:
			goal_vel = dg / dt
		var st := spring_step(_e, _ev, tuning.auto_height_t90, dt)
		_e = st.x
		_ev = st.y
		var shown := spring_step(_e, _ev, tuning.auto_height_t90, tuning.auto_height_lead).x \
				if tuning.auto_height_lead > 0.0 else _e
		h = goal + shown
		v = goal_vel + _ev
	_prev_goal = goal
	_prev_group = group
	h = clampf(h, HitSurface.AUTO_Y_MIN, HitSurface.AUTO_Y_MAX)
	return HitSurface.auto_point(o, d, h)


static func _group(src: String) -> String:
	match src:
		"neutral", "passed":
			return "rest"
		"toss":
			return "toss"
	return "path"


## The bat centre for the current height (no update).
func point(o: Vector3, d: Vector3) -> Vector3:
	return HitSurface.auto_point(o, d, h)


## Exact step of a critically damped spring toward 0 reaching 90 % of a step in t90 seconds
## (same as BatController.spring_step). Returns Vector2(value, velocity).
static func spring_step(x: float, vel: float, t90: float, dt: float) -> Vector2:
	var w := 3.8897 / maxf(1e-3, t90)
	var c := vel + w * x
	var ex := exp(-w * dt)
	return Vector2((x + c * dt) * ex, (vel - w * c * dt) * ex)


func _goal(o: Vector3, d: Vector3, sim: BallSim, ctx: int) -> float:
	crossing = Vector3.INF
	if sim == null or ctx == NONE:
		source = "neutral"
		return neutral()
	if ctx == TOSS:
		source = "toss"
		if _toss_ticks < 0 or sim.ticks < _toss_ticks:
			_toss_y0 = sim.pos.y if sim.vel.y >= 0.0 else sim.pos.y - tuning.toss_height
			_toss_top = sim.pos.y + maxf(0.0, sim.vel.y) * sim.vel.y / (2.0 * BallSim.G * tuning.gravity_scale)
		_toss_ticks = sim.ticks
		var y := HitSurface.ray_height_at_z(o, d, sim.pos.z)
		return clampf(y, maxf(_toss_y0 - TOSS_BELOW, HitSurface.AUTO_Y_MIN), minf(_toss_top + 0.05, HitSurface.AUTO_Y_MAX))
	_toss_ticks = -1
	var g := _path_goal(o, d, sim, ctx)
	if is_nan(g):
		return neutral()
	return clampf(g, HitSurface.AUTO_Y_MIN, HitSurface.AUTO_Y_MAX)


## Goal height from the predicted path (NAN = none: neutral).
func _path_goal(o: Vector3, d: Vector3, sim: BallSim, ctx: int) -> float:
	_ensure_path(sim, ctx)
	var now_k := sim.ticks - _ticks0 - 1
	# From the ball's current point (pts[now_k] is the ball now), so a crossing just ahead of
	# the ball is still found in the frame it is reached.
	var a := maxi(_seg_a, maxi(now_k, 0))
	var bat_z := HitSurface.auto_point(o, d, h).z
	var was_path := _group(source) == "path"
	var prev := Vector3.ZERO
	var prev_g := 0.0
	var best := INF
	var best_y := NAN
	for k in range(a, _seg_b + 1):
		var p := _pts[k]
		var g := HitSurface.ray_height_at_z(o, d, p.z) - p.y
		if k > a and ((prev_g < 0.0 and g >= 0.0) or (prev_g > 0.0 and g <= 0.0)):
			var f := prev_g / (prev_g - g)
			var c := prev.lerp(p, f)
			if c.z < HitSurface.AUTO_Z_NEAR or c.z > HitSurface.AUTO_Z_FAR:
				var zc := clampf(c.z, HitSurface.AUTO_Z_NEAR, HitSurface.AUTO_Z_FAR)
				var yc := _path_y_at_z(zc, a)
				if not is_nan(yc):
					source = "clamped"
					crossing = Vector3(c.x, yc, zc)
					return yc
			source = "crossing"
			crossing = c
			return c.y
		if absf(g) < best:
			best = absf(g)
			best_y = p.y
		prev = p
		prev_g = g
	# No crossing ahead of the ball.
	if sim.pos.z > bat_z + 0.05:
		if sim.pos.z < bat_z + PASSED_HOLD and was_path and not is_nan(_prev_goal):
			# Just gone past: hold the height (returning to neutral slides the bat back along
			# the cursor ray, toward the player, and could catch the ball from behind).
			source = "held"
			return _prev_goal
		source = "passed"
		return NAN
	if is_nan(best_y):
		source = "passed"
		return NAN
	source = "nearest"
	return best_y


## Height of the remaining path where it first reaches depth z (NAN if it never does).
func _path_y_at_z(z: float, a: int) -> float:
	for k in range(maxi(a, 1), _seg_b + 1):
		var p0 := _pts[k - 1]
		var p1 := _pts[k]
		if (p0.z - z) * (p1.z - z) <= 0.0 and absf(p1.z - p0.z) > 1e-9:
			return lerpf(p0.y, p1.y, (z - p0.z) / (p1.z - p0.z))
	return NAN


## Keeps the cached prediction while the ball is still on it; else predicts again and finds
## the hittable stretch [_seg_a, _seg_b].
func _ensure_path(sim: BallSim, ctx: int) -> void:
	var kind := 0 if ctx == INCOMING_NO_BOUNCE else 1
	var k := sim.ticks - _ticks0 - 1
	if _ticks0 >= 0 and kind == _kind and k >= -1 and k < _pts.size():
		var at: Vector3 = _p0 if k == -1 else _pts[k]
		if at.distance_squared_to(sim.pos) < 1e-10:
			return
	predictions += 1
	_kind = kind
	_ticks0 = sim.ticks
	_p0 = sim.pos
	var pr := sim.predict(PREDICT_T)
	_pts = pr.points
	_times = pr.times
	_seg_a = 0
	_seg_b = _pts.size() - 1
	# Start: after the bounce on the player's half (unless it already bounced / no bounce wanted).
	var need_bounce := ctx == INCOMING
	var start_t := -INF
	var end_t := INF
	for e in pr.events:
		if e.type == "floor":
			end_t = minf(end_t, e.t)
			break
		if e.type == "table" and e.side == TS.SIDE_PLAYER:
			if need_bounce and start_t == -INF:
				start_t = e.t
			else:
				end_t = minf(end_t, e.t)
				break
		elif e.type == "table" and ctx == INCOMING_NO_BOUNCE:
			end_t = minf(end_t, e.t)
			break
	if need_bounce and start_t == -INF:
		_seg_b = -1 # never bounces on the player's half: nothing to hit
		return
	var found_a := false
	for i in _pts.size():
		if not found_a and _times[i] >= start_t:
			_seg_a = i
			found_a = true
		if _times[i] > end_t or _pts[i].z > HitSurface.AUTO_Z_FAR + 0.5 or _pts[i].y < HitSurface.AUTO_Y_MIN - 0.1:
			_seg_b = i - 1
			break
	if not found_a:
		_seg_b = -1
