extends RefCounted
## T001 acceptance 1a-1i plus extra BallSim checks. Run via res://tests/run_all.gd.

const TS := preload("res://scripts/sim/table_spec.gd")
const SUB := BallSim.SUBSTEP
const TOP := TS.TOP_Y + TS.BALL_R ## ball-centre height when touching the table

## Test 1b/1c launch: 0.2 m above the table at the far end line, aimed down the table.
const DRIVE_POS := Vector3(0.0, TS.TOP_Y + 0.2, -TS.HALF_L)
const DRIVE_SPEED := 12.0
const DRIVE_PITCH_B := 3.0 ## degrees; flat drive that clears the net and lands on the near half
const DRIVE_PITCH_C := 4.5 ## degrees; topspin at 3 deg dives into the net, so 1c also runs here


static func _drive_vel(pitch_deg: float, speed: float = DRIVE_SPEED) -> Vector3:
	var p := deg_to_rad(pitch_deg)
	return Vector3(0.0, sin(p), cos(p)) * speed


## Flies a ball with frame step dt until its first contact. Returns {kind: "table"|"net"|
## "floor"|"plane"|"none", pos, vel, t, side}. "plane": no contact but the ball centre came
## down through table-top height (it went long or wide); pos is the interpolated crossing.
static func _first_contact(sim: BallSim, dt: float = SUB, max_t: float = 4.0) -> Dictionary:
	var t := 0.0
	var prev := sim.pos
	while t < max_t:
		var evs := sim.step(dt)
		t += dt
		if not evs.is_empty():
			var e: Dictionary = evs[0]
			return {"kind": e.type, "pos": e.pos, "vel": e.vel, "t": e.t, "side": e.get("side", -1)}
		if prev.y >= TOP and sim.pos.y < TOP:
			var f := (prev.y - TOP) / (prev.y - sim.pos.y)
			return {"kind": "plane", "pos": prev.lerp(sim.pos, f), "vel": sim.vel, "t": sim.get_time(), "side": -1}
		prev = sim.pos
	return {"kind": "none", "pos": sim.pos, "vel": sim.vel, "t": t, "side": -1}


static func _launch(p: Vector3, v: Vector3, w: Vector3 = Vector3.ZERO) -> BallSim:
	var s := BallSim.new()
	s.launch(p, v, w)
	return s


static func _fmt(c: Dictionary) -> String:
	return "%s z=%.3f x=%.3f" % [c.kind, c.pos.z, c.pos.x]


# 1a
func test_a_drop_rebound(r) -> void:
	var s := _launch(Vector3(0.0, TOP + 0.30, 0.5), Vector3.ZERO)
	var bounces := 0
	var apex := -1.0
	for i in int(3.0 / SUB):
		for e in s.step(SUB):
			if e.type == "table":
				bounces += 1
		if bounces == 1:
			apex = maxf(apex, s.pos.y - TOP)
		elif bounces >= 2:
			break
	r.check("a_drop_rebound_apex", apex >= 0.21 and apex <= 0.25,
			"drop 0.300 m -> first rebound apex %.4f m above table (window 0.21-0.25, real ~0.23)" % apex)


# 1b
func test_b_flat_drive(r) -> void:
	var s := _launch(DRIVE_POS, _drive_vel(DRIVE_PITCH_B))
	var c := _first_contact(s)
	var ok: bool = c.kind == "table" and c.side == TS.SIDE_PLAYER
	r.check("b_flat_drive_lands_near_half", ok,
			"12 m/s at %.1f deg from y=%.2f z=%.2f: %s side=%d, flight time %.4f s" % [
			DRIVE_PITCH_B, DRIVE_POS.y, DRIVE_POS.z, _fmt(c), c.side, c.t])


# 1c
func test_c_spin_changes_length(r) -> void:
	for pitch in [DRIVE_PITCH_B, DRIVE_PITCH_C]:
		var flat := _first_contact(_launch(DRIVE_POS, _drive_vel(pitch)))
		var top := _first_contact(_launch(DRIVE_POS, _drive_vel(pitch), Vector3(150, 0, 0)))
		var back := _first_contact(_launch(DRIVE_POS, _drive_vel(pitch), Vector3(-150, 0, 0)))
		var ok: bool = top.pos.z < flat.pos.z and back.pos.z > flat.pos.z
		r.check("c_spin_length_%.1fdeg" % pitch, ok,
				"first-contact z: topspin 150 rad/s %s | no spin %s | backspin 150 rad/s %s" % [
				_fmt(top), _fmt(flat), _fmt(back)])
		if pitch == DRIVE_PITCH_C:
			r.check("c_topspin_lands_on_table_4.5deg", top.kind == "table" and top.side == 0,
					"topspin first contact %s" % top.kind)


# 1d
func test_d_bounce_spin_kick(r) -> void:
	var p := Vector3(0.0, TOP + 0.05, 0.2)
	var v := Vector3(0.0, -3.0, 8.0)
	var top := _first_contact(_launch(p, v, Vector3(150, 0, 0)))
	var none := _first_contact(_launch(p, v))
	var back := _first_contact(_launch(p, v, Vector3(-150, 0, 0)))
	var ok: bool = top.kind == "table" and back.kind == "table" and top.vel.z > back.vel.z
	r.check("d_topspin_faster_after_bounce", ok,
			"in (0,-3,8) m/s; out vz: topspin %.3f (vy %.3f) | none %.3f (vy %.3f) | backspin %.3f (vy %.3f)" % [
			top.vel.z, top.vel.y, none.vel.z, none.vel.y, back.vel.z, back.vel.y])
	# Topspin stays lower (flatter exit angle) than backspin.
	var ang_top := rad_to_deg(atan2(top.vel.y, top.vel.z))
	var ang_back := rad_to_deg(atan2(back.vel.y, back.vel.z))
	r.check("d_topspin_lower_exit_angle", ang_top < ang_back,
			"exit angle topspin %.2f deg < backspin %.2f deg" % [ang_top, ang_back])


# 1e
func test_e_sidespin_curves(r) -> void:
	var v := _drive_vel(DRIVE_PITCH_C)
	var none := _first_contact(_launch(DRIVE_POS, v))
	var left := _first_contact(_launch(DRIVE_POS, v, Vector3(0, 150, 0)))
	var right := _first_contact(_launch(DRIVE_POS, v, Vector3(0, -150, 0)))
	var off_l: float = left.pos.x - none.pos.x
	var off_r: float = right.pos.x - none.pos.x
	r.check("e_sidespin_curves", off_l > 0.03 and off_r < -0.03,
			"spin.y=+150 -> lateral offset %+.3f m (expected +X), spin.y=-150 -> %+.3f m (expected -X), at z=%.2f" % [
			off_l, off_r, left.pos.z])


# 1f
func test_f_determinism(r) -> void:
	var v := _drive_vel(DRIVE_PITCH_B)
	var w := Vector3(60, 25, 0)
	var a := _launch(DRIVE_POS, v, w)
	var b := _launch(DRIVE_POS, v, w)
	for i in 120:
		a.step(1.0 / 60.0)
		b.step(1.0 / 60.0)
	r.check("f_bit_identical_repeat", a.pos == b.pos and a.vel == b.vel and a.spin == b.spin,
			"after 2 s: %s vs %s (ticks %d/%d)" % [a.pos, b.pos, a.ticks, b.ticks])
	var c := _launch(DRIVE_POS, v, w)
	for i in 288:
		c.step(1.0 / 144.0)
	var d := (a.pos - c.pos).length()
	r.check("f_substep_independent_60_vs_144", d <= 1e-6 and a.ticks == c.ticks,
			"after 2 s: dt=1/60 %s, dt=1/144 %s, |diff| = %.9f m, substeps %d/%d" % [a.pos, c.pos, d, a.ticks, c.ticks])
	# Odd frame times (not multiples of 1/240) still agree at a shared instant.
	var e := _launch(DRIVE_POS, v, w)
	var t := 0.0
	var k := 0
	var frames := [0.013, 0.021, 0.0071, 0.0167]
	while e.ticks < a.ticks:
		var dt: float = frames[k % frames.size()]
		dt = minf(dt, (a.ticks - e.ticks) * SUB)
		e.step(dt)
		k += 1
	var d2 := (a.pos - e.pos).length()
	r.check("f_substep_independent_jittery_frames", d2 <= 1e-6,
			"mixed 7-21 ms frames, %d frames: |diff| = %.9f m" % [k, d2])


# 1g
func test_g_net(r) -> void:
	var s := _launch(Vector3(0.0, TS.TOP_Y + 0.06, -0.8), Vector3(0.0, 0.5, 7.0))
	var net_ev := {}
	var max_z := -INF
	for i in 120:
		for e in s.step(1.0 / 60.0):
			if e.type == "net" and net_ev.is_empty():
				net_ev = e
		max_z = maxf(max_z, s.pos.z)
	r.check("g_net_event", not net_ev.is_empty() and net_ev.get("part", "") == "body",
			"net event %s" % [str(net_ev.get("part", "none")) + " at " + str(net_ev.get("pos", ""))])
	r.check("g_net_ball_stays_on_its_half", max_z < 0.0,
			"max ball-centre z over 2 s = %.4f (net plane z=0)" % max_z)


func test_g2_tape_roll_over(r) -> void:
	# Ball just clipping the top of the tape keeps going and drops on the other half.
	var s := _launch(Vector3(0.0, TS.NET_TOP_Y + 0.015, -0.06), Vector3(0.0, 0.0, 3.0))
	var evs: Array = []
	for i in 180:
		evs.append_array(s.step(1.0 / 60.0))
	var first_net: bool = evs.size() > 0 and evs[0].type == "net" and evs[0].part == "tape"
	var tbl := {}
	for e in evs:
		if e.type == "table":
			tbl = e
			break
	r.check("g2_tape_clip_rolls_over", first_net and not tbl.is_empty() and tbl.side == TS.SIDE_PLAYER,
			"events: %s; first table bounce side %s z=%.3f" % [
			", ".join(evs.map(func(e): return e.type + ("/" + e.part if e.has("part") else ""))),
			str(tbl.get("side", "none")), tbl.get("pos", Vector3.ZERO).z])


# 1h (negative check)
func test_h_resting_ball(r) -> void:
	var start := Vector3(0.3, TOP, 0.6)
	var s := _launch(start, Vector3.ZERO)
	var lo := INF
	var hi := -INF
	var drift := 0.0
	var evs := 0
	for i in 300:
		evs += s.step(1.0 / 60.0).size()
		lo = minf(lo, s.pos.y)
		hi = maxf(hi, s.pos.y)
		drift = maxf(drift, Vector2(s.pos.x - start.x, s.pos.z - start.z).length())
	var ok := lo >= TOP - 1e-6 and hi - lo <= 1e-6 and drift <= 1e-6 and evs == 0
	r.check("h_resting_ball_no_jitter_no_sink", ok,
			"5 s: min y %.7f max y %.7f (table contact y %.4f), y range %.9f, xz drift %.9f, events %d, resting_on='%s'" % [
			lo, hi, TOP, hi - lo, drift, evs, s.resting_on])


func test_h2_off_table_falls_to_floor(r) -> void:
	# Negative: a ball dropped just outside the side line must not bounce on the table.
	var s := _launch(Vector3(TS.HALF_W + 0.05, TOP + 0.3, 0.5), Vector3.ZERO)
	var kinds: Array = []
	for i in 120:
		for e in s.step(1.0 / 60.0):
			kinds.append(e.type)
	r.check("h2_off_table_no_table_event", not ("table" in kinds) and "floor" in kinds,
			"events: %s" % ", ".join(kinds))


# 1i
func test_i_predict_matches_step(r) -> void:
	var s := _launch(DRIVE_POS, _drive_vel(DRIVE_PITCH_C), Vector3(150, 30, 0))
	var pr := s.predict(3.0, "table")
	var p_ev: Dictionary = {}
	for e in pr.events:
		if e.type == "table":
			p_ev = e
			break
	var unchanged := s.ticks == 0 and s.pos == DRIVE_POS
	var c := _first_contact(s, 1.0 / 60.0)
	var d: float = (p_ev.pos - c.pos).length() if not p_ev.is_empty() else INF
	r.check("i_predict_matches_stepping", unchanged and c.kind == "table" and d <= 0.001,
			"predict landing %s t=%.4f, stepped (1/60 frames) %s t=%.4f, |diff| = %.9f m, sim untouched by predict: %s" % [
			p_ev.get("pos"), p_ev.get("t", -1.0), c.pos, c.t, d, unchanged])


func test_paddle_placeholder(r) -> void:
	# Ball coming at the player, blade facing the opponent and brushing upward -> topspin return.
	var s := _launch(Vector3(0.0, 1.0, 1.6), Vector3(0.0, 0.0, 8.0))
	var evs := s.apply_paddle_hit(Vector3(0.0, 1.0, 1.62), Vector3(0, 0, -1), Vector3(0.0, 3.0, -2.0))
	var ok: bool = evs.size() == 1 and evs[0].type == "paddle" and s.vel.z < 0.0 and s.spin.x < 0.0
	r.check("paddle_returns_ball_with_topspin", ok,
			"out vel %s spin %s (topspin for a -Z ball is spin.x < 0)" % [s.vel, s.spin])
	var again := s.apply_paddle_hit(Vector3(0.0, 1.0, 1.62), Vector3(0, 0, -1), Vector3(0.0, 3.0, -2.0))
	r.check("paddle_ignores_separating_ball", again.is_empty(), "second hit events %d" % again.size())


func test_speed_scale(r) -> void:
	var tun := preload("res://scripts/sim/tuning.gd").new()
	tun.speed_scale = 0.5
	var s := BallSim.new(tun)
	s.launch(DRIVE_POS, _drive_vel(DRIVE_PITCH_B))
	for i in 60:
		s.step(1.0 / 60.0)
	r.check("speed_scale_halves_sim_time", s.ticks == 120, "1 s real at speed_scale 0.5 -> %d substeps (%.3f s sim)" % [s.ticks, s.get_time()])
