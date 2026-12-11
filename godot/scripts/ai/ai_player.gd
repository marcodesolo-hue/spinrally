extends RefCounted
## Computer opponent (T005). Plays from one end of the table (side 1 = far, -Z, the normal
## opponent; side 0 = near, mirrored, for AI-vs-AI tests and the demo) with the same physics as
## the player: it reads the ball (BallSim.predict on a noisy copy of the ball's state), picks an
## interception point after the bounce on its half (on the rise / top / dropping by style),
## moves its floating bat there under speed and acceleration limits, chooses a target and shot
## type, solves the launch with ShotSolver.solve (the same solver the player's stroke model uses)
## and swings through the ball. The match code arms BallSim's swept bat with bat_pos every frame
## and calls strike() from the contact callback, so the contact itself is the same swept
## contact as the player's.
##
## Errors are honest noise, never scripted coin flips on the outcome:
##   - perception: the read velocity/spin carry noise (profile.perceive_*), so the bat goes to
##     a slightly wrong place (miss or off-centre contact) and the shot is solved for a misread
##     incoming spin (carried through the contact: the ball lands off target);
##   - reach: the bat travels at most move_speed with move_accel; a ball it cannot reach in
##     time is swung at from wherever the bat got to;
##   - execution: aim (yaw) and pitch (vertical launch speed) noise scaled by the incoming
##     ball's speed and spin, plus off-centre loss like the player's stroke model;
##   - a small documented unforced-error rate (profile.unforced_error) that widens one stroke's
##     execution noise four times.
## No floating bat ever gets a body or arm (AGENTS.md rule 11): the view is opponent_bat_view.gd.
## Preload it: const AiPlayer := preload("res://scripts/ai/ai_player.gd")

const TS := preload("res://scripts/sim/table_spec.gd")
const Tuning := preload("res://scripts/sim/tuning.gd")
const ShotSolver := preload("res://scripts/player/shot_solver.gd")
const AiProfile := preload("res://scripts/ai/ai_profile.gd")

## Lean of the bat's contact slab from vertical (same as the player's hitting surface).
const LEAN_DEG := 38.0
## Serve: the face is held nearly upright (lean 12 deg) so the falling toss meets it face-on.
const SERVE_LEAN_DEG := 12.0
## Reach: the bat centre stays at least this far from the net on its own half, at most this far
## behind the end line, within |x| <= REACH_X and below REACH_TOP above the table.
const REACH_NET := 0.4
const REACH_BACK := 1.6
const REACH_X := 1.5
const REACH_TOP := 1.1
## Lowest contact over the table / behind the end line (m above the table top).
const MIN_H_OVER := 0.04
const MIN_H_BEHIND := -0.25
## Swing: slow pull-back before the swing proper (s), recovery after the follow-through (s).
const BACKSWING_PREP := 0.22
## Cross-body share of the swing direction (relative to the forward component).
const SWING_ACROSS := 0.55
const RECOVER_T := 0.3
## Serve: hold point above the table behind the own end, toss height (m).
const SERVE_BEHIND := 0.12
const SERVE_HOLD_H := 0.30
const SERVE_CONTACT_H := 0.2
const TOSS_VY := 2.3

## Serve kinds: topspin range (rad/s, - = backspin), sidespin range (sign drawn at random),
## first-bounce depth on the own half (m from the net; from a contact 0.2 m above the table
## only first bounces 1.0-1.25 m from the net clear it and land short, measured in T005), second-bounce target |x| range and depth
## on the receiver's half (m from the net). `wide`: target x drawn in the band, side at random.
const SERVES := {
	"short_back": {"top": Vector2(-130, -70), "side": Vector2(0, 25), "first": Vector2(1.1, 1.25), "x": Vector2(0.0, 0.35), "depth": Vector2(0.42, 0.62)},
	"short_top": {"top": Vector2(30, 70), "side": Vector2(0, 25), "first": Vector2(1.1, 1.25), "x": Vector2(0.0, 0.35), "depth": Vector2(0.45, 0.65)},
	"long_top": {"top": Vector2(60, 120), "side": Vector2(0, 25), "first": Vector2(1.0, 1.2), "x": Vector2(0.0, 0.5), "depth": Vector2(0.95, 1.2)},
	"side": {"top": Vector2(0, 40), "side": Vector2(60, 110), "first": Vector2(1.05, 1.25), "x": Vector2(0.0, 0.55), "depth": Vector2(0.7, 1.05)},
	"fast_wide": {"top": Vector2(40, 90), "side": Vector2(0, 30), "first": Vector2(1.0, 1.2), "x": Vector2(0.42, 0.58), "depth": Vector2(0.9, 1.15)},
}

var profile: AiProfile
var tuning: Tuning
var rng := RandomNumberGenerator.new()
## 1 = far end (-Z), 0 = near end (+Z).
var side := TS.SIDE_OPPONENT
## +1 when this player hits toward +Z (side 1), -1 for side 0.
var fwd := 1.0

## Bat travel anchor (the "body" moving the bat) and its velocity; the swing is added on top.
var anchor := Vector3.ZERO
var anchor_vel := Vector3.ZERO
## Bat centre now (anchor + swing offset), the swing offset (it follows swing_offset() at no
## more than swing_speed_max, so a late plan gives a cramped swing, never a teleport) and its
## velocity.
var bat_pos := Vector3.ZERO
var swing_off := Vector3.ZERO
var swing_vel := Vector3.ZERO
var clock := 0.0

## The current plan (empty when none):
##   {kind, tc (clock time of contact), p (planned contact point), vel_out, spin_intent,
##    w_read (perceived incoming spin at contact), dir (swing direction), amp, half (s),
##    reachable, serve, target}
var plan := {}
## Clock time at which to read the ball (after the opponent's contact + reaction), -1 = none.
var read_at := -1.0
## What this player is doing about the ball in play: "idle", "waiting" (reaction delay),
## "left:<why>" (read the ball as not playable), "planned", "unreachable" (planned, but the bat
## cannot get there in time), "struck".
var status := "idle"
## Last stroke result for presentation and stats: {kind, speed_h, top, contact, ...}.
var last_stroke := {}

## ---- stats (tests) ----
var decisions := 0
var decision_ms_total := 0.0
var decision_ms_worst := 0.0
## Per kind ("read", "reread", "serve"): [count, total ms, worst ms].
var decision_stats := {}
var max_anchor_speed := 0.0
var max_anchor_accel := 0.0
var max_swing_speed := 0.0
var near_half_contacts := 0
## T010: serves deliberately fumbled (profile.serve_fault).
var serve_faults := 0
var strokes: Array = [] ## one dict per stroke: {kind, speed_h, top, behind, serve}
var keep_stroke_log := true
## T012: when valid, reads are handed to this callable instead of running inline:
## decide_hook.call(kind: "read" | "left" | "reread", sim: BallSim). The live match uses it to
## run the read on a worker thread (scripts/match/ai_opponent.gd) and apply the result a frame
## later; the outcome is the same as the inline read (same RNG draws, same perceived ball).
var decide_hook: Callable


func _init(p_profile: AiProfile, p_tuning: Tuning = null, p_side: int = TS.SIDE_OPPONENT,
		seed_value: int = 1) -> void:
	profile = p_profile
	tuning = p_tuning if p_tuning != null else Tuning.new()
	side = p_side
	fwd = 1.0 if side == TS.SIDE_OPPONENT else -1.0
	rng.seed = seed_value
	reset()


## Ready position: preferred_depth behind the own end line, ready_height above the table.
func home() -> Vector3:
	return Vector3(0.0, TS.TOP_Y + profile.ready_height, -fwd * (TS.HALF_L + profile.preferred_depth))


## Unit normal of this player's contact slab (leaning toward the net, facing its own end;
## nearly upright for the serve).
func normal() -> Vector3:
	var l := deg_to_rad(SERVE_LEAN_DEG if plan.get("serve", false) else LEAN_DEG)
	return Vector3(0.0, sin(l), -fwd * cos(l))


## Back to the ready position at rest, no plan (between points).
func reset() -> void:
	anchor = home()
	anchor_vel = Vector3.ZERO
	bat_pos = anchor
	swing_off = Vector3.ZERO
	swing_vel = Vector3.ZERO
	plan = {}
	read_at = -1.0
	status = "idle"


# ---------------------------------------------------------------- per frame

## Advances the bat to clock time t_end (dt after the previous call) and returns the bat
## centre there (feed it to BallSim.paddle_target while this player is armed). Reads the ball
## from sim when the reaction delay has run out.
func update(t_end: float, dt: float, sim: BallSim) -> Vector3:
	if read_at >= 0.0 and clock >= read_at - 1e-9:
		read_at = -1.0
		if decide_hook.is_valid():
			decide_hook.call("read", sim)
		else:
			_timed(func() -> void: _decide(sim), "read")
	clock = t_end
	# Plan finished (swing done): forget it, drift home.
	if not plan.is_empty() and t_end > float(plan.tc) + float(plan.half) + RECOVER_T:
		plan = {}
	var goal := home() if (plan.is_empty() or status == "struck") else Vector3(plan.bat_p)
	_move_anchor(goal, dt)
	if dt > 0.0:
		var want := swing_offset(t_end) - swing_off
		var lim := profile.swing_speed_max * dt
		if want.length() > lim:
			want = want.normalized() * lim
		swing_off += want
		swing_vel = want / dt
		max_swing_speed = maxf(max_swing_speed, swing_vel.length())
	bat_pos = anchor + swing_off
	return bat_pos


## Called when the opponent has just struck the ball (rally shot) at clock time t.
func on_opponent_hit(t: float) -> void:
	plan = {}
	read_at = t + profile.reaction_time
	status = "waiting"


## Called when the ball bounces on this player's half. A player that had read the ball as not
## playable (status "left:...") sees it bounce in after all and reads it again from scratch;
## levels with reread_on_bounce re-read a planned ball and correct the contact point (the shot
## already chosen is kept).
func on_bounce(sim: BallSim, t: float) -> void:
	clock = t
	if status.begins_with("left"):
		if decide_hook.is_valid():
			decide_hook.call("left", sim)
		else:
			_timed(func() -> void: _decide(sim, true), "read")
		return
	if plan.is_empty() or plan.get("serve", false) or not profile.reread_on_bounce:
		return
	if decide_hook.is_valid():
		decide_hook.call("reread", sim)
	else:
		_timed(func() -> void: _reread(sim), "reread")


## Swing offset (bat centre relative to the anchor) at clock time t:
##   pull-back to -amp along dir over BACKSWING_PREP, swing -amp -> +amp as -amp cos(pi u) over
##   2 * half centred on the contact (peak speed pi amp / (2 half) at the contact), recovery.
func swing_offset(t: float) -> Vector3:
	if plan.is_empty():
		return Vector3.ZERO
	var tau := t - float(plan.tc)
	var amp: float = plan.amp
	var half: float = plan.half
	var dir: Vector3 = plan.dir
	var s := 0.0
	if tau < -half - BACKSWING_PREP:
		s = 0.0
	elif tau < -half:
		var u := (tau + half + BACKSWING_PREP) / BACKSWING_PREP
		s = -amp * u * u * (3.0 - 2.0 * u)
	elif tau <= half:
		s = -amp * cos(PI * (tau + half) / (2.0 * half))
	else:
		var u := clampf((tau - half) / RECOVER_T, 0.0, 1.0)
		s = amp * (1.0 - u * u * (3.0 - 2.0 * u))
	return dir * s


## Swing phase for the view: {name: "ready"|"track"|"backswing"|"swing"|"follow", u: 0..1,
## tau: s from the contact}.
func swing_phase(t: float = -1.0) -> Dictionary:
	if t < 0.0:
		t = clock
	if plan.is_empty():
		return {"name": "ready", "u": 0.0, "tau": 0.0}
	var tau := t - float(plan.tc)
	var half: float = plan.half
	if tau < -half - BACKSWING_PREP:
		return {"name": "track", "u": 0.0, "tau": tau}
	if tau < -half:
		return {"name": "backswing", "u": (tau + half + BACKSWING_PREP) / BACKSWING_PREP, "tau": tau}
	if tau <= 0.0:
		return {"name": "swing", "u": (tau + half) / half, "tau": tau}
	return {"name": "follow", "u": clampf(tau / (half + RECOVER_T), 0.0, 1.0), "tau": tau}


func _move_anchor(goal: Vector3, dt: float) -> void:
	if dt <= 0.0:
		return
	var a := profile.move_accel
	var vmax := profile.move_speed
	var to := goal - anchor
	var d := to.length()
	var v_des := Vector3.ZERO
	if d > 1e-4:
		# Braking speed for the remaining distance (one frame of margin against overshoot).
		var vb := sqrt(maxf(0.0, 2.0 * a * maxf(0.0, d - a * dt * dt)))
		v_des = to / d * minf(vmax, vb)
	var dv := v_des - anchor_vel
	var dvl := dv.length()
	if dvl > a * dt:
		dv *= a * dt / dvl
	anchor_vel += dv
	if anchor_vel.length() > vmax:
		anchor_vel = anchor_vel.normalized() * vmax
	var step := anchor_vel * dt
	if step.length() >= d and d < 0.01:
		anchor = goal
		anchor_vel = Vector3.ZERO
	else:
		anchor += step
	max_anchor_speed = maxf(max_anchor_speed, anchor_vel.length())
	max_anchor_accel = maxf(max_anchor_accel, dv.length() / dt)


func _timed(f: Callable, kind: String) -> void:
	var t0 := Time.get_ticks_usec()
	f.call()
	_record((Time.get_ticks_usec() - t0) / 1000.0, kind)


func _record(ms: float, kind: String) -> void:
	decisions += 1
	decision_ms_total += ms
	decision_ms_worst = maxf(decision_ms_worst, ms)
	var st: Array = decision_stats.get(kind, [0, 0.0, 0.0])
	st[0] += 1
	st[1] += ms
	st[2] = maxf(st[2], ms)
	decision_stats[kind] = st


# ---------------------------------------------------------------- reading and planning

## Time for the anchor to travel distance d from rest (bang-bang with the speed limit).
func travel_time(d: float) -> float:
	var a := profile.move_accel
	var v := profile.move_speed
	if d < v * v / a:
		return 2.0 * sqrt(d / a)
	return d / v + v / a


## A noisy copy of the ball as this player perceives it.
func _perceive(sim: BallSim) -> BallSim:
	var c := BallSim.new(tuning)
	var sp := sim.vel.length()
	var sv := profile.perceive_vel_sigma * sp
	var v := sim.vel + Vector3(rng.randfn(0.0, sv), rng.randfn(0.0, sv), rng.randfn(0.0, sv))
	var w := sim.spin * (1.0 + rng.randfn(0.0, profile.perceive_spin_sigma))
	c.launch(sim.pos, v, w)
	return c


## Candidate contact points of a perceived ball after its first bounce on this half
## (bounced = true: that bounce has just happened). Returns {ok, cands: [{i, t, p}], t_b,
## t_apex, t_end, points, times} (times relative to now).
func _candidates(c: BallSim, bounced: bool = false) -> Dictionary:
	var pr := c.predict(2.5)
	var pts: PackedVector3Array = pr.points
	var times: PackedFloat64Array = pr.times
	var t_b := 0.0 if bounced else INF
	var t_dead := INF
	for e in pr.events:
		if e.type == "table":
			if t_b == INF:
				if e.side != side:
					return {"ok": false, "why": "bounces_on_their_half"}
				t_b = e.t
			else:
				t_dead = minf(t_dead, e.t)
				break
		elif e.type == "net" and e.part == "body" and t_b == INF:
			return {"ok": false, "why": "net"}
		elif e.type == "floor" or e.type == "table_side":
			if t_b == INF:
				return {"ok": false, "why": "out"}
			t_dead = minf(t_dead, e.t)
			break
	if t_b == INF:
		return {"ok": false, "why": "no_bounce"}
	var cands: Array = []
	var t_apex := -1.0
	var t0 := times[0] - BallSim.SUBSTEP if times.size() > 0 else 0.0
	for i in range(1, pts.size()):
		var t := times[i]
		if t <= t_b + 0.012:
			continue
		if t >= t_dead:
			break
		var q := pts[i]
		if t_apex < 0.0 and q.y <= pts[i - 1].y:
			t_apex = t - t0
		if not _reachable_point(q):
			continue
		cands.append({"i": i, "t": t - t0, "p": q})
	if cands.is_empty():
		return {"ok": false, "why": "no_reachable_point"}
	if t_apex < 0.0:
		t_apex = cands[-1].t
	return {"ok": true, "cands": cands, "t_b": t_b - t0, "t_apex": t_apex,
			"t_end": float(cands[-1].t), "points": pts, "times": times}


func _reachable_point(q: Vector3) -> bool:
	var dz := q.z * fwd # < 0 on this player's half
	if dz > -REACH_NET or dz < -(TS.HALF_L + REACH_BACK):
		return false
	if absf(q.x) > REACH_X or q.y > TS.TOP_Y + REACH_TOP:
		return false
	var over := absf(q.z) <= TS.HALF_L + 0.05 and absf(q.x) <= TS.HALF_W + 0.05
	var h := q.y - TS.TOP_Y
	return h >= (MIN_H_OVER if over else MIN_H_BEHIND)


## Picks the candidate closest to the preferred moment that the bat can reach in time.
## t_want < 0: use the style's timing. Returns the candidate (with reachable flag).
func _choose_point(info: Dictionary, t_want: float = -1.0) -> Dictionary:
	var t_pref := t_want
	if t_pref < 0.0:
		var tim := profile.timing
		if tim <= 0.5:
			t_pref = lerpf(info.t_b, info.t_apex, tim / 0.5)
		else:
			t_pref = lerpf(info.t_apex, info.t_end, (tim - 0.5) / 0.5)
	var best := {}
	var best_cost := INF
	for k in range(0, info.cands.size(), 2):
		var cd: Dictionary = info.cands[k]
		var need := travel_time(anchor.distance_to(cd.p)) + profile.set_time
		var late := need - float(cd.t)
		var cost := absf(float(cd.t) - t_pref)
		if late > 0.0:
			cost += 10.0 + late
		if cost < best_cost:
			best_cost = cost
			best = cd.duplicate()
			best["reachable"] = late <= 0.0
	return best


## Ball state (pos, vel, spin) of a perceived ball after n substeps.
static func _state_after(c: BallSim, n: int) -> Dictionary:
	var s := c.duplicate_sim()
	var evs: Array = []
	for k in n:
		s._substep(evs)
	return {"pos": s.pos, "vel": s.vel, "spin": s.spin}


## Where the bat centre must be at the contact so that the ball, travelling at v_ball relative
## to the bat swinging at swing_v, meets the contact slab's face with its centre at p: the swept
## contact registers when the ball enters the slab (half-depth bat_contact_depth along the
## normal), so the centre sits that far further along the ball's relative path.
func _aim_bat(p: Vector3, v_ball: Vector3, swing_v: Vector3) -> Vector3:
	var u := v_ball - swing_v
	if u.length() < 1e-3:
		return p
	u = u.normalized()
	var un := absf(u.dot(normal()))
	if un < 0.25:
		un = 0.25
	return p + u * (tuning.bat_contact_depth / un)


func _decide(sim: BallSim, bounced: bool = false) -> void:
	plan = {}
	var c := _perceive(sim)
	var info := _candidates(c, bounced)
	if not info.ok:
		status = "left:" + str(info.get("why", ""))
		return
	var cd := _choose_point(info)
	var st := _state_after(c, int(cd.i))
	var shot := _choose_shot(st)
	plan = shot
	plan["tc"] = clock + float(cd.t)
	plan["p"] = Vector3(cd.p)
	plan["v_in"] = st.vel
	plan["bat_p"] = _aim_bat(cd.p, st.vel, Vector3(plan.dir) * float(plan.swing_speed))
	plan["reachable"] = cd.reachable
	plan["serve"] = false
	plan["w_read"] = st.spin
	status = "planned" if cd.reachable else "unreachable"


func _reread(sim: BallSim) -> void:
	var c := _perceive(sim)
	var info := _candidates(c, true)
	if not info.ok:
		return
	var cd := _choose_point(info, float(plan.tc) - clock)
	var st := _state_after(c, int(cd.i))
	plan["tc"] = clock + float(cd.t)
	plan["p"] = Vector3(cd.p)
	plan["bat_p"] = _aim_bat(cd.p, st.vel, Vector3(plan.dir) * float(plan.swing_speed))
	plan["reachable"] = cd.reachable
	status = "planned" if cd.reachable else "unreachable"


## Chooses the stroke for a perceived contact state and solves it (ShotSolver.solve, same as
## the player's stroke model). Falls back to safer strokes (slower, more topspin, deeper, then a
## high ball) when the chosen one cannot land in from this contact.
func _choose_shot(st: Dictionary) -> Dictionary:
	var p: Vector3 = st.pos
	var v_in: Vector3 = st.vel
	var w_in: Vector3 = st.spin
	var h := p.y - TS.TOP_Y
	var d_in := Vector3(v_in.x, 0.0, v_in.z).normalized()
	var top_in := w_in.dot(Vector3.UP.cross(d_in)) # incoming topspin (+) / backspin (-)
	var pr := profile
	var kind := "drive"
	var vh := rng.randf_range(pr.pace_min, pr.pace_max)
	var top := rng.randf_range(pr.topspin_min, pr.topspin_max)
	var depth := rng.randf_range(pr.depth_min, pr.depth_max)
	var tx := rng.randf_range(-pr.target_width, pr.target_width)
	var r_smash := rng.randf()
	var r_chop := rng.randf()
	var r_push := rng.randf()
	if h >= 0.28 and r_smash < pr.aggression:
		kind = "smash"
		vh = pr.pace_max * 1.3
		top = rng.randf_range(30.0, 70.0)
		depth = maxf(depth, 0.95)
	elif r_chop < pr.chop_chance or (h < 0.2 and (top_in < -40.0 or h < 0.1) and r_push < pr.push_chance):
		kind = "chop" if absf(p.z) > TS.HALF_L + 0.3 else "push"
		vh = rng.randf_range(4.5, 6.5) if kind == "push" else rng.randf_range(5.5, 8.0)
		vh = minf(vh, pr.pace_max)
		top = -rng.randf_range(pr.backspin_min, pr.backspin_max)
	elif h < 0.1:
		vh *= 0.85
		top += 30.0
	var side_spin := 0.0
	if rng.randf() < pr.sidespin_chance:
		side_spin = rng.randf_range(-pr.sidespin_max, pr.sidespin_max)
	var target := Vector2(tx, fwd * depth)
	# Strokes to try, best first: the chosen one, then slower with more topspin, then a safe
	# deep ball, then a high ball. The first that lands in with the wanted net clearance wins;
	# if none has the clearance, the one that lands in with the most.
	var tries := [[vh, top, target], [vh * 0.88, top + 30.0, target], [vh * 0.76, maxf(top, 0.0) + 50.0, target],
			[vh * 0.65, maxf(top, 0.0) + 70.0, Vector2(tx * 0.7, fwd * 0.95)], [4.5, 70.0, Vector2(0.0, fwd * 0.9)]]
	var res := {}
	var best := {}
	for k in tries.size():
		var tr: Array = tries[k]
		var tg: Vector2 = tr[2]
		var intent := _spin_intent(p, tg, float(tr[1]), side_spin)
		var w_as := intent + w_in * tuning.spin_carry
		var s := ShotSolver.solve(tuning, p, tg, float(tr[0]), w_as)
		var clear := net_clearance(tuning, p, s.vel, w_as) if s.ok else -1.0
		res = {"kind": kind if k == 0 else ("lob" if k == tries.size() - 1 else kind), "vel_out": s.vel,
				"spin_intent": intent, "target": tg, "vh": float(tr[0]), "top": float(tr[1]),
				"ok": s.ok, "fallback": k, "clearance": clear}
		if s.ok and (best.is_empty() or clear > float(best.clearance)):
			best = res
		if s.ok and clear >= pr.net_margin:
			break
	if not best.is_empty():
		res = best if float(res.clearance) < pr.net_margin else res
	res.merge(_swing_for(res.kind, float(res.vh), float(res.top), _is_forehand(p)))
	return res


## Height (m) by which a ball launched from p clears the net tape (negative: below it), from a
## short substep loop to the net plane. 1.0 when it never reaches the net within 1 s.
static func net_clearance(p_tuning: Tuning, p: Vector3, v: Vector3, w: Vector3) -> float:
	var sim := BallSim.new(p_tuning)
	sim.launch(p, v, w)
	var evs: Array = []
	var z0 := p.z
	for i in 240:
		var prev := sim.pos
		sim._substep(evs)
		if signf(sim.pos.z) != signf(z0) and absf(z0) > 1e-6:
			var f := prev.z / (prev.z - sim.pos.z) if absf(prev.z - sim.pos.z) > 1e-9 else 0.0
			return lerpf(prev.y, sim.pos.y, f) - TS.NET_TOP_Y
		if not evs.is_empty():
			return -1.0 if evs[0].type != "net" else -0.01
	return 1.0


## Re-aims the launch pitch (vertical speed) of v from the actual contact point p so the first
## bounce lands at the planned depth (bisection on vy over +-0.8 m/s, 7 lean sims). Returns v
## unchanged if the bracket does not contain the planned depth.
func _repitch(p: Vector3, v: Vector3, w: Vector3, target_z: float) -> Vector3:
	var want := (target_z - p.z) * fwd
	var lo := v.y - 0.8
	var hi := v.y + 0.8
	var plo: float = ShotSolver.first_contact(tuning, p, Vector3(v.x, lo, v.z), w, fwd).progress
	var phi: float = ShotSolver.first_contact(tuning, p, Vector3(v.x, hi, v.z), w, fwd).progress
	if not (plo < want and phi >= want):
		return v
	for k in 7:
		var m := 0.5 * (lo + hi)
		var pm: float = ShotSolver.first_contact(tuning, p, Vector3(v.x, m, v.z), w, fwd).progress
		if pm < want:
			lo = m
		else:
			hi = m
	return Vector3(v.x, 0.5 * (lo + hi), v.z)


## Intended outgoing spin for a ball launched from p toward target (top + side), as in the
## stroke model: topspin about the travel direction, sidespin about +Y.
func _spin_intent(p: Vector3, target: Vector2, top: float, side_spin: float) -> Vector3:
	var hd := Vector2(target.x - p.x, target.y - p.z).normalized()
	var d3 := Vector3(hd.x, 0.0, hd.y)
	return Vector3.UP.cross(d3) * top + Vector3(0.0, side_spin, 0.0)


## Swing shape for a stroke: direction (toward the opponent, rising for topspin, falling for
## backspin, and across the body: a forehand sweeps toward this player's left, a backhand
## toward its right, which is what makes the stroke readable from the other end), amplitude and
## half-duration from the peak bat speed (<= swing_speed_max).
func _swing_for(kind: String, vh: float, top: float, forehand: bool = true) -> Dictionary:
	var up := clampf(top / 250.0, -0.6, 0.6)
	var amp := 0.24
	if kind == "smash":
		amp = 0.32
		up = 0.1
	elif kind == "push" or kind == "chop":
		amp = 0.18 if kind == "push" else 0.26
	var speed := clampf(vh * 0.4, 1.5, profile.swing_speed_max)
	# This player's left is +X when it faces +Z (far end), -X at the near end.
	var across := SWING_ACROSS * (1.0 if forehand else -1.0) * fwd
	var dir := Vector3(across, up, fwd).normalized()
	return {"dir": dir, "amp": amp, "half": PI * amp / (2.0 * speed), "swing_speed": speed,
			"forehand": forehand}


## Forehand when the ball is taken on this player's right of its bat's current travel anchor
## (right = -X at the far end, +X at the near end), with a 10 cm bias toward the forehand.
func _is_forehand(p: Vector3) -> bool:
	return (p.x - anchor.x) * -fwd > -0.1


# ---------------------------------------------------------------- contact

## The contact callback (from BallSim.on_paddle_contact via the match): sets the outgoing ball.
## contact = {pos, vel, spin, offset, ...}.
func strike(s: BallSim, contact: Dictionary) -> void:
	var t_strike := Time.get_ticks_usec()
	var p: Vector3 = contact.pos
	status = "struck"
	if p.z * fwd > 0.0:
		near_half_contacts += 1
	if plan.is_empty():
		# Not planned (should not happen when armed): a dead block back.
		s.vel = Vector3(0.0, 1.5, fwd * 4.0)
		s.spin = Vector3.ZERO
		last_stroke = {"kind": "frame", "serve": false}
		return
	var is_serve: bool = plan.get("serve", false)
	var w_in: Vector3 = contact.spin
	var v_in: Vector3 = contact.vel
	var diff := 1.0 if is_serve else profile.difficulty(v_in.length(), w_in.length())
	var loose := 4.0 if (not is_serve and rng.randf() < profile.unforced_error) else 1.0
	# T010: a fumbled serve (profile.serve_fault; the rng is only drawn when the chance is set,
	# so profiles without it keep their exact random sequence).
	var fumble := is_serve and profile.serve_fault > 0.0 and rng.randf() < profile.serve_fault
	var aim_s := (profile.serve_aim_sigma if is_serve else profile.aim_sigma) * diff * loose
	var pitch_s := (profile.serve_pitch_sigma if is_serve else profile.pitch_sigma) * diff * loose
	# Off-centre contact (same law as the player's stroke model): power and accuracy loss.
	var rc := tuning.bat_radius + TS.BALL_R + tuning.bat_assist_radius
	var off: float = contact.get("offset", 0.0)
	var q := 1.0 - pow(clampf((off - 0.03) / maxf(0.01, rc - 0.03), 0.0, 1.0), 2.0)
	var v: Vector3 = plan.vel_out
	var tg: Vector2 = plan.target
	# Adjust the prepared stroke to where the ball really is (skill: contact_adjust).
	var adj := 1.0 if is_serve else profile.contact_adjust
	if adj > 0.0 and p.distance_to(plan.p) > 0.005:
		var w_as: Vector3 = plan.spin_intent + Vector3(plan.w_read) * tuning.spin_carry
		var vc: Vector3
		if is_serve:
			vc = v
		else:
			vc = _repitch(p, v, w_as, tg.y)
		v = v.lerp(vc, adj)
	var dist := maxf(0.5, Vector2(tg.x - p.x, tg.y - p.z).length())
	var yaw := rng.randfn(0.0, aim_s) / dist + (1.0 - q) * tuning.offcentre_error * rng.randfn(0.0, 1.0) / dist
	v = v.rotated(Vector3.UP, yaw)
	var dvy := rng.randfn(0.0, pitch_s) + (1.0 - q) * rng.randfn(0.0, 0.25)
	v.y += dvy
	var hv := Vector2(v.x, v.z) * (0.85 + 0.15 * q)
	v = Vector3(hv.x, v.y, hv.y)
	if fumble:
		# Mis-hit, far too soft: it bounces on its own half and dies before / in the net.
		serve_faults += 1
		v = Vector3(v.x * 0.3, minf(v.y, 0.0) - 0.8, v.z * 0.3)
	var spin: Vector3 = plan.spin_intent + w_in * tuning.spin_carry
	s.vel = v
	s.spin = spin
	var d3 := Vector3(v.x, 0.0, v.z).normalized()
	last_stroke = {"kind": plan.kind, "serve": is_serve, "speed_h": Vector2(v.x, v.z).length(),
			"top": spin.dot(Vector3.UP.cross(d3)), "contact": p, "quality": q,
			"behind": absf(p.z) - TS.HALF_L, "loose": loose > 1.0, "t": clock,
			"plan_ok": plan.get("ok", false), "fallback": plan.get("fallback", -1),
			"dp": p.distance_to(plan.p), "dvy": dvy, "yaw": yaw,
			"spin_err": ((w_in - Vector3(plan.w_read)) * tuning.spin_carry).length()}
	if keep_stroke_log:
		strokes.append(last_stroke)
	_record((Time.get_ticks_usec() - t_strike) / 1000.0, "strike")


# ---------------------------------------------------------------- serve

## Starts a serve: returns the toss {pos, vel} for the match to launch into the sim, and
## plans the strike (contact on the way down, solved with ShotSolver.solve_serve). t = clock.
func begin_serve(t: float) -> Dictionary:
	clock = t
	read_at = -1.0
	var hold := Vector3(rng.randf_range(-0.35, 0.35), TS.TOP_Y + SERVE_HOLD_H,
			-fwd * (TS.HALF_L + SERVE_BEHIND))
	var toss_v := Vector3(0.0, TOSS_VY, 0.0)
	var t0 := Time.get_ticks_usec()
	# Where the toss comes back down through the contact height.
	var c := BallSim.new(tuning)
	c.launch(hold, toss_v)
	var cy := TS.TOP_Y + SERVE_CONTACT_H
	var evs: Array = []
	var n := 0
	while n < 480:
		c._substep(evs)
		n += 1
		if c.vel.y < 0.0 and c.pos.y <= cy:
			break
	var p := c.pos
	var t_c := n * BallSim.SUBSTEP
	var res := {}
	for attempt in 4:
		var kind := _pick_serve_kind() if attempt < 3 else "long_top"
		var k: Dictionary = SERVES[kind]
		var sc := profile.serve_spin_scale
		var top := rng.randf_range(k.top.x, k.top.y) * sc / 0.6
		var sd := rng.randf_range(k.side.x, k.side.y) * sc / 0.6 * (1.0 if rng.randf() < 0.5 else -1.0)
		var x := rng.randf_range(k.x.x, k.x.y) * (1.0 if rng.randf() < 0.5 else -1.0)
		var target := Vector2(x, fwd * rng.randf_range(k.depth.x, k.depth.y))
		var first_z := -fwd * rng.randf_range(k.first.x, k.first.y)
		var spin := _spin_intent(p, target, top, sd)
		var s := ShotSolver.solve_serve(tuning, p, first_z, target, spin)
		res = {"kind": "serve", "serve_kind": kind, "vel_out": s.vel, "spin_intent": spin,
				"target": target, "vh": Vector2(s.vel.x, s.vel.z).length(), "top": top, "ok": s.ok}
		if s.ok:
			break
	res.merge(_swing_for("serve", 8.0, 20.0, true))
	res.dir = Vector3(0.35 * fwd, 0.15, fwd).normalized()
	plan = res
	plan["tc"] = t + t_c
	plan["p"] = p
	plan["serve"] = true
	plan["bat_p"] = _aim_bat(p, c.vel, Vector3(res.dir) * float(res.swing_speed))
	plan["reachable"] = true
	plan["w_read"] = Vector3.ZERO
	_record((Time.get_ticks_usec() - t0) / 1000.0, "serve")
	# The bat is already waiting at the contact point (no travel for the serve).
	anchor = plan.bat_p
	anchor_vel = Vector3.ZERO
	swing_off = Vector3.ZERO
	bat_pos = anchor
	return {"pos": hold, "vel": toss_v}


func _pick_serve_kind() -> String:
	var kinds := profile.serve_kinds
	var ws := profile.serve_weights
	var total := 0.0
	for i in kinds.size():
		total += ws[i] if i < ws.size() else 1.0
	var r := rng.randf() * total
	for i in kinds.size():
		r -= ws[i] if i < ws.size() else 1.0
		if r <= 0.0:
			return kinds[i]
	return kinds[kinds.size() - 1]
