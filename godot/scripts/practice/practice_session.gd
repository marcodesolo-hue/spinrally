extends RefCounted
## Ball-machine practice core (T003), free of nodes so the game scene and the headless bot test
## run the identical logic. Each frame, update(dt, bat_pos):
##   1. records the bat's path for this frame into the swipe tracker at the substep rate,
##   2. feeds a ball when due (every `interval` s, sooner after the previous ball dies),
##   3. steps the BallSim with the bat swept from its previous to its new position (swept
##      contact in BallSim); on contact the stroke model sets the outgoing ball,
##   4. classifies what happened and keeps the practice stats.
## Returns the frame's session events: {type: "feed", feed} | {type: "hit", shot} |
## {type: "result", result, streak} where result is "in", "net", "long", "wide", "own_half",
## "out" (returned ball missed) or "no_contact" (the player missed the ball).
## Preload it: const PracticeSession := preload("res://scripts/practice/practice_session.gd")

const TS := preload("res://scripts/sim/table_spec.gd")
const Tuning := preload("res://scripts/sim/tuning.gd")
const HitSurface := preload("res://scripts/player/hit_surface.gd")
const SwipeTracker := preload("res://scripts/player/swipe_tracker.gd")
const StrokeModel := preload("res://scripts/player/stroke_model.gd")
const BallMachine := preload("res://scripts/practice/ball_machine.gd")

var tuning: Tuning
var sim: BallSim
var machine: BallMachine
var stroke: StrokeModel
var swipe: SwipeTracker
## Real seconds since the session started.
var clock := 0.0
var interval := 1.6
## "idle" (no ball yet), "incoming", "returned" (return in flight), "dead".
var state := "idle"
var next_feed_at := 0.8
var last_feed_at := -INF
var feed_info := {}
var last_shot := {}
var last_result := ""
var streak := 0
var best := 0
var returns := 0
var feeds := 0
var results := {}
## True once the incoming ball has bounced on the player's half (a hit before is a volley).
var bounced := false
## Step-in (m toward the net) of the hitting surface: the body moves itself for short balls
## (PLAN 1). shift_goal is chosen per feed; surface_shift follows at STEP_SPEED.
var surface_shift := 0.0
var shift_goal := 0.0
const STEP_SPEED := 3.0
const MAX_SHIFT := 0.8
## Lowest comfortable contact height above the table for the step-in choice.
const MIN_CONTACT_H := 0.06

var _bat := Vector3.ZERO
## T014: last point recorded into the swipe tracker (the bat centre, or the auto-height mode's
## brush point: update(dt, bat_pos, swipe_pos)).
var _swipe_p := Vector3.ZERO
var _frame_t0 := 0.0
var _frame_dt := 0.0
var _pending_hit := {}


func _init(p_tuning: Tuning = null, drill: String = "mixed", seed_value: int = 1,
		p_sim: BallSim = null) -> void:
	tuning = p_tuning if p_tuning != null else Tuning.new()
	sim = p_sim if p_sim != null else BallSim.new(tuning)
	machine = BallMachine.new(tuning, drill, seed_value)
	stroke = StrokeModel.new(tuning)
	swipe = SwipeTracker.new()
	apply_tuning()
	sim.on_paddle_contact = _on_contact
	reset_bat(HitSurface.CENTRE)


## Copies the contact dials into the sim (call after changing tuning).
func apply_tuning() -> void:
	sim.paddle_radius = tuning.bat_radius + TS.BALL_R + tuning.bat_assist_radius
	sim.paddle_half_depth = tuning.bat_contact_depth
	sim.paddle_normal = HitSurface.normal()


## Puts the bat at p with no swept path (start, or after the cursor was released).
func reset_bat(p: Vector3, swipe_p: Vector3 = Vector3.INF) -> void:
	_bat = p
	_swipe_p = p if swipe_p == Vector3.INF else swipe_p
	sim.paddle_teleport(p)
	swipe.clear()


func bat_position() -> Vector3:
	return _bat


## Current swipe (fit over the last window) for presentation (bat face tilt, trail).
func current_swipe() -> Dictionary:
	return swipe.fit(clock, tuning.swipe_window, HitSurface.normal())


## swipe_pos (T014): the point the swipe tracker records (auto height mode: the cursor's brush
## point, HitSurface.brush_point); default = bat_pos.
func update(dt: float, bat_pos: Vector3, swipe_pos: Vector3 = Vector3.INF) -> Array:
	var out: Array = []
	var n := maxi(1, int(round(dt * tuning.speed_scale / BallSim.SUBSTEP)))
	var sp := bat_pos if swipe_pos == Vector3.INF else swipe_pos
	swipe.add_segment(clock, _swipe_p, clock + dt, sp, n)
	_swipe_p = sp
	_frame_t0 = clock
	_frame_dt = dt
	clock += dt
	_bat = bat_pos
	_maybe_feed(out)
	sim.paddle_target(bat_pos)
	var evs := sim.step(dt)
	for e in evs:
		_on_sim_event(e, out)
	_check_dead(out)
	surface_shift = move_toward(surface_shift, shift_goal, STEP_SPEED * dt)
	return out


## Smallest step-in (0, 0.1, ... MAX_SHIFT) at which the predicted ball crosses the surface
## after its bounce, before a second bounce, at a reachable height. 0 when none works.
func choose_shift() -> float:
	var pr := sim.predict(2.0)
	var k := 0.0
	while k <= MAX_SHIFT + 1e-6:
		var c := HitSurface.find_crossing(pr.points, pr.times, pr.events, 0.0, true, k)
		if c.get("ok", false) and c.pos.y >= TS.TOP_Y + MIN_CONTACT_H:
			return k
		k += 0.1
	return 0.0


func _maybe_feed(out: Array) -> void:
	if clock < next_feed_at:
		return
	# A return still in flight holds the next feed (at most 1.5 s).
	if state == "returned" and clock < next_feed_at + 1.5:
		return
	if state == "returned":
		_result("out", out)
	elif state == "incoming":
		_result("no_contact", out)
	feed_info = machine.feed(sim)
	feeds += 1
	sim.paddle_armed = true
	bounced = false
	shift_goal = choose_shift()
	state = "incoming"
	last_feed_at = clock
	next_feed_at = clock + interval
	out.append({"type": "feed", "feed": feed_info})


func _on_contact(s: BallSim, contact: Dictionary) -> void:
	var tc := _frame_t0 + float(contact.frame_frac) * _frame_dt
	var sw := swipe.fit(tc, tuning.swipe_window, HitSurface.normal())
	var shot: Dictionary = stroke.compute(contact, sw)
	shot["swipe"] = sw
	shot["contact"] = contact
	shot["volley"] = not bounced
	s.vel = shot.vel
	s.spin = shot.spin
	_pending_hit = shot


func _on_sim_event(e: Dictionary, out: Array) -> void:
	match state:
		"incoming":
			if e.type == "paddle":
				last_shot = _pending_hit
				_pending_hit = {}
				state = "returned"
				out.append({"type": "hit", "shot": last_shot})
			elif e.type == "table" and e.side == TS.SIDE_PLAYER:
				if bounced:
					_result("no_contact", out) # second bounce on the player's half
				bounced = true
			elif e.type == "floor":
				_result("no_contact", out)
		"returned":
			if e.type == "table":
				_result("in" if e.side == TS.SIDE_OPPONENT else "own_half", out)
			elif e.type == "net" and e.part == "body":
				_result("net", out)
			elif e.type == "floor":
				if absf(e.pos.x) > TS.HALF_W:
					_result("wide", out)
				elif e.pos.z < -TS.HALF_L:
					_result("long", out)
				else:
					_result("out", out)


## The incoming ball flew past the player without touching anything.
func _check_dead(out: Array) -> void:
	if state == "incoming" and sim.pos.z > TS.HALF_L + 1.2:
		_result("no_contact", out)


func _result(r: String, out: Array) -> void:
	last_result = r
	results[r] = int(results.get(r, 0)) + 1
	if r == "in":
		streak += 1
		returns += 1
		best = maxi(best, streak)
	else:
		streak = 0
	sim.paddle_armed = false
	state = "dead"
	# The next ball comes sooner when this one died early.
	next_feed_at = minf(next_feed_at, clock + 0.6) if r != "in" else next_feed_at
	out.append({"type": "result", "result": r, "streak": streak})


## Where the current ball will cross the hitting surface after bouncing on the player's half:
## {ok, pos, t (session clock), sim_t}, on the surface stepped in by shift_goal. Used by the bot test and debug overlays.
func predict_crossing(max_t: float = 2.0) -> Dictionary:
	var pr := sim.predict(max_t)
	var c := HitSurface.find_crossing(pr.points, pr.times, pr.events, 0.1, true, shift_goal)
	if not c.get("ok", false):
		return {"ok": false}
	var now := sim.get_time()
	c["sim_t"] = c.t
	c["t"] = clock + (float(c.t) - now) / tuning.speed_scale
	return c
