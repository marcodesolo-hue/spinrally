extends RefCounted
## Stroke -> shot (T003). Turns a contact (ball state, offset from the blade centre) and the
## swipe (velocity in the hitting plane, turn) into the outgoing ball. Intent plus physics:
##   - swipe speed -> power -> horizontal ball speed (clamped arcade range), plus a share of
##     the incoming pace (rebound); a still bat blocks: incoming pace damped
##   - swipe direction -> aim: lateral angle -> target x; power -> depth on the opponent half
##   - swipe component up the surface -> topspin, down -> backspin; turn -> sidespin;
##     part of the incoming spin vector is carried through the contact
##   - the launch elevation is solved with BallSim.predict (ShotSolver) so the ball flies
##     through the real sim (drag, Magnus, bounces) to the target
##   - off-centre contact loses power and adds a deterministic landing error
##   - aim assist (tuning.aim_assist 0..1): when the unassisted shot misses the table, the
##     target is pulled back inside by up to aim_assist * assist_reach and re-solved, so shots
##     that would just miss land in; wild shots still miss.
## Preload it: const StrokeModel := preload("res://scripts/player/stroke_model.gd")

const TS := preload("res://scripts/sim/table_spec.gd")
const HitSurface := preload("res://scripts/player/hit_surface.gd")
const ShotSolver := preload("res://scripts/player/shot_solver.gd")
const Tuning := preload("res://scripts/sim/tuning.gd")

## Inward margin the assist aims for (m from the edges).
const ASSIST_MARGIN := 0.08
## Shortest assisted depth (m beyond the net).
const MIN_DEPTH := 0.3

var tuning: Tuning


func _init(p_tuning: Tuning) -> void:
	tuning = p_tuning


## contact: {pos, vel, spin, offset} (offset = in-plane distance ball centre to blade centre).
## swipe: SwipeTracker.fit() result.
## Returns {vel, spin, kind, power, quality, intended: Vector2, target: Vector2,
##          landing: Vector2, lands_in: bool, assisted: bool, speed_kmh, spin_label}.
func compute(contact: Dictionary, swipe: Dictionary) -> Dictionary:
	var p: Vector3 = contact.pos
	var v_in: Vector3 = contact.vel
	var w_in: Vector3 = contact.spin
	var sv: Vector2 = HitSurface.to_plane(swipe.get("vel", Vector3.ZERO))
	var su := sv.x # lateral (m/s, + = right)
	var sw := sv.y # along the surface (m/s, + = up and toward the net)
	var speed := sv.length()
	var in_h := Vector2(v_in.x, v_in.z).length()
	var rc := tuning.bat_radius + TS.BALL_R + tuning.bat_assist_radius
	var off: float = contact.get("offset", 0.0)
	var q := 1.0 - pow(clampf((off - 0.03) / maxf(0.01, rc - 0.03), 0.0, 1.0), 2.0)
	# Deterministic error direction from the contact point (no global RNG: replays match).
	var ex := sin(p.x * 1731.3 + p.y * 913.7 + p.z * 377.1)
	var ez := sin(p.x * 541.9 - p.y * 1277.3 + p.z * 829.3)
	var err := (1.0 - q) * tuning.offcentre_error

	var kind := ""
	var power := 0.0
	var vh := 0.0
	var top := 0.0 # rad/s, + = topspin
	var side := 0.0 # rad/s about +Y (+ curves a ball heading -Z to the left)
	var intended := Vector2.ZERO
	if speed < tuning.block_speed:
		kind = "block"
		vh = clampf(in_h * 0.55, 3.5, 7.5)
		top = 15.0
		intended = Vector2(p.x * 0.4 + ex * err, -(0.85 + ez * err * 0.6))
	else:
		power = clampf((speed - tuning.block_speed) / (tuning.swipe_full_speed - tuning.block_speed), 0.0, 1.25)
		power *= 0.8 + 0.2 * q
		vh = lerpf(tuning.shot_speed_min, tuning.shot_speed_max, power) + in_h * tuning.shot_rebound
		var ang := atan2(su, absf(sw) + 0.5)
		var depth := lerpf(0.6, 1.2, minf(power, 1.0)) + maxf(0.0, power - 1.0) * 0.8
		if sw >= 0.0:
			top = clampf(sw * tuning.topspin_gain + 30.0 * power, 0.0, 280.0)
			kind = "drive"
		else:
			top = -clampf(-sw * tuning.backspin_gain, 0.0, 200.0)
			depth -= 0.15
			vh *= 0.85
			kind = "chop"
		side = clampf(swipe.get("turn", 0.0) * tuning.sidespin_gain, -160.0, 160.0)
		intended = Vector2(p.x * 0.3 + tuning.aim_width * sin(ang) + ex * err,
				-(depth + ez * err * 0.7))

	# Outgoing spin: intent about the travel direction, plus the carried incoming spin.
	var spin_for := func(target: Vector2) -> Vector3:
		var hd := Vector2(target.x - p.x, target.y - p.z).normalized()
		var d3 := Vector3(hd.x, 0.0, hd.y)
		return Vector3.UP.cross(d3) * top + Vector3(0.0, side, 0.0) + w_in * tuning.spin_carry

	var a: float = clampf(tuning.aim_assist, 0.0, 1.0)
	var target := intended
	# A target off the table is a known miss: the assist pulls it back by up to
	# a * assist_reach before solving (so most assisted strokes cost one solve).
	if a > 0.0 and not ShotSolver.lands_in(intended, TS.SIDE_OPPONENT):
		var reach: float = a * tuning.assist_reach
		var inside := Vector2(
				clampf(intended.x, -TS.HALF_W + ASSIST_MARGIN, TS.HALF_W - ASSIST_MARGIN),
				clampf(intended.y, -TS.HALF_L + ASSIST_MARGIN, -MIN_DEPTH))
		var delta := inside - intended
		target = intended + (delta if delta.length() <= reach else delta.normalized() * reach)
	var spin: Vector3 = spin_for.call(target)
	var shot := ShotSolver.solve(tuning, p, target, vh, spin)
	if not _good(shot) and a > 0.0 and ShotSolver.lands_in(target, TS.SIDE_OPPONENT):
		# The target is in but the ball cannot get there (net, too steep from a low contact):
		# try a little longer, then also a little slower, within the assist budget.
		var t3 := target + Vector2(0, -0.15 * a)
		for k in [1.0, 1.0 - 0.15 * a]:
			var s2 := ShotSolver.solve(tuning, p, t3, vh * float(k), spin_for.call(t3))
			if _good(s2):
				shot = s2
				target = t3
				spin = spin_for.call(t3)
				break
	var assisted: bool = _good(shot) and not target.is_equal_approx(intended)
	var v: Vector3 = shot.vel
	var landing: Vector2 = shot.landing
	return {
		"vel": v, "spin": spin, "kind": kind, "power": power, "quality": q,
		"intended": intended, "target": target, "landing": landing,
		"lands_in": _good(shot), "assisted": assisted,
		"speed_kmh": v.length() * 3.6, "spin_label": spin_label(kind, top, side),
	}


## Serve (T004): toss-and-strike. The ball must bounce on the server's own half first, so the
## stroke is lower, shorter and slower than a drive: swipe speed -> power -> serve length (first
## bounce further back and second bounce deeper for more power); swipe direction -> lateral aim;
## up/down/curve -> top/back/sidespin at reduced gains. The two-bounce trajectory is solved
## through the real sim (ShotSolver.solve_serve). Aim assist pulls an off-table target back in
## (same budget as drives) and, if the solve still fails, tries a shorter and a longer serve.
## A swipe slower than block_speed is no serve: returns {whiff: true} (the toss is caught).
## contact: {pos, vel, spin, offset}; swipe: SwipeTracker.fit(). side: the server's half.
## Returns {vel, spin, kind: "serve", power, quality, intended, target, first: Vector2,
##          landing: Vector2, lands_in, assisted, speed_kmh, spin_label, whiff: false}.
func compute_serve(contact: Dictionary, swipe: Dictionary, side: int = TS.SIDE_PLAYER) -> Dictionary:
	var p: Vector3 = contact.pos
	var sv: Vector2 = HitSurface.to_plane(swipe.get("vel", Vector3.ZERO))
	var speed := sv.length()
	if speed < tuning.block_speed:
		return {"whiff": true, "kind": "serve"}
	var su := sv.x
	var sw := sv.y
	var rc := tuning.bat_radius + TS.BALL_R + tuning.bat_assist_radius
	var off: float = contact.get("offset", 0.0)
	var q := 1.0 - pow(clampf((off - 0.03) / maxf(0.01, rc - 0.03), 0.0, 1.0), 2.0)
	var ex := sin(p.x * 1731.3 + p.y * 913.7 + p.z * 377.1)
	var ez := sin(p.x * 541.9 - p.y * 1277.3 + p.z * 829.3)
	var err := (1.0 - q) * tuning.offcentre_error
	var power := clampf((speed - tuning.block_speed) / (tuning.swipe_full_speed - tuning.block_speed), 0.0, 1.25)
	power *= 0.8 + 0.2 * q
	var pw := minf(power, 1.0)
	var top := 0.0
	if sw >= 0.0:
		top = clampf(sw * tuning.topspin_gain * tuning.serve_spin_scale, 0.0, 160.0)
	else:
		top = -clampf(-sw * tuning.backspin_gain * tuning.serve_spin_scale, 0.0, 160.0)
	var side_spin := clampf(swipe.get("turn", 0.0) * tuning.sidespin_gain * tuning.serve_spin_scale, -120.0, 120.0)
	var ang := atan2(su, absf(sw) + 0.5)
	var fwd := -1.0 if side == TS.SIDE_PLAYER else 1.0 # toward the receiver, along z
	var depth := lerpf(tuning.serve_depth_min, tuning.serve_depth_max, pw) + maxf(0.0, power - 1.0) * 0.6
	var intended := Vector2(p.x * 0.3 + tuning.aim_width * 0.8 * sin(ang) + ex * err,
			fwd * (depth + ez * err * 0.7))
	var a: float = clampf(tuning.aim_assist, 0.0, 1.0)
	var target := intended
	if a > 0.0 and not ShotSolver.lands_in(intended, 1 - side):
		var reach: float = a * tuning.assist_reach
		var inside := Vector2(clampf(intended.x, -TS.HALF_W + ASSIST_MARGIN, TS.HALF_W - ASSIST_MARGIN),
				fwd * clampf(absf(intended.y), MIN_DEPTH, TS.HALF_L - ASSIST_MARGIN))
		if TS.side_of_z(intended.y) == side:
			inside.y = fwd * MIN_DEPTH
		var delta := inside - intended
		target = intended + (delta if delta.length() <= reach else delta.normalized() * reach)
	# First bounce on the own half: further back (toward the server's end) for longer serves,
	# never behind the contact point.
	var first_depth := lerpf(tuning.serve_first_min, tuning.serve_first_max, pw)
	first_depth = minf(first_depth, absf(p.z) - 0.12)
	var first_z := -fwd * maxf(0.2, first_depth)
	var spin_for := func(t: Vector2) -> Vector3:
		var hd := Vector2(t.x - p.x, t.y - p.z).normalized()
		var d3 := Vector3(hd.x, 0.0, hd.y)
		return Vector3.UP.cross(d3) * top + Vector3(0.0, side_spin * -fwd, 0.0)
	var spin: Vector3 = spin_for.call(target)
	var shot := ShotSolver.solve_serve(tuning, p, first_z, target, spin)
	if not shot.ok and a > 0.0 and ShotSolver.lands_in(target, 1 - side):
		for k in [[0.75, 0.0], [1.0, -0.15 * a], [0.75, 0.15 * a]]:
			var fz := -fwd * maxf(0.2, absf(first_z) * float(k[0]))
			var t2 := target + Vector2(0.0, fwd * float(k[1]))
			var s2 := ShotSolver.solve_serve(tuning, p, fz, t2, spin_for.call(t2))
			if s2.ok:
				shot = s2
				target = t2
				first_z = fz
				spin = spin_for.call(t2)
				break
	var v: Vector3 = shot.vel
	var top_label := top
	return {
		"vel": v, "spin": spin, "kind": "serve", "power": power, "quality": q,
		"intended": intended, "target": target, "first": shot.first, "landing": shot.landing,
		"lands_in": shot.ok, "assisted": shot.ok and not target.is_equal_approx(intended),
		"speed_kmh": v.length() * 3.6, "spin_label": spin_label("serve", top_label, side_spin),
		"whiff": false,
	}


func _good(shot: Dictionary) -> bool:
	return shot.type == "table" and ShotSolver.lands_in(shot.landing, TS.SIDE_OPPONENT)


static func spin_label(kind: String, top: float, side: float) -> String:
	if kind == "block":
		return "BLOCK"
	if absf(side) > 60.0 and absf(side) > absf(top) * 0.6:
		return "SIDESPIN"
	if top > 70.0:
		return "TOPSPIN"
	if top < -40.0:
		return "BACKSPIN"
	return "FLAT"
