extends RefCounted
## Launch solver (T003) on top of BallSim.predict(): finds the vertical speed (bisection) and
## the yaw (fixed-point on the lateral miss, so sidespin curve is compensated) that make a ball
## launched from p with horizontal speed vh and spin w land first at target (x, z). Used by the
## stroke model (player -> opponent half) and the ball machine (machine -> player half).
## Preload it: const ShotSolver := preload("res://scripts/player/shot_solver.gd")

const TS := preload("res://scripts/sim/table_spec.gd")

const MAX_T := 2.5
## T010 stroke solve: sim budget and convergence (depth along the shot, lateral) in metres.
const MAX_SOLVE_SIMS := 12
const DEPTH_TOL := 0.003
const SIDE_TOL := 0.006
## Lean sims run (first_contact + serve_path + first_contact_any), for the T010 bench.
static var sims_run := 0
static var debug := false
## Serve solves that fell back to the grid search (T010 bench).
static var serve_fallbacks := 0
## T010 serve solve: sim budget and convergence (m).
const SERVE_MAX_SIMS := 16
const SERVE_DEPTH_TOL := 0.0012
const SERVE_SIDE_TOL := 0.0015
const SERVE_FIRST_TOL := 0.03


## First contact of a launch, as a progress along the shot (m from the launch point along the
## travel direction). Returns {progress, x, z, type, side, t}. Net body or own-half bounce =
## short (progress -1); a net-cord clip keeps flying; no contact within MAX_T = very long
## (+100). Lean loop over BallSim substeps (no trace arrays): the stroke solve runs it ~50
## times per hit. Early outs: below the table top the next contact can only be the floor
## (reported where the ball drops below table height); far past the table = long.
static func first_contact(tuning, p: Vector3, v: Vector3, w: Vector3, dir_sign: float) -> Dictionary:
	sims_run += 1
	var sim := BallSim.new(tuning)
	sim.launch(p, v, w)
	var out := {"progress": 100.0, "x": 0.0, "z": 0.0, "type": "none", "side": -1, "t": MAX_T}
	var evs: Array = []
	var n := int(MAX_T / BallSim.SUBSTEP)
	var own := TS.side_of_z(p.z)
	# T010: free flight is integrated here on locals (BallSim._substep's exact float operations,
	# in the same order: bit-identical, see _lean_substep); near a collider the state is handed
	# to the real _substep() and read back.
	const H := BallSim.SUBSTEP
	var gvec := Vector3(0.0, -BallSim.G * float(tuning.gravity_scale), 0.0)
	var drag: float = tuning.drag
	var magnus: float = tuning.magnus
	var decay: float = tuning.spin_decay
	var q := p
	var vel := v
	var spin := w
	var ticks := 0
	for i in n:
		var vs := vel.length()
		var v2 := vel + (gvec - vel * (drag * vs) + spin.cross(vel) * magnus) * H
		var q2 := q + v2 * H
		var m := v2.length() * H + TS.BALL_R + 0.01
		var ylo := minf(q.y, q2.y)
		var az := minf(absf(q.z), absf(q2.z))
		if ylo < m or (az < m and ylo < TS.NET_TOP_Y + m) \
				or (minf(absf(q.x), absf(q2.x)) < TS.HALF_W + m and az < TS.HALF_L + m
					and ylo < TS.TOP_Y + m and maxf(q.y, q2.y) > TS.TOP_Y - TS.TOP_THICKNESS - m) \
				or sim.resting_on != "":
			sim.pos = q
			sim.vel = vel
			sim.spin = spin
			sim.ticks = ticks
			sim._substep(evs)
			q = sim.pos
			vel = sim.vel
			spin = sim.spin
			ticks = sim.ticks
		else:
			ticks += 1
			vel = v2
			spin *= 1.0 - decay * H
			q = q2
		if not evs.is_empty():
			var ev: Dictionary = evs[0]
			evs.clear()
			if ev.type == "net" and ev.part == "tape":
				continue
			out.type = ev.type
			out.x = ev.pos.x
			out.z = ev.pos.z
			out.t = ev.t
			out.side = ev.get("side", -1)
			if ev.type == "net":
				out.progress = -1.0
			elif ev.type == "table" and TS.side_of_z(ev.pos.z) == own and absf(p.z) > 0.05:
				out.progress = -1.0 # dropped onto its own half
			else:
				out.progress = (ev.pos.z - p.z) * dir_sign
			return out
		if q.y < TS.TOP_Y - 0.03 and vel.y < 0.0 and (q.z - p.z) * dir_sign > 0.3:
			out.type = "floor"
			out.x = q.x
			out.z = q.z
			out.t = ticks * H
			out.progress = (q.z - p.z) * dir_sign
			return out
		if (q.z - p.z) * dir_sign > 6.0:
			out.progress = 100.0
			out.t = ticks * H
			return out
		# T010: past the far end of the table, above it and still travelling away: it can only
		# come down on the floor. Extrapolate ballistically to the floor test height instead of
		# simulating a lob for up to 2 s (same progress, to a few cm, and smooth for the solver).
		if q.z * dir_sign > TS.HALF_L + 0.06 and vel.z * dir_sign > 0.0 and q.y > TS.TOP_Y:
			var g: float = -gvec.y
			var tfall := (vel.y + sqrt(vel.y * vel.y + 2.0 * g * (q.y - TS.TOP_Y + 0.03))) / g
			out.type = "floor"
			out.x = q.x + vel.x * tfall
			out.z = q.z + vel.z * tfall
			out.t = ticks * H + tfall
			out.progress = (out.z - p.z) * dir_sign
			return out
	return out


## Solves the launch. target is (x, z) on the table. Returns {vel, landing: Vector2, type,
## side, ok (landed on the target's half within 3 cm of the target depth), t}.
static func solve(tuning, p: Vector3, target: Vector2, vh: float, w: Vector3,
		vy_lo: float = -4.0, vy_hi: float = 7.0, _iters: int = 13) -> Dictionary:
	var dir_sign := signf(target.y - p.z)
	if dir_sign == 0.0:
		dir_sign = -1.0
	var want := (target.y - p.z) * dir_sign
	var aim_x := target.x
	var best := {}
	# First bracket: +-1.5 m/s around a ballistic estimate (gravity + Magnus from the topspin
	# component, flight time stretched for drag); the full bracket if the answer sits on its edge.
	var hd0 := Vector2(target.x - p.x, target.y - p.z)
	var dist := hd0.length()
	var d3 := Vector3(hd0.x, 0.0, hd0.y) / maxf(dist, 1e-6)
	var top := w.dot(Vector3.UP.cross(d3))
	var tf: float = dist / maxf(vh, 0.5) * (1.0 + 0.5 * tuning.drag * dist)
	var g_eff: float = BallSim.G * tuning.gravity_scale + tuning.magnus * top * vh
	var vy_est: float = (TS.TOP_Y + TS.BALL_R - p.y + 0.5 * g_eff * tf * tf) / maxf(tf, 0.05)
	# T010: safeguarded Newton / secant on vy (was: bisection, ~30 sims, up to 10 ms per stroke),
	# with the yaw re-aimed for the lateral miss after every sim. Each sim either converges
	# (depth within DEPTH_TOL, side within SIDE_TOL), narrows the bracket [lo, hi] (lo = known
	# short, hi = known long), and proposes the next vy: secant through the last two smooth
	# landings, else Newton with the analytic slope d(progress)/d(vy) = v_along * tf / (g tf - vy)
	# of a ballistic arc, else a fixed step out of a net / own-half / no-contact result; a proposal
	# outside the bracket is replaced by its midpoint. Typically 3-5 sims.
	var lo := vy_lo
	var hi := vy_hi
	var vy := clampf(vy_est, vy_lo, vy_hi)
	var prev_vy := NAN
	var prev_err := NAN
	var prev_aim := NAN
	var prev_x := NAN
	var best_score := INF
	# Off the table sideways = a miss whatever its exact x: converge on depth only (T003 rule:
	# the yaw is only re-aimed after table landings).
	var target_on := absf(target.x) <= TS.HALF_W
	var along := vh * absf(Vector2(target.x - p.x, target.y - p.z).normalized().y)
	for it in MAX_SOLVE_SIMS:
		var hd := Vector2(aim_x - p.x, target.y - p.z).normalized()
		var v := Vector3(hd.x * vh, vy, hd.y * vh)
		var r := first_contact(tuning, p, v, w, dir_sign)
		var smooth: bool = r.progress > -0.5 and r.progress < 99.0
		var err: float = r.progress - want
		var on_table: bool = r.type == "table"
		if debug:
			print("  it %d vy %.4f aim %.4f -> %s prog %.4f (want %.4f) x %.4f lo %.3f hi %.3f t %.3f" % [it, vy, aim_x, r.type, r.progress, want, r.x, lo, hi, r.t])
		# Closest smooth landing (table or floor) wins: a target off the table must come back as
		# the miss it is, never as some other iterate that happened to land in.
		var score := absf(err) + absf(r.x - target.x) * 0.5 if smooth else 1000.0 + absf(err)
		if score < best_score:
			best_score = score
			best = {"vel": v, "landing": Vector2(r.x, r.z), "type": r.type, "side": r.side, "t": r.t,
					"ok": on_table and r.side == TS.side_of_z(target.y)
							and absf(r.z - target.y) < 0.03}
		if smooth and absf(err) < DEPTH_TOL and (absf(r.x - target.x) < SIDE_TOL or not target_on):
			break
		if r.progress < want:
			lo = maxf(lo, vy)
		else:
			hi = minf(hi, vy)
		if hi - lo < 1e-4:
			break
		var nxt := NAN
		if smooth and not is_nan(prev_err) and absf(vy - prev_vy) > 1e-6:
			var slope := (err - prev_err) / (vy - prev_vy)
			if slope > 1e-3:
				nxt = vy - err / slope
		if is_nan(nxt) and smooth:
			var tr: float = maxf(float(r.t), 0.05)
			var slope_a := along * tr / maxf(g_eff * tr - vy, 0.3)
			nxt = vy - err / maxf(slope_a, 0.05)
		var bracketed := lo > vy_lo and hi < vy_hi
		if not is_nan(nxt) and not bracketed:
			nxt = clampf(nxt, vy - 0.4, vy + 0.4) # trust region until both sides are known
		if is_nan(nxt):
			nxt = 0.5 * (lo + hi) if bracketed else vy + (0.4 if r.progress < want else -0.6)
		if not (nxt > lo and nxt < hi):
			nxt = 0.5 * (lo + hi)
		if smooth:
			prev_vy = vy
			prev_err = err
		vy = nxt
		if on_table and r.progress > 0.2:
			# Lateral: secant on (aim_x -> landing x projected to the wanted depth along the line
			# from the contact, so iterates of different depth compare), slope clamped to
			# [0.4, 2.5] (sidespin curve and the yaw-depth coupling make it differ from 1).
			var xw: float = p.x + (r.x - p.x) * want / r.progress
			var kx := 1.0
			if not is_nan(prev_aim) and absf(aim_x - prev_aim) > 1e-4:
				kx = clampf((xw - prev_x) / (aim_x - prev_aim), 0.4, 2.5)
			prev_aim = aim_x
			prev_x = xw
			var step := clampf((target.x - xw) / kx, -0.3, 0.3)
			aim_x = clampf(aim_x + step, target.x - 1.0, target.x + 1.0)
	return best


static func _bisect(tuning, p: Vector3, hd: Vector2, vh: float, w: Vector3, dir_sign: float,
		want: float, lo: float, hi: float, steps: int) -> float:
	for k in steps:
		var vy := 0.5 * (lo + hi)
		var rk := first_contact(tuning, p, Vector3(hd.x * vh, vy, hd.y * vh), w, dir_sign)
		if rk.progress < want:
			lo = vy
		else:
			hi = vy
	return 0.5 * (lo + hi)


## True when a landing point is inside the given half (with an inward margin).
static func lands_in(landing: Vector2, side: int, margin: float = 0.0) -> bool:
	if TS.side_of_z(landing.y) != side:
		return false
	return absf(landing.x) <= TS.HALF_W - margin and absf(landing.y) <= TS.HALF_L - margin


# ---------------------------------------------------------------- serves (T004)

## The first two contacts of a serve launched from p (lean substep loop). Returns
## {first: {type, x, z, side}, second: {type, x, z, side}, tape: bool, t2}. A first contact
## that is not a table bounce on the server's half leaves second.type = "none".
static func serve_path(tuning, p: Vector3, v: Vector3, w: Vector3, max_t: float = 2.0) -> Dictionary:
	sims_run += 1
	var sim := BallSim.new(tuning)
	sim.launch(p, v, w)
	var out := {"first": {"type": "none", "x": 0.0, "z": 0.0, "side": -1},
			"second": {"type": "none", "x": 0.0, "z": 0.0, "side": -1}, "tape": false, "t2": 0.0}
	var evs: Array = []
	var got := 0
	var n := int(max_t / BallSim.SUBSTEP)
	# T010: inline free flight as in first_contact (bit-identical to BallSim._substep).
	const H := BallSim.SUBSTEP
	var gvec := Vector3(0.0, -BallSim.G * float(tuning.gravity_scale), 0.0)
	var drag: float = tuning.drag
	var magnus: float = tuning.magnus
	var decay: float = tuning.spin_decay
	var q := p
	var vel := v
	var spin := w
	var ticks := 0
	for i in n:
		var vs := vel.length()
		var v2 := vel + (gvec - vel * (drag * vs) + spin.cross(vel) * magnus) * H
		var q2 := q + v2 * H
		var m := v2.length() * H + TS.BALL_R + 0.01
		var ylo := minf(q.y, q2.y)
		var az := minf(absf(q.z), absf(q2.z))
		if ylo < m or (az < m and ylo < TS.NET_TOP_Y + m) \
				or (minf(absf(q.x), absf(q2.x)) < TS.HALF_W + m and az < TS.HALF_L + m
					and ylo < TS.TOP_Y + m and maxf(q.y, q2.y) > TS.TOP_Y - TS.TOP_THICKNESS - m) \
				or sim.resting_on != "":
			sim.pos = q
			sim.vel = vel
			sim.spin = spin
			sim.ticks = ticks
			sim._substep(evs)
			q = sim.pos
			vel = sim.vel
			spin = sim.spin
			ticks = sim.ticks
		else:
			ticks += 1
			vel = v2
			spin *= 1.0 - decay * H
			q = q2
		if evs.is_empty():
			if got == 1 and q.y < TS.TOP_Y - 0.03 and vel.y < 0.0:
				out.second = {"type": "floor", "x": q.x, "z": q.z, "side": -1}
				out.t2 = ticks * H
				return out
			continue
		var ev: Dictionary = evs[0]
		evs.clear()
		if ev.type == "net" and ev.part == "tape":
			out.tape = true
			continue
		var c := {"type": ev.type, "x": ev.pos.x, "z": ev.pos.z, "side": ev.get("side", -1)}
		if got == 0:
			out.first = c
			got = 1
			if ev.type != "table":
				return out
		else:
			out.second = c
			out.t2 = ev.t
			return out
	return out


## Solves a serve from p: first bounce at depth first_z on the server's own half (on the line
## toward the target), second bounce at target (x, z) on the receiver's half, with spin w.
## The second bounce is not monotonic in the horizontal speed (slow serves lob over the net,
## medium ones with a first bounce near the net hit it), so the speed is first sampled on a
## coarse grid over [vh_lo, vh_hi] (for each speed the vertical speed is bisected so the first
## bounce lands at first_z), then bisected inside the first grid interval whose ends are both
## valid and straddle the target depth (else the valid sample closest to it is kept). The yaw
## is then re-aimed once for the lateral miss (sidespin).
## Returns {vel, first: Vector2, landing: Vector2 (second contact), type (second contact type),
## ok (second contact is a table bounce on the receiver's half, in, within 5 cm of the target
## depth, no net touch), tape}.
static func solve_serve(tuning, p: Vector3, first_z: float, target: Vector2, w: Vector3,
		vh_lo: float = 2.0, vh_hi: float = 9.5) -> Dictionary:
	var r := _solve_serve_newton(tuning, p, first_z, target, w, vh_lo, vh_hi)
	if r.ok:
		return r
	serve_fallbacks += 1
	return _solve_serve_grid(tuning, p, first_z, target, w, vh_lo, vh_hi)


## T010 serve solve: nested safeguarded secants (the T004 grid solve's structure with root
## finding instead of sampling). Outer: vh for the second bounce depth (bracketed: a net / own-
## half second contact counts as short); inner (_serve_vy): vy for the first bounce at first_z,
## warm-started from the previous outer step. The yaw is re-aimed by a secant on the second
## bounce's x. Converged when the second bounce is within SERVE_DEPTH_TOL / SERVE_SIDE_TOL of
## the target. ~5 path sims + ~12 short first-bounce sims (the grid solve: 176 sims).
## Returns the solve_serve() dictionary; ok false hands over to the grid solve.
static func _solve_serve_newton(tuning, p: Vector3, first_z: float, target: Vector2, w: Vector3,
		vh_lo: float, vh_hi: float) -> Dictionary:
	var own := TS.side_of_z(p.z)
	var dir_sign := -1.0 if own == TS.SIDE_PLAYER else 1.0
	var want1 := (first_z - p.z) * dir_sign
	var want2 := (target.y - p.z) * dir_sign
	var aim_x := target.x
	var hd := Vector2(aim_x - p.x, target.y - p.z).normalized()
	var u := _serve_guess(tuning, p, hd, want1, want2, vh_lo, vh_hi)
	var vh := u.x
	var vy := u.y
	var lo := vh_lo
	var hi := vh_hi
	var prev_vh := NAN
	var prev_g := NAN
	var prev_aim := NAN
	var prev_x := NAN
	var best := {}
	var best_err := INF
	var vy_slope := NAN
	for it in SERVE_MAX_SIMS:
		var iv := _serve_vy(tuning, p, hd, vh, vy, w, dir_sign, want1, vy_slope)
		vy = iv.x
		vy_slope = iv.y
		var v := Vector3(hd.x * vh, vy, hd.y * vh)
		var path := serve_path(tuning, p, v, w)
		var f1: Dictionary = path.first
		var sec: Dictionary = path.second
		var prog := 100.0
		if f1.type != "table" or f1.side != own:
			prog = -1.0
		elif sec.type == "net" or (sec.type == "table" and sec.side == own):
			prog = -1.0
		elif sec.type == "table" or sec.type == "floor":
			prog = (float(sec.z) - p.z) * dir_sign
		var smooth := prog > -0.5 and prog < 99.0
		var gerr := prog - want2
		if debug:
			print("  sv it %d vh %.4f vy %.4f aim %.4f -> %s %s prog %.4f (want %.4f) x %s tape %s" % [
					it, vh, vy, aim_x, f1.type, sec.type, prog, want2, sec.x, path.tape])
		var shape_ok: bool = smooth and sec.type == "table" and not path.tape
		var err := absf(gerr) + absf(target.x - float(sec.x)) * 0.5 if shape_ok else 1000.0 + absf(gerr)
		if err < best_err:
			best_err = err
			best = {"vel": v, "path": path}
		if shape_ok and absf(gerr) < SERVE_DEPTH_TOL and absf(target.x - float(sec.x)) < SERVE_SIDE_TOL:
			break
		if prog < want2:
			lo = maxf(lo, vh)
		else:
			hi = minf(hi, vh)
		if hi - lo < 1e-4:
			break
		var nxt := NAN
		if smooth and not is_nan(prev_g) and absf(vh - prev_vh) > 1e-6:
			var slope := (gerr - prev_g) / (vh - prev_vh)
			if slope > 1e-3:
				nxt = vh - gerr / slope
		if is_nan(nxt) and smooth:
			nxt = vh - gerr / 0.35 # typical d(second depth)/d(vh) with the first bounce held
		if is_nan(nxt):
			nxt = vh + (0.6 if prog < want2 else -0.6)
		if not (nxt > lo and nxt < hi):
			nxt = 0.5 * (lo + hi)
		if smooth:
			prev_vh = vh
			prev_g = gerr
			var kx := 1.0
			if not is_nan(prev_aim) and absf(aim_x - prev_aim) > 1e-4:
				kx = clampf((float(sec.x) - prev_x) / (aim_x - prev_aim), 0.4, 2.5)
			prev_aim = aim_x
			prev_x = float(sec.x)
			aim_x = clampf(aim_x + (target.x - float(sec.x)) / kx, target.x - 1.0, target.x + 1.0)
			hd = Vector2(aim_x - p.x, target.y - p.z).normalized()
		vh = nxt
	if best.is_empty():
		return {"ok": false}
	var pth: Dictionary = best.path
	var sec2: Dictionary = pth.second
	var ok: bool = pth.first.type == "table" and pth.first.side == own \
			and sec2.type == "table" and sec2.side == 1 - own and not pth.tape \
			and lands_in(Vector2(sec2.x, sec2.z), 1 - own) and absf(float(sec2.z) - target.y) < 0.05
	return {"vel": best.vel, "first": Vector2(pth.first.x, pth.first.z),
			"landing": Vector2(sec2.x, sec2.z), "type": sec2.type, "ok": ok, "tape": pth.tape}


## Inner serve solve: vy so that the first bounce lands want1 along the serve (secant from the
## warm start vy0, bracketed in [-5, 2.5] like the grid solve's bisection). slope0 is the last
## d(progress)/d(vy) (NAN = estimate). Returns (vy, slope).
static func _serve_vy(tuning, p: Vector3, hd: Vector2, vh: float, vy0: float, w: Vector3,
		dir_sign: float, want1: float, slope0: float) -> Vector2:
	var lo := -5.0
	var hi := 2.5
	var vy := clampf(vy0, lo + 0.01, hi - 0.01)
	var slope := slope0 if not is_nan(slope0) else 0.25
	var prev_vy := NAN
	var prev_e := NAN
	for k in 6:
		var fc := first_contact_any(tuning, p, Vector3(hd.x * vh, vy, hd.y * vh), w, dir_sign)
		var e := fc - want1
		if absf(e) < 0.004:
			break
		if fc < want1:
			lo = maxf(lo, vy)
		else:
			hi = minf(hi, vy)
		if not is_nan(prev_e) and absf(vy - prev_vy) > 1e-6 and fc < 99.0:
			var sl := (e - prev_e) / (vy - prev_vy)
			if sl > 1e-3:
				slope = sl
		var nxt := vy - e / slope if fc < 99.0 else 0.5 * (lo + hi)
		if not (nxt > lo and nxt < hi):
			nxt = 0.5 * (lo + hi)
		if fc < 99.0:
			prev_vy = vy
			prev_e = e
		vy = nxt
	return Vector2(vy, slope)


## Analytic two-arc guess for (vh, vy): no drag or Magnus, first arc from p to the first
## bounce, restitution bounce, second arc to the second bounce; vh by bisection on that model.
static func _serve_guess(tuning, p: Vector3, hd: Vector2, want1: float, want2: float,
		vh_lo: float, vh_hi: float) -> Vector2:
	var g: float = BallSim.G * tuning.gravity_scale
	var e: float = tuning.restitution
	var c := maxf(absf(hd.y), 0.3)
	var h := p.y - (TS.TOP_Y + TS.BALL_R)
	var lo := vh_lo
	var hi := vh_hi
	var vy := 0.0
	for k in 30:
		var vh := 0.5 * (lo + hi)
		var vz := vh * c
		var t1 := want1 / vz
		vy = (0.5 * g * t1 * t1 - h) / t1
		var vy_up := -e * (vy - g * t1)
		var d2 := vz * 0.92 * 2.0 * vy_up / g
		if want1 + d2 < want2:
			lo = vh
		else:
			hi = vh
	var vh_f := 0.5 * (lo + hi)
	var t1f := want1 / (vh_f * c)
	return Vector2(vh_f, (0.5 * g * t1f * t1f - h) / t1f)


## The T004 grid solve (kept as the fallback when Newton does not converge).
static func _solve_serve_grid(tuning, p: Vector3, first_z: float, target: Vector2, w: Vector3,
		vh_lo: float = 2.0, vh_hi: float = 9.5) -> Dictionary:
	var own := TS.side_of_z(p.z)
	var dir_sign := -1.0 if own == TS.SIDE_PLAYER else 1.0
	var want2 := (target.y - p.z) * dir_sign
	var aim_x := target.x
	var best := {}
	const GRID := 8
	for it in 2:
		var hd := Vector2(aim_x - p.x, target.y - p.z).normalized()
		var samples := []
		for g in GRID + 1:
			var vh := lerpf(vh_lo, vh_hi, float(g) / GRID)
			samples.append(_serve_at(tuning, p, hd, vh, first_z, w, dir_sign))
		var pick: Dictionary = {}
		for g in GRID:
			var a: Dictionary = samples[g]
			var b: Dictionary = samples[g + 1]
			# A net / own-half second contact (progress -1) counts as short, so the interval
			# from the net to the first serve that clears it is bracketed too.
			if a.progress2 < 99.0 and b.progress2 < 99.0 and (a.progress2 > 0.0 or b.progress2 > 0.0) \
					and (a.progress2 - want2) * (b.progress2 - want2) <= 0.0:
				var lo: float = a.vh
				var hi: float = b.vh
				var rising: bool = b.progress2 >= a.progress2
				var err := INF
				for k in 7:
					var m := _serve_at(tuning, p, hd, 0.5 * (lo + hi), first_z, w, dir_sign)
					if m.progress2 > 0.0 and absf(m.progress2 - want2) < err:
						err = absf(m.progress2 - want2)
						pick = m
					if (m.progress2 < want2) == rising:
						lo = m.vh
					else:
						hi = m.vh
				if pick.is_empty():
					pick = b if b.progress2 > 0.0 else a
				break
		if pick.is_empty():
			var err := INF
			for sm in samples:
				if sm.progress2 > 0.0 and sm.progress2 < 99.0 and absf(sm.progress2 - want2) < err:
					err = absf(sm.progress2 - want2)
					pick = sm
		if pick.is_empty():
			pick = samples[GRID / 2]
		best = pick
		var sec: Dictionary = pick.path.second
		if sec.type != "table" or absf(float(sec.x) - target.x) < 0.02:
			break
		aim_x += (target.x - float(sec.x)) * 0.9
	var pth: Dictionary = best.path
	var sec2: Dictionary = pth.second
	var ok: bool = pth.first.type == "table" and pth.first.side == own \
			and sec2.type == "table" and sec2.side == 1 - own and not pth.tape \
			and lands_in(Vector2(sec2.x, sec2.z), 1 - own) and absf(float(sec2.z) - target.y) < 0.05
	return {"vel": best.vel, "first": Vector2(pth.first.x, pth.first.z),
			"landing": Vector2(sec2.x, sec2.z), "type": sec2.type, "ok": ok, "tape": pth.tape}


## One horizontal speed: bisects the vertical speed for the first bounce at first_z, then
## reports how far the second contact got (progress2, -1 = net / own half again).
static func _serve_at(tuning, p: Vector3, hd: Vector2, vh: float, first_z: float, w: Vector3,
		dir_sign: float) -> Dictionary:
	var want1 := (first_z - p.z) * dir_sign
	var lo := -5.0
	var hi := 2.5
	for k in 10:
		var vy := 0.5 * (lo + hi)
		var fc := first_contact_any(tuning, p, Vector3(hd.x * vh, vy, hd.y * vh), w, dir_sign)
		if fc < want1:
			lo = vy
		else:
			hi = vy
	var v := Vector3(hd.x * vh, 0.5 * (lo + hi), hd.y * vh)
	var path := serve_path(tuning, p, v, w)
	var sec: Dictionary = path.second
	var prog := 100.0
	if path.first.type != "table":
		prog = -1.0
	elif sec.type == "net" or (sec.type == "table" and sec.side == TS.side_of_z(p.z)):
		prog = -1.0
	elif sec.type != "none":
		prog = (float(sec.z) - p.z) * dir_sign
	return {"vel": v, "path": path, "progress2": prog, "vh": vh}


## Progress (m along the travel direction) of the first contact of any kind, own half included;
## +100 when nothing is hit within 1 s.
static func first_contact_any(tuning, p: Vector3, v: Vector3, w: Vector3, dir_sign: float) -> float:
	sims_run += 1
	var sim := BallSim.new(tuning)
	sim.launch(p, v, w)
	var evs: Array = []
	for i in 240:
		_lean_substep(sim, evs)
		if not evs.is_empty():
			var ev: Dictionary = evs[0]
			if ev.type == "net" and ev.part == "tape":
				evs.clear()
				continue
			return (ev.pos.z - p.z) * dir_sign
		if sim.pos.y < TS.TOP_Y - 0.03 and sim.vel.y < 0.0:
			return (sim.pos.z - p.z) * dir_sign + 0.001
	return 100.0


## T010: one BallSim substep for the solver's lean loops. In free flight (the swept step stays
## clear of the table slab, the net and the floor by more than its own length) the integration
## is done here, with exactly BallSim._substep()'s float operations in the same order, so the
## result is bit-identical; anywhere near a collider (and for a resting ball) the real
## _substep() runs. About 4x cheaper per substep than _substep() + the loop's own checks
## (tests/unit/test_t010_solver.gd compares it with the plain loop).
static func _lean_substep(sim: BallSim, evs: Array) -> void:
	if sim.resting_on != "" or sim.paddle_armed:
		sim._substep(evs)
		return
	var tu = sim.tuning
	var p0 := sim.pos
	var vel := sim.vel
	var s := vel.length()
	var gs: float = tu.gravity_scale
	var drag: float = tu.drag
	var magnus: float = tu.magnus
	var acc := Vector3(0.0, -BallSim.G * gs, 0.0) - vel * (drag * s) + sim.spin.cross(vel) * magnus
	vel += acc * BallSim.SUBSTEP
	var q := p0 + vel * BallSim.SUBSTEP
	var m := vel.length() * BallSim.SUBSTEP + TS.BALL_R + 0.01
	var ylo := minf(p0.y, q.y)
	var yhi := maxf(p0.y, q.y)
	var ax := minf(absf(p0.x), absf(q.x))
	var az := minf(absf(p0.z), absf(q.z))
	if ylo < m \
			or (az < m and ylo < TS.NET_TOP_Y + m) \
			or (ax < TS.HALF_W + m and az < TS.HALF_L + m and ylo < TS.TOP_Y + m
				and yhi > TS.TOP_Y - TS.TOP_THICKNESS - m):
		sim._substep(evs)
		return
	sim.ticks += 1
	sim.vel = vel
	var decay: float = tu.spin_decay
	sim.spin *= 1.0 - decay * BallSim.SUBSTEP
	sim.pos = q
