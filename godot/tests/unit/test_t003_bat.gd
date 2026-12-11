extends RefCounted
## T003 acceptance 1: swipe fit, stroke mapping, bot rally vs the ball machine, swept contact
## (anti-tunnelling) and the negative (still bat 30 cm off the ball's path).

const TS := preload("res://scripts/sim/table_spec.gd")
const Tuning := preload("res://scripts/sim/tuning.gd")
const HitSurface := preload("res://scripts/player/hit_surface.gd")
const SwipeTracker := preload("res://scripts/player/swipe_tracker.gd")
const StrokeModel := preload("res://scripts/player/stroke_model.gd")
const ShotSolver := preload("res://scripts/player/shot_solver.gd")
const PracticeSession := preload("res://scripts/practice/practice_session.gd")
const BallMachine := preload("res://scripts/practice/ball_machine.gd")
const Launcher := preload("res://scripts/sim/launcher.gd")

const SUB := 1.0 / 240.0


# ---------------------------------------------------------------- a. swipe fit

func test_a_swipe_fit(r) -> void:
	var n := HitSurface.normal()
	var dir := (HitSurface.up_dir() * 0.8 + Vector3(0.6, 0, 0)).normalized()
	var p0 := HitSurface.point_at(-0.2, TS.TOP_Y + 0.15)
	# Constant 3 m/s, sampled at 240 Hz for 150 ms.
	var sw := SwipeTracker.new()
	for i in 37:
		var t := i * SUB
		sw.add(t, p0 + dir * 3.0 * t)
	var f := sw.fit(36 * SUB, 0.075, n)
	r.check("a_swipe_constant_3ms", absf(f.speed - 3.0) <= 0.05,
			"fit speed %.4f m/s (want 3.00 +- 0.05), %d samples over %.1f ms, turn %.4f rad" % [
			f.speed, f.samples, f.duration * 1000.0, f.turn])
	# Same swipe as a 60 Hz trackpad would deliver it: positions only every 4th substep with
	# 1.5 mm jitter, interpolated per frame like the session does.
	var sw2 := SwipeTracker.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var prev := p0
	sw2.add(0.0, p0)
	for k in range(1, 10):
		var t := k / 60.0
		var jitter := Vector3(rng.randf_range(-0.0015, 0.0015), 0, 0) + HitSurface.up_dir() * rng.randf_range(-0.0015, 0.0015)
		var p := p0 + dir * 3.0 * t + jitter
		sw2.add_segment((k - 1) / 60.0, prev, t, p, 4)
		prev = p
	var f2 := sw2.fit(9 / 60.0, 0.075, n)
	r.check("a_swipe_60hz_jitter", absf(f2.speed - 3.0) <= 0.1,
			"60 Hz events + 1.5 mm jitter: fit speed %.4f m/s (gate 3.00 +- 0.10)" % f2.speed)
	# Curved paths, 90 ms, radius 0.25 m at 3 m/s: counter-clockwise (seen from the camera)
	# must give turn > 0, clockwise turn < 0.
	for ccw in [true, false]:
		var sw3 := SwipeTracker.new()
		var rad := 0.25
		var omega := 3.0 / rad * (1.0 if ccw else -1.0)
		var u := Vector3.RIGHT
		var w := HitSurface.up_dir()
		for i in 22: # 21 * 1/240 = 87.5 ms
			var t := i * SUB
			var a := omega * t
			# Start heading up the surface (+w); centre to the left (ccw) or right (cw).
			# ccw curves toward -u (left), cw toward +u.
			var pos2 := Vector2((-1.0 if ccw else 1.0) * rad * (1.0 - cos(a)), rad * sin(absf(a)))
			sw3.add(t, p0 + u * pos2.x + w * pos2.y)
		var f3 := sw3.fit(21 * SUB, 0.09, n)
		var expect: float = omega * f3.duration
		var ok: bool = (f3.turn > 0.2) if ccw else (f3.turn < -0.2)
		r.check("a_swipe_curve_%s" % ("ccw" if ccw else "cw"), ok,
				"turn %.3f rad (expected sign %s, ideal %.3f), speed %.3f m/s, %d samples" % [
				f3.turn, "+" if ccw else "-", expect, f3.speed, f3.samples])


# ---------------------------------------------------------------- b. stroke mapping

## A fixed incoming ball: the launcher's "flat" preset at the moment it crosses the surface.
func _fixed_contact(tuning: Tuning) -> Dictionary:
	var l := Launcher.new(tuning)
	var s := BallSim.new(tuning)
	l.fire(s, "flat")
	var pr := s.predict(2.0)
	var c := HitSurface.find_crossing(pr.points, pr.times, pr.events)
	var i: int = c.index
	# Re-simulate to the crossing to get velocity and spin there.
	var s3 := BallSim.new(tuning)
	l.fire(s3, "flat")
	for k in i:
		s3._substep([])
	return {"pos": c.pos, "vel": s3.vel, "spin": s3.spin, "offset": 0.0}


func _swipe(v: Vector3, turn: float = 0.0) -> Dictionary:
	return {"vel": v, "speed": v.length(), "turn": turn}


## Topspin component of spin w for a ball travelling along v (> 0 = topspin).
static func _top(w: Vector3, v: Vector3) -> float:
	var hd := Vector3(v.x, 0, v.z).normalized()
	return w.dot(Vector3.UP.cross(hd))


func _fly(tuning: Tuning, p: Vector3, v: Vector3, w: Vector3) -> Dictionary:
	return ShotSolver.first_contact(tuning, p, v, w, -1.0)


func test_b_stroke_mapping(r) -> void:
	var tuning := Tuning.new()
	var sm := StrokeModel.new(tuning)
	var c := _fixed_contact(tuning)
	r.check("b_fixed_ball", true, "incoming flat ball crosses the surface at %s, vel %s (%.1f m/s)" % [
			c.pos, c.vel, c.vel.length()])
	var up := HitSurface.up_dir()
	var speeds := [1.5, 2.5, 3.5, 4.5, 6.0]
	var outs := []
	var lines := []
	var mono := true
	for s in speeds:
		var shot := sm.compute(c, _swipe(up * s))
		var land := _fly(tuning, c.pos, shot.vel, shot.spin)
		outs.append(shot.vel.length())
		lines.append("%.1f m/s -> %.2f m/s (%.0f km/h) %s, lands (%.2f, %.2f) %s" % [s, shot.vel.length(),
				shot.speed_kmh, shot.spin_label, land.x, land.z, land.type])
		if outs.size() > 1 and outs[-1] <= outs[-2]:
			mono = false
	r.check("b_faster_swipe_faster_ball", mono, " | ".join(lines))
	var top_shot := sm.compute(c, _swipe(up * 3.0))
	var back_shot := sm.compute(c, _swipe(-up * 3.0))
	var t_up := _top(top_shot.spin, top_shot.vel)
	var t_dn := _top(back_shot.spin, back_shot.vel)
	r.check("b_up_swipe_topspin", t_up > 50.0, "upward 3 m/s: topspin component %+.1f rad/s (%s)" % [t_up, top_shot.spin_label])
	r.check("b_down_swipe_backspin", t_dn < -50.0, "downward 3 m/s: topspin component %+.1f rad/s (%s)" % [t_dn, back_shot.spin_label])
	var bl := _fly(tuning, c.pos, back_shot.vel, back_shot.spin)
	r.check("b_down_swipe_lands", bl.type == "table" and bl.side == TS.SIDE_OPPONENT,
			"backspin shot first contact %s side %d at (%.2f, %.2f)" % [bl.type, bl.side, bl.x, bl.z])
	var ang := deg_to_rad(30.0)
	var left := sm.compute(c, _swipe((up * cos(ang) - Vector3.RIGHT * sin(ang)) * 3.0))
	var right := sm.compute(c, _swipe((up * cos(ang) + Vector3.RIGHT * sin(ang)) * 3.0))
	var ll := _fly(tuning, c.pos, left.vel, left.spin)
	var rl := _fly(tuning, c.pos, right.vel, right.spin)
	r.check("b_left_swipe_lands_left", ll.type == "table" and ll.side == TS.SIDE_OPPONENT and ll.x < -0.1,
			"up-left 30 deg: lands x %.3f z %.3f (%s); up-right: x %.3f z %.3f; contact x %.3f" % [
			ll.x, ll.z, ll.type, rl.x, rl.z, c.pos.x])
	r.check("b_right_swipe_lands_right", rl.type == "table" and rl.x > 0.1, "up-right 30 deg lands x %.3f" % rl.x)
	# Sidespin: a counter-clockwise turn curves the ball left relative to the same straight shot.
	var straight := sm.compute(c, _swipe(up * 3.0, 0.0))
	var hook := sm.compute(c, _swipe(up * 3.0, 0.8))
	r.check("b_ccw_turn_sidespin", hook.spin.y > 40.0 and straight.spin_label != "SIDESPIN",
			"turn +0.8 rad: spin.y %+.1f (%s) vs straight spin.y %+.1f; solver re-aims so both land at x %.3f / %.3f" % [
			hook.spin.y, hook.spin_label, straight.spin.y, hook.landing.x, straight.landing.x])
	var blk := sm.compute(c, _swipe(up * 0.2))
	var bll := _fly(tuning, c.pos, blk.vel, blk.spin)
	r.check("b_still_bat_blocks", blk.kind == "block" and blk.vel.length() < c.vel.length() and bll.side == TS.SIDE_OPPONENT,
			"0.2 m/s: %s, out %.2f m/s vs in %.2f m/s, lands (%.2f, %.2f)" % [blk.kind, blk.vel.length(), c.vel.length(), bll.x, bll.z])
	# Aim assist: a swipe that aims just wide lands in with the default assist, not without.
	var wide_swipe := _swipe((up * cos(deg_to_rad(60)) + Vector3.RIGHT * sin(deg_to_rad(60))) * 3.0)
	var t0 := Tuning.new()
	t0.aim_assist = 0.0
	var no_assist := StrokeModel.new(t0).compute(c, wide_swipe)
	var with_assist := sm.compute(c, wide_swipe)
	r.check("b_aim_assist_saves_near_miss", not no_assist.lands_in and with_assist.lands_in and with_assist.assisted,
			"up-right 60 deg: intended x %.2f; assist 0 lands (%.2f, %.2f) in=%s; assist %.1f lands (%.2f, %.2f) in=%s" % [
			no_assist.intended.x, no_assist.landing.x, no_assist.landing.y, no_assist.lands_in,
			tuning.aim_assist, with_assist.landing.x, with_assist.landing.y, with_assist.lands_in])
	var wild := sm.compute(c, _swipe(Vector3.RIGHT * 4.0 + up * 0.3))
	r.check("b_aim_assist_not_magic", not wild.lands_in,
			"sideways 4 m/s swipe: intended x %.2f, lands (%.2f, %.2f), in=%s" % [wild.intended.x, wild.landing.x, wild.landing.y, wild.lands_in])


# ---------------------------------------------------------------- c. bot rally

func test_c_bot_rally(r) -> void:
	var t0 := Time.get_ticks_msec()
	var s := PracticeSession.new(null, "mixed", 2026)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var dt := 1.0 / 60.0
	var plan := {}
	var unreachable := 0
	var by_kind := {}
	var cur_kind := ""
	var frames := 0
	while frames < 60 * 400:
		frames += 1
		var t_end := s.clock + dt
		var bat := HitSurface.point_at(0.0, TS.TOP_Y + 0.25, s.surface_shift)
		if not plan.is_empty():
			bat = _bot_bat(plan, t_end, s.surface_shift)
		var evs := s.update(dt, bat)
		for e in evs:
			if e.type == "feed":
				if s.feeds > 100:
					break
				cur_kind = e.feed.kind
				plan = {}
				var c := s.predict_crossing()
				if c.get("ok", false):
					var phi := deg_to_rad(rng.randf_range(-20.0, 20.0))
					var dir := (HitSurface.up_dir() * cos(phi) + Vector3.RIGHT * sin(phi))
					var err := Vector3.RIGHT * rng.randfn(0.0, 0.02) + HitSurface.up_dir() * rng.randfn(0.0, 0.02)
					plan = {"c": c.pos + err, "tc": c.t + rng.randfn(0.0, 0.008), "dir": dir,
							"speed": rng.randf_range(2.5, 3.5)}
				else:
					unreachable += 1
			elif e.type == "result":
				var k: Dictionary = by_kind.get(cur_kind, {"n": 0, "in": 0})
				k.n += 1
				if e.result == "in":
					k["in"] += 1
				by_kind[cur_kind] = k
		if s.feeds > 100:
			break
	var total := 0
	for k in s.results:
		total += int(s.results[k])
	var ins := int(s.results.get("in", 0))
	var pct := 100.0 * ins / maxf(1, total)
	var kinds := []
	for k in by_kind:
		kinds.append("%s %d/%d" % [k, by_kind[k]["in"], by_kind[k].n])
	r.check("c_bot_rally_80pct", total == 100 and pct >= 80.0,
			"%d/%d returned onto the opponent half (%.0f%%, gate >= 80%%); outcomes %s; unreachable %d; by feed: %s; best streak %d; %.0f ms" % [
			ins, total, pct, s.results, unreachable, ", ".join(kinds), s.best, Time.get_ticks_msec() - t0])


## Bot bat position at session time t: waits at the swipe start, swipes through the planned
## point at the planned time, holds at the end.
static func _bot_bat(plan: Dictionary, t: float, shift: float) -> Vector3:
	var lead := 0.1
	var tt := clampf(t - plan.tc, -lead, 0.08)
	var p: Vector3 = plan.c + plan.dir * plan.speed * tt
	# The planned point is on the stepped-in surface; follow the current step-in like the cursor
	# ray would (same x and height).
	return HitSurface.clamp_point(p, shift)


# ---------------------------------------------------------------- d. anti-tunnelling, e. negative

## Runs one incoming ball against a scripted bat path; returns {hit, offset}.
func _contact_trial(tuning: Tuning, ball_p: Vector3, ball_v: Vector3, bat_at: Callable, dt: float,
		t_phase: float) -> Dictionary:
	var sim := BallSim.new(tuning)
	sim.launch(ball_p, ball_v)
	sim.paddle_radius = tuning.bat_radius + TS.BALL_R + tuning.bat_assist_radius
	sim.paddle_half_depth = tuning.bat_contact_depth
	sim.paddle_normal = HitSurface.normal()
	sim.paddle_armed = true
	var res := {"hit": false, "offset": -1.0}
	sim.on_paddle_contact = func(s: BallSim, c: Dictionary) -> void:
		res.hit = true
		res.offset = c.offset
		s.vel = Vector3(0, 2, -8)
	# Sim time 0 = real time 0; the first frame is t_phase long so the later frame boundaries
	# fall at a random phase relative to the meeting time.
	var t := 0.0
	sim.paddle_teleport(bat_at.call(t))
	var steps := 0
	while steps < 200 and not res.hit:
		steps += 1
		var h := t_phase if steps == 1 else dt
		t += h
		sim.paddle_target(bat_at.call(t))
		sim.step(h)
		if sim.pos.z > TS.HALF_L + 1.0:
			break
	return res


func test_d_anti_tunnelling(r) -> void:
	var tuning := Tuning.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 15
	var hits := 0
	var naive := 0
	var dts := [1.0 / 30.0, 1.0 / 60.0, 1.0 / 120.0, 1.0 / 144.0]
	for i in 100:
		var x0 := rng.randf_range(-0.5, 0.5)
		var p := Vector3(x0, TS.TOP_Y + 0.3, 0.3)
		var v := Vector3(rng.randf_range(-0.5, 0.5), 0.6, 0.0)
		v.z = sqrt(100.0 - v.x * v.x - v.y * v.y) # |v| = 10 m/s toward the player
		var probe := BallSim.new(tuning)
		probe.launch(p, v)
		var pr := probe.predict(1.0)
		var c := HitSurface.find_crossing(pr.points, pr.times, pr.events, 0.5, false)
		var phi := rng.randf_range(0.0, TAU)
		var dir := Vector3.RIGHT * cos(phi) + HitSurface.up_dir() * sin(phi)
		var off := (Vector3.RIGHT * rng.randf_range(-1, 1) + HitSurface.up_dir() * rng.randf_range(-1, 1)) * 0.03
		var cp: Vector3 = c.pos + off
		var tc: float = c.t
		var bat_at := func(t: float) -> Vector3:
			return cp + dir * 15.0 * (t - tc)
		var dt: float = dts[i % dts.size()]
		var phase := rng.randf_range(0.0, dt)
		var res := _contact_trial(tuning, p, v, bat_at, dt, phase)
		if res.hit:
			hits += 1
		# Naive comparison: bat and ball only compared at the crossing frame's end points.
		# Frame ends fall at phase + k dt (same as the swept trial).
		var fr := floorf((tc - phase) / dt)
		var ta: float = phase + fr * dt
		var tb: float = phase + (fr + 1.0) * dt
		var na := false
		for tq in [ta, tb]:
			var bp := BallSim.new(tuning)
			bp.launch(p, v)
			var ppp := bp.predict(tq + 1e-6)
			var bpos: Vector3 = ppp.end_pos if ppp.points.size() > 0 else p
			if bpos.distance_to(bat_at.call(tq)) <= tuning.bat_radius + TS.BALL_R + tuning.bat_assist_radius:
				na = true
		if na:
			naive += 1
	r.check("d_anti_tunnelling_15ms_vs_10ms", hits == 100,
			"%d/100 swept hits (15 m/s swipes in random in-plane directions, 10 m/s balls, frames 30-144 Hz, random phase, <= 3 cm aim error); a test of only the frame-end positions would register %d/100" % [hits, naive])


func test_e_still_bat_30cm_never_hits(r) -> void:
	var tuning := Tuning.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 30
	var hits := 0
	var l := BallMachine.new(tuning, "mixed", 99)
	var min_gap := INF
	for i in 100:
		var f := l.next_feed()
		var probe := BallSim.new(tuning)
		probe.launch(f.pos, f.vel, f.spin)
		var pr := probe.predict(2.0)
		var c := HitSurface.find_crossing(pr.points, pr.times, pr.events, 0.5)
		if not c.get("ok", false):
			continue
		var phi := rng.randf_range(0.0, TAU)
		var bat: Vector3 = c.pos + (Vector3.RIGHT * cos(phi) + HitSurface.up_dir() * sin(phi)) * 0.30
		# Closest approach of the ball's path to the still bat, for the record.
		for q in pr.points:
			min_gap = minf(min_gap, q.distance_to(bat))
		var sim := BallSim.new(tuning)
		sim.launch(f.pos, f.vel, f.spin)
		sim.paddle_radius = tuning.bat_radius + TS.BALL_R + tuning.bat_assist_radius
		sim.paddle_half_depth = tuning.bat_contact_depth
		sim.paddle_normal = HitSurface.normal()
		sim.paddle_armed = true
		sim.paddle_teleport(bat)
		var spun_hit := false
		for k in 120:
			for e in sim.step(1.0 / 60.0):
				if e.type == "paddle":
					spun_hit = true
		if spun_hit:
			hits += 1
	r.check("e_still_bat_30cm_no_hit", hits == 0,
			"%d hits in 100 machine feeds with a still bat 30 cm (in plane) from the crossing point; closest ball-to-bat-centre distance %.3f m, contact radius %.3f m" % [
			hits, min_gap, tuning.bat_radius + TS.BALL_R + tuning.bat_assist_radius])
