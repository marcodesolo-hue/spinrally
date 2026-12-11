extends RefCounted
## T014 acceptance (headless; the play camera is a real PlayCamera in the runner's root, so
## cursor rays are the game's):
##  a. bot rally vs the ball machine, 100 feeds, auto mode (the bot drives the cursor only, the
##     height follows by itself) and manual mode (the T003 bot): gate >= 95/100 each
##  b. anti-tunnelling in auto mode: 15 m/s cursor swipes vs 10 m/s balls, 30-144 Hz: 100/100
##  c. negative, auto mode: a still cursor 0.30 m beside the ball's path never hits (0/100)
##  d. stroke mapping from cursor motion in auto mode: faster -> harder (monotonic), cursor up =
##     topspin, down = backspin, up-left / up-right aim, curve = sidespin, still = block
##  e. auto height accuracy over 100 machine feeds (mixed): bat-to-ball height error where the
##     ball reaches the bat's depth (median <= 2 cm, p95 <= 5 cm), spring overshoot <= 5 %,
##     back to neutral within 0.3 s after the ball has passed
##  f. bat under the cursor: 9 x 9 grid in auto mode (no ball and with a ball coming), <= 1 px
##  g. negative: no ball -> the height only moves toward neutral; never below table - 0.2 m
##  h. spring: a step reaches 90 % in auto_height_t90 with no overshoot
##  i. settings: height_mode saved and loaded (fresh GameConfig instances), bad value -> auto

const TS := preload("res://scripts/sim/table_spec.gd")
const Tuning := preload("res://scripts/sim/tuning.gd")
const HitSurface := preload("res://scripts/player/hit_surface.gd")
const AutoHeight := preload("res://scripts/player/auto_height.gd")
const SwipeTracker := preload("res://scripts/player/swipe_tracker.gd")
const StrokeModel := preload("res://scripts/player/stroke_model.gd")
const ShotSolver := preload("res://scripts/player/shot_solver.gd")
const BatController := preload("res://scripts/player/bat_controller.gd")
const PracticeSession := preload("res://scripts/practice/practice_session.gd")
const BallMachine := preload("res://scripts/practice/ball_machine.gd")
const PlayerBot := preload("res://scripts/match/player_bot.gd")
const PlayCamera := preload("res://scripts/view/play_camera.gd")
const GameConfigScript := preload("res://scripts/game_config.gd")

const DT := 1.0 / 60.0

var _cam: Camera3D
## Lowest bat centre seen in any auto-mode run of this file (negative g).
var _min_y := INF


func _camera(r) -> Camera3D:
	if _cam == null or not is_instance_valid(_cam):
		_cam = PlayCamera.new()
		r.root.add_child(_cam)
		_cam.apply()
		_cam.current = true
	return _cam


func _ray(cam: Camera3D, s: Vector2) -> Array:
	return [cam.project_ray_origin(s), cam.project_ray_normal(s)]


static func _pct(a: Array, q: float) -> float:
	if a.is_empty():
		return NAN
	var b := a.duplicate()
	b.sort()
	return b[clampi(int(round(q * (b.size() - 1))), 0, b.size() - 1)]


# ---------------------------------------------------------------- a. bot rally, both modes

## One 100-feed practice run. mode "auto": cursor bot + AutoHeight; "manual": the T003 bot.
func _rally(r, mode: String) -> Dictionary:
	var cam := _camera(r)
	var tuning := Tuning.new()
	tuning.height_mode = mode
	var s := PracticeSession.new(tuning, "mixed", 2026)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var ah := AutoHeight.new(tuning)
	var plan := {}
	var unreachable := 0
	var by_kind := {}
	var cur_kind := ""
	var frames := 0
	var rest_s := cam.unproject_position(Vector3(0.0, ah.neutral(), PlayerBot.STRIKE_Z))
	var herr: Array = []
	var prev_contacts := 0
	while frames < 60 * 400:
		frames += 1
		var t_end := s.clock + DT
		var bat: Vector3
		var swp := Vector3.INF
		if mode == "auto":
			var cur := rest_s if plan.is_empty() else PlayerBot.cursor_at(plan, t_end)
			var ry := _ray(cam, cur)
			bat = ah.step(DT, ry[0], ry[1], s.sim, AutoHeight.context(s))
			swp = HitSurface.brush_point(ry[0], ry[1])
			_min_y = minf(_min_y, bat.y)
		else:
			bat = HitSurface.point_at(0.0, TS.TOP_Y + 0.25, s.surface_shift)
			if not plan.is_empty():
				var tt := clampf(t_end - float(plan.tc), -0.1, 0.08)
				bat = HitSurface.clamp_point(plan.c + plan.dir * plan.speed * tt, s.surface_shift)
		var evs := s.update(DT, bat, swp)
		for e in evs:
			if e.type == "feed":
				if s.feeds > 100:
					break
				cur_kind = e.feed.kind
				plan = {}
				var phi := deg_to_rad(rng.randf_range(-20.0, 20.0))
				var dir := (HitSurface.up_dir() * cos(phi) + Vector3.RIGHT * sin(phi))
				var err := Vector3.RIGHT * rng.randfn(0.0, 0.02) + HitSurface.up_dir() * rng.randfn(0.0, 0.02)
				var tj := rng.randfn(0.0, 0.008)
				var sp := rng.randf_range(2.5, 3.5)
				if mode == "auto":
					var c := PlayerBot.strike_point(s.sim)
					if c.get("ok", false):
						var tc: float = s.clock + (float(c.sim_t) - s.sim.get_time()) / tuning.speed_scale
						var sc := cam.unproject_position(c.pos + err)
						plan = {"s": sc, "tc": tc + tj, "cv": PlayerBot.cursor_vel(cam, sc, dir, sp)}
					else:
						unreachable += 1
				else:
					var c := s.predict_crossing()
					if c.get("ok", false):
						plan = {"c": c.pos + err, "tc": c.t + tj, "dir": dir, "speed": sp}
					else:
						unreachable += 1
			elif e.type == "hit":
				var ct: Dictionary = e.shot.contact
				herr.append(absf((ct.pos as Vector3).y - (ct.bat_pos as Vector3).y))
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
	var kinds := []
	for k in by_kind:
		kinds.append("%s %d/%d" % [k, by_kind[k]["in"], by_kind[k].n])
	return {"in": int(s.results.get("in", 0)), "total": total, "results": s.results,
			"unreachable": unreachable, "kinds": ", ".join(kinds), "best": s.best,
			"herr_med": _pct(herr, 0.5), "herr_max": _pct(herr, 1.0)}


func test_a_bot_rally_both_modes(r) -> void:
	for mode in ["auto", "manual"]:
		var t0 := Time.get_ticks_msec()
		var res := _rally(r, mode)
		r.check("t014_a_bot_rally_%s" % mode, res.total == 100 and res["in"] >= 95,
				"%s mode: %d/%d returned in (gate >= 95); outcomes %s; unreachable %d; by feed: %s; best streak %d; contact height ball-minus-bat median %.1f cm, max %.1f cm; %d ms" % [
				mode, res["in"], res.total, res.results, res.unreachable, res.kinds, res.best,
				res.herr_med * 100.0, res.herr_max * 100.0, Time.get_ticks_msec() - t0])


# ---------------------------------------------------------------- b. anti-tunnelling (auto)

func test_b_anti_tunnelling_auto(r) -> void:
	var cam := _camera(r)
	var tuning := Tuning.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 15
	var hits := 0
	var dts := [1.0 / 30.0, 1.0 / 60.0, 1.0 / 120.0, 1.0 / 144.0]
	var hs: Array = []
	for i in 100:
		var x0 := rng.randf_range(-0.5, 0.5)
		# A flat 10 m/s ball (no bounce) from over the far half, as in T003 test d but launched
		# 0.8 m further back so the height has settled on its path before the swipe.
		var p := Vector3(x0, TS.TOP_Y + 0.3, -0.5)
		var v := Vector3(rng.randf_range(-0.4, 0.4), 0.6, 0.0)
		v.z = sqrt(100.0 - v.x * v.x - v.y * v.y)
		var probe := BallSim.new(tuning)
		probe.launch(p, v)
		var pr := probe.predict(1.0)
		# Strike point: where the path is 0.2 m behind the end line.
		var cp := Vector3.INF
		var tc := 0.0
		for k in pr.points.size():
			if pr.points[k].z >= TS.HALF_L + 0.2:
				cp = pr.points[k]
				tc = pr.times[k]
				break
		var off := Vector3.RIGHT * rng.randf_range(-0.03, 0.03) + HitSurface.up_dir() * rng.randf_range(-0.03, 0.03)
		var sc := cam.unproject_position(cp + off)
		var phi := rng.randf_range(0.0, TAU)
		var dir := Vector3.RIGHT * cos(phi) + HitSurface.up_dir() * sin(phi)
		var cv := PlayerBot.cursor_vel(cam, sc, dir, 15.0)
		var dt: float = dts[i % dts.size()]
		var phase := rng.randf_range(0.0, dt)
		var sim := BallSim.new(tuning)
		sim.launch(p, v)
		sim.paddle_radius = tuning.bat_radius + TS.BALL_R + tuning.bat_assist_radius
		sim.paddle_half_depth = tuning.bat_contact_depth
		sim.paddle_normal = HitSurface.normal()
		sim.paddle_armed = true
		var res := {"hit": false}
		sim.on_paddle_contact = func(s: BallSim, c: Dictionary) -> void:
			res.hit = true
			s.vel = Vector3(0, 2, -8)
		var ah := AutoHeight.new(tuning)
		var t := 0.0
		var ry := _ray(cam, sc + cv * (t - tc))
		sim.paddle_teleport(ah.step(dt, ry[0], ry[1], sim, AutoHeight.INCOMING_NO_BOUNCE))
		var steps := 0
		while steps < 300 and not res.hit:
			steps += 1
			var h := phase if steps == 1 else dt
			t += h
			ry = _ray(cam, sc + cv * (t - tc))
			var bat := ah.step(h, ry[0], ry[1], sim, AutoHeight.INCOMING_NO_BOUNCE)
			_min_y = minf(_min_y, bat.y)
			sim.paddle_target(bat)
			sim.step(h)
			if sim.pos.z > TS.HALF_L + 1.2:
				break
		if res.hit:
			hits += 1
		hs.append(steps)
	r.check("t014_b_anti_tunnelling_auto", hits == 100,
			"auto mode: %d/100 swept hits (cursor swipes at 15 m/s brush speed in random directions through the ball's screen position, flat 10 m/s balls, frames 30-144 Hz with random phase, <= 3 cm aim error, height automatic)" % hits)


# ---------------------------------------------------------------- c. negative: still cursor beside the path

func test_c_still_cursor_beside_path_auto(r) -> void:
	var cam := _camera(r)
	var tuning := Tuning.new()
	var m := BallMachine.new(tuning, "mixed", 99)
	var hits := 0
	var n := 0
	var min_gap := INF
	var i := 0
	while n < 100 and i < 400:
		i += 1
		var f := m.next_feed()
		var probe := BallSim.new(tuning)
		probe.launch(f.pos, f.vel, f.spin)
		var c := PlayerBot.strike_point(probe)
		if not c.get("ok", false):
			continue
		n += 1
		var side := 1.0 if n % 2 == 0 else -1.0
		var target: Vector3 = c.pos + Vector3.RIGHT * 0.30 * side
		var sc := cam.unproject_position(target)
		var ry := _ray(cam, sc)
		var sim := BallSim.new(tuning)
		sim.launch(f.pos, f.vel, f.spin)
		sim.paddle_radius = tuning.bat_radius + TS.BALL_R + tuning.bat_assist_radius
		sim.paddle_half_depth = tuning.bat_contact_depth
		sim.paddle_normal = HitSurface.normal()
		sim.paddle_armed = true
		var hit := {"v": false}
		sim.on_paddle_contact = func(s: BallSim, _c: Dictionary) -> void:
			hit.v = true
		var ah := AutoHeight.new(tuning)
		var bounced := false
		sim.paddle_teleport(ah.step(DT, ry[0], ry[1], sim, AutoHeight.INCOMING))
		for k in 150:
			var bat := ah.step(DT, ry[0], ry[1], sim, AutoHeight.INCOMING_BOUNCED if bounced else AutoHeight.INCOMING)
			_min_y = minf(_min_y, bat.y)
			sim.paddle_target(bat)
			for e in sim.step(DT):
				if e.type == "table" and e.side == TS.SIDE_PLAYER:
					bounced = true
			min_gap = minf(min_gap, sim.pos.distance_to(bat))
			if hit.v or sim.pos.z > TS.HALF_L + 1.5 or sim.pos.y < 0.2:
				break
		if hit.v:
			hits += 1
			print("  t014 c: hit on feed %d (%s): strike %s, cursor 0.30 m %s, bat %s, ball %s, source %s" % [
					n, f.kind, c.pos, "right" if side > 0 else "left", ah.point(ry[0], ry[1]), sim.pos, ah.source])
	r.check("t014_c_still_cursor_030_never_hits_auto", n == 100 and hits == 0,
			"auto mode: %d/%d hits with the cursor held still 0.30 m beside the strike point (x), height following the ball; closest ball-to-bat-centre distance %.3f m (contact radius %.3f m)" % [
			hits, n, min_gap, tuning.bat_radius + TS.BALL_R + tuning.bat_assist_radius])


# ---------------------------------------------------------------- d. stroke mapping from the cursor

## Swipe from a straight (or curved) cursor path through screen point sc at px/s velocity cv
## (curve: px/s^2 sideways), sampled at 240 Hz onto the brush point, fitted at the contact.
func _cursor_swipe(cam: Camera3D, sc: Vector2, cv: Vector2, curve: Vector2 = Vector2.ZERO) -> Dictionary:
	var tr := SwipeTracker.new()
	for k in range(-36, 1):
		var t := k / 240.0
		var s := sc + cv * t + curve * t * absf(t)
		var ry := _ray(cam, s)
		tr.add(t, HitSurface.brush_point(ry[0], ry[1]))
	return tr.fit(0.0, 0.075, HitSurface.normal())


static func _top(w: Vector3, v: Vector3) -> float:
	var hd := Vector3(v.x, 0.0, v.z).normalized()
	return w.dot(Vector3.UP.cross(hd))


func test_d_stroke_mapping_from_cursor(r) -> void:
	var cam := _camera(r)
	var tuning := Tuning.new()
	var sm := StrokeModel.new(tuning)
	# A machine topspin ball at its auto-mode strike point.
	var m := BallMachine.new(tuning, "topspin", 4)
	var f := m.next_feed()
	var probe := BallSim.new(tuning)
	probe.launch(f.pos, f.vel, f.spin)
	var sp := PlayerBot.strike_point(probe)
	var pr := probe.predict(2.0)
	var k := 0
	while k < pr.times.size() - 1 and pr.times[k] < sp.sim_t:
		k += 1
	var vel: Vector3 = (pr.points[k + 1] - pr.points[k]) / BallSim.SUBSTEP
	var c := {"pos": sp.pos, "vel": vel, "spin": f.spin * 0.8, "offset": 0.0}
	var sc := cam.unproject_position(sp.pos)
	# Pixels per (m/s of brush) straight up the screen at this point.
	var up_px := PlayerBot.cursor_vel(cam, sc, HitSurface.up_dir(), 1.0)
	var lines := []
	var outs := []
	var mono := true
	for spd in [1.5, 2.5, 3.5, 4.5, 6.0]:
		var sw := _cursor_swipe(cam, sc, up_px * spd)
		var shot := sm.compute(c, sw)
		outs.append(shot.vel.length())
		lines.append("cursor %.0f px/s up -> brush %.2f m/s -> ball %.2f m/s %s" % [(up_px * spd).length(), sw.speed, shot.vel.length(), shot.spin_label])
		if outs.size() > 1 and outs[-1] <= outs[-2]:
			mono = false
	r.check("t014_d_faster_cursor_faster_ball", mono, "contact %s; up_px %s per m/s; %s" % [sp.pos, up_px, " | ".join(lines)])
	var up := sm.compute(c, _cursor_swipe(cam, sc, up_px * 3.0))
	var dn := sm.compute(c, _cursor_swipe(cam, sc, -up_px * 3.0))
	var t_up := _top(up.spin, up.vel)
	var t_dn := _top(dn.spin, dn.vel)
	r.check("t014_d_cursor_up_topspin", t_up > 50.0, "cursor up (3 m/s brush): topspin component %+.1f rad/s (%s)" % [t_up, up.spin_label])
	r.check("t014_d_cursor_down_backspin", t_dn < -50.0, "cursor down: topspin component %+.1f rad/s (%s), lands in %s" % [t_dn, dn.spin_label, dn.lands_in])
	var ang := deg_to_rad(30.0)
	var lv := PlayerBot.cursor_vel(cam, sc, HitSurface.up_dir() * cos(ang) - Vector3.RIGHT * sin(ang), 3.0)
	var rv := PlayerBot.cursor_vel(cam, sc, HitSurface.up_dir() * cos(ang) + Vector3.RIGHT * sin(ang), 3.0)
	var left := sm.compute(c, _cursor_swipe(cam, sc, lv))
	var right := sm.compute(c, _cursor_swipe(cam, sc, rv))
	r.check("t014_d_cursor_aim", left.lands_in and right.lands_in and left.landing.x < -0.1 and right.landing.x > 0.1,
			"cursor up-left 30 deg (%s px/s) lands x %.2f (in %s); up-right lands x %.2f (in %s)" % [lv, left.landing.x, left.lands_in, right.landing.x, right.lands_in])
	# Curve: cursor bending to the left (counter-clockwise as seen on screen) -> sidespin.
	var straight := sm.compute(c, _cursor_swipe(cam, sc, up_px * 3.0))
	var hook := sm.compute(c, _cursor_swipe(cam, sc, up_px * 3.0, Vector2(-9000.0, 0.0)))
	r.check("t014_d_cursor_curve_sidespin", absf(hook.spin.y - straight.spin.y) > 40.0,
			"curved cursor: spin.y %+.1f (%s) vs straight %+.1f (%s)" % [hook.spin.y, hook.spin_label, straight.spin.y, straight.spin_label])
	var blk := sm.compute(c, _cursor_swipe(cam, sc, up_px * 0.2))
	r.check("t014_d_still_cursor_blocks", blk.kind == "block", "cursor at 0.2 m/s brush: %s" % blk.kind)


# ---------------------------------------------------------------- e. auto height accuracy

func test_e_auto_height_accuracy(r) -> void:
	var cam := _camera(r)
	var tuning := Tuning.new()
	var m := BallMachine.new(tuning, "mixed", 31)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var errs: Array = []
	var overs: Array = []
	var backs: Array = []
	var skipped := 0
	var by_kind := {}
	var worst := ""
	var worst_e := -1.0
	var i := 0
	while errs.size() < 100 and i < 400:
		i += 1
		var f := m.next_feed()
		var sim := BallSim.new(tuning)
		sim.launch(f.pos, f.vel, f.spin)
		var z_pref := PlayerBot.STRIKE_Z + rng.randf_range(-0.35, 0.35)
		var c := PlayerBot.strike_point(sim, false, z_pref)
		if not c.get("ok", false):
			skipped += 1
			continue
		var sc := cam.unproject_position(c.pos)
		var ry := _ray(cam, sc)
		var ah := AutoHeight.new(tuning)
		var h0 := ah.h
		var bounced := false
		var err := NAN
		var crossed_t := -1.0
		var back_t := -1.0
		var t := 0.0
		var goal_at_cross := NAN
		var over := 0.0
		var prev_ball := sim.pos
		var prev_bat := ah.point(ry[0], ry[1])
		for k in 240:
			var ctx := AutoHeight.NONE if crossed_t >= 0.0 else (AutoHeight.INCOMING_BOUNCED if bounced else AutoHeight.INCOMING)
			var bat := ah.step(DT, ry[0], ry[1], sim, ctx)
			_min_y = minf(_min_y, bat.y)
			if crossed_t < 0.0:
				var g := ah.goal
				var step_sz := absf(g - h0)
				if step_sz > 0.02:
					over = maxf(over, ((ah.h - g) * signf(g - h0)) / step_sz)
			prev_ball = sim.pos
			for e in sim.step(DT):
				if e.type == "table" and e.side == TS.SIDE_PLAYER:
					bounced = true
			t += DT
			if crossed_t < 0.0 and bounced and prev_ball.z < bat.z and sim.pos.z >= bat.z:
				var fz := (bat.z - prev_ball.z) / (sim.pos.z - prev_ball.z)
				var by := lerpf(prev_ball.y, sim.pos.y, fz)
				err = absf(bat.y - by)
				crossed_t = t
				goal_at_cross = by
			elif crossed_t >= 0.0 and back_t < 0.0 and absf(ah.h - ah.neutral()) < 0.01:
				back_t = t - crossed_t
			prev_bat = bat
			if back_t >= 0.0:
				break
		if is_nan(err):
			skipped += 1
			continue
		errs.append(err)
		overs.append(over)
		backs.append(back_t if back_t >= 0.0 else 9.0)
		var kk: Dictionary = by_kind.get(f.kind, {"n": 0, "sum": 0.0})
		kk.n += 1
		kk.sum += err
		by_kind[f.kind] = kk
		if err > worst_e:
			worst_e = err
			worst = "%s feed, strike %s, ball at the bat depth y %.3f, bat y %.3f" % [f.kind, c.pos, goal_at_cross, goal_at_cross + err]
	var med := _pct(errs, 0.5)
	var p95 := _pct(errs, 0.95)
	var kinds := []
	for k in by_kind:
		kinds.append("%s n=%d mean %.1f mm" % [k, by_kind[k].n, by_kind[k].sum / by_kind[k].n * 1000.0])
	print("  t014 auto height: %d feeds measured, %d skipped (no strike point / never reached the bat's depth); errors mm: median %.2f, p95 %.2f, max %.2f; by feed: %s; worst: %s" % [
			errs.size(), skipped, med * 1000.0, p95 * 1000.0, _pct(errs, 1.0) * 1000.0, ", ".join(kinds), worst])
	r.check("t014_e_height_error", errs.size() == 100 and med <= 0.02 and p95 <= 0.05,
			"100 mixed feeds, cursor held still on a strike point at depth 1.32-2.02 m (0.05 m over the table to 0.65 m behind the end line): height error where the ball reaches the bat's depth: median %.1f mm (gate <= 20), p95 %.1f mm (gate <= 50), max %.1f mm" % [
			med * 1000.0, p95 * 1000.0, _pct(errs, 1.0) * 1000.0])
	r.check("t014_e_no_oscillation", _pct(overs, 1.0) <= 0.05,
			"spring overshoot past the goal, as a share of the step: max %.2f %% (gate <= 5 %%), median %.2f %%" % [_pct(overs, 1.0) * 100.0, _pct(overs, 0.5) * 100.0])
	r.check("t014_e_back_to_neutral", _pct(backs, 1.0) <= 0.3,
			"after the ball passes the bat: within 1 cm of neutral after max %.0f ms (gate <= 300), median %.0f ms" % [_pct(backs, 1.0) * 1000.0, _pct(backs, 0.5) * 1000.0])


# ---------------------------------------------------------------- f. bat under the cursor

func test_f_bat_under_cursor_grid(r) -> void:
	var cam := _camera(r)
	var bat := BatController.new()
	r.root.add_child(bat)
	var tuning := Tuning.new()
	bat.setup(cam, tuning)
	var neutral := TS.TOP_Y + tuning.auto_neutral_height
	var worst := 0.0
	var worst_drawn := 0.0
	var vs := bat.get_viewport().get_visible_rect().size
	# Rows: 9 depths across the reach; columns: 9 points across the part of each row that is
	# both on screen (3 % margin) and inside the lateral reach (|x| <= 1.3 m).
	for j in 9:
		var z := lerpf(HitSurface.AUTO_Z_NEAR + 0.02, HitSurface.AUTO_Z_FAR - 0.02, j / 8.0)
		var sy := cam.unproject_position(Vector3(0.0, neutral, z)).y
		var xl := HitSurface.ray_at_height(cam.project_ray_origin(Vector2(vs.x * 0.03, sy)), cam.project_ray_normal(Vector2(vs.x * 0.03, sy)), neutral).x
		var xr := HitSurface.ray_at_height(cam.project_ray_origin(Vector2(vs.x * 0.97, sy)), cam.project_ray_normal(Vector2(vs.x * 0.97, sy)), neutral).x
		for i in 9:
			var w := Vector3(lerpf(maxf(xl, -1.3), minf(xr, 1.3), i / 8.0), neutral, z)
			bat.cursor = cam.unproject_position(w)
			for k in 3:
				bat.update_pose(0.0, {}, DT)
			worst = maxf(worst, cam.unproject_position(bat.contact_pos).distance_to(bat.effective_cursor()))
			worst_drawn = maxf(worst_drawn, cam.unproject_position(bat.get_node("Pivot").global_position).distance_to(bat.effective_cursor()))
	r.check("t014_f_bat_under_cursor_no_ball", worst <= 1.0 and worst_drawn <= 1.0,
			"viewport %s, 9 x 9 on-screen cursor grid over the reach (depth %.2f..%.2f m at neutral height, |x| <= 1.3 m): bat centre max %.3f px, drawn bat (arc) max %.3f px from the cursor" % [
			vs, HitSurface.AUTO_Z_NEAR, HitSurface.AUTO_Z_FAR, worst, worst_drawn])
	# With balls coming: the height moves with each ball; the bat stays on the cursor ray
	# unless the reach clamps it (counted).
	var m := BallMachine.new(tuning, "mixed", 8)
	var sim := BallSim.new(tuning)
	var worst_b := 0.0
	var clamped := 0
	var heights := Vector2(INF, -INF)
	for j in 9:
		for i in 9:
			var f := m.next_feed()
			sim.launch(f.pos, f.vel, f.spin)
			var w := Vector3(lerpf(-1.1, 1.1, i / 8.0), neutral,
					lerpf(HitSurface.AUTO_Z_NEAR + 0.05, HitSurface.AUTO_Z_FAR - 0.3, j / 8.0))
			bat.cursor = cam.unproject_position(w)
			for k in 45:
				bat.set_ball(sim, AutoHeight.INCOMING)
				bat.update_pose(0.0, {}, DT)
				sim.step(DT)
				heights = Vector2(minf(heights.x, bat.contact_pos.y), maxf(heights.y, bat.contact_pos.y))
				var ry := bat.cursor_ray()
				var on_ray := HitSurface.ray_at_height(ry[0], ry[1], bat.contact_pos.y)
				if on_ray.distance_to(bat.contact_pos) > 1e-4:
					clamped += 1
					continue
				worst_b = maxf(worst_b, cam.unproject_position(bat.contact_pos).distance_to(bat.effective_cursor()))
	bat.set_ball(null, AutoHeight.NONE)
	r.check("t014_f_bat_under_cursor_ball_coming", worst_b <= 1.0,
			"81 cursor positions x 45 frames with a machine ball coming (bat height %.2f..%.2f m): max %.3f px from the cursor; %d of 3645 frames clamped by the reach (not on the ray, not counted)" % [
			heights.x, heights.y, worst_b, clamped])
	bat.queue_free()


# ---------------------------------------------------------------- g. negative: no ball

func test_g_no_ball_only_toward_neutral(r) -> void:
	var cam := _camera(r)
	var tuning := Tuning.new()
	var ah := AutoHeight.new(tuning)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var bad := 0
	var lowest := INF
	var vs := cam.get_viewport().get_visible_rect().size
	for start in [TS.TOP_Y + 0.85, TS.TOP_Y - 0.15, TS.TOP_Y + 0.5]:
		ah.reset(start)
		var prev := absf(ah.h - ah.neutral())
		for k in 240:
			var s := Vector2(rng.randf_range(0.0, vs.x), rng.randf_range(0.0, vs.y))
			var ry := _ray(cam, s)
			var p := ah.step(DT, ry[0], ry[1], null, AutoHeight.NONE)
			lowest = minf(lowest, p.y)
			var d := absf(ah.h - ah.neutral())
			if d > prev + 1e-9:
				bad += 1
			prev = d
	_min_y = minf(_min_y, lowest)
	r.check("t014_g_no_ball_moves_only_to_neutral", bad == 0,
			"720 frames of random cursor jumps with no ball, from heights table +0.85 / -0.15 / +0.5 m: %d frames moved away from neutral; lowest bat %.3f m" % [bad, lowest])
	# A ball that drops below the table (floor) must not pull the bat below table - 0.2 m.
	var sim := BallSim.new(tuning)
	sim.launch(Vector3(0.3, TS.TOP_Y + 0.1, TS.HALF_L - 0.2), Vector3(0.0, -0.5, 4.0))
	ah.reset()
	var ry2 := _ray(cam, cam.unproject_position(Vector3(0.3, TS.TOP_Y - 0.3, TS.HALF_L + 0.6)))
	for k in 60:
		var p := ah.step(DT, ry2[0], ry2[1], sim, AutoHeight.INCOMING_BOUNCED)
		lowest = minf(lowest, p.y)
		sim.step(DT)
	_min_y = minf(_min_y, lowest)
	r.check("t014_g_never_below_table_minus_020", _min_y >= TS.TOP_Y - 0.2 - 1e-6,
			"lowest bat centre over every auto-mode run in this file (rallies, tunnelling, grid, a ball falling past the end line toward the floor): %.4f m (table %.2f, floor of the reach %.4f)" % [
			_min_y, TS.TOP_Y, TS.TOP_Y - 0.2])


# ---------------------------------------------------------------- h. spring

func test_h_spring_step(r) -> void:
	var tuning := Tuning.new()
	var x := 0.3
	var v := 0.0
	var t90 := -1.0
	var over := 0.0
	var dt := 1.0 / 240.0
	for k in 240:
		var st := AutoHeight.spring_step(x, v, tuning.auto_height_t90, dt)
		x = st.x
		v = st.y
		over = maxf(over, -x / 0.3)
		if t90 < 0.0 and absf(x) <= 0.03:
			t90 = (k + 1) * dt
	r.check("t014_h_spring", absf(t90 - tuning.auto_height_t90) <= 0.005 and over <= 1e-6,
			"0.3 m step: 90 %% after %.1f ms (dial %.0f ms), overshoot %.4f %%" % [t90 * 1000.0, tuning.auto_height_t90 * 1000.0, over * 100.0])


# ---------------------------------------------------------------- i. settings

func test_i_settings_height_mode(r) -> void:
	var path := "user://t014_test/settings.cfg"
	var a = GameConfigScript.new()
	var def: String = a.height_mode
	a.height_mode = "manual"
	var saved: bool = a.save_settings(path)
	var b = GameConfigScript.new()
	var loaded: bool = b.load_settings(path)
	var got: String = b.height_mode
	var cf := ConfigFile.new()
	cf.load(path)
	cf.set_value("settings", "height_mode", "sideways")
	cf.save(path)
	var c = GameConfigScript.new()
	c.load_settings(path)
	var sanitized: String = c.height_mode
	var d = GameConfigScript.new()
	d.apply_cmdline(PackedStringArray(["--height-mode=manual"]))
	r.check("t014_i_height_mode_setting", def == "auto" and saved and loaded and got == "manual" and sanitized == "auto" \
			and d.height_mode == "manual",
			"default %s; saved manual -> loaded %s (save %s, load %s); bad value -> %s; --height-mode=manual -> %s" % [
			def, got, saved, loaded, sanitized, d.height_mode])
	for n in [a, b, c, d]:
		n.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
