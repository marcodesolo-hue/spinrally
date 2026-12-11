extends RefCounted
## T005 measurement library shared by the full bench (tests/visual/t005_bench.gd) and the
## reduced run_all checks (tests/unit/test_ai.gd). Every section returns gate dictionaries
## {name, ok, detail} with the real numbers in detail.
## Preload it: const AiBench := preload("res://tests/visual/t005_bench_lib.gd")

const TS := preload("res://scripts/sim/table_spec.gd")
const Tuning := preload("res://scripts/sim/tuning.gd")
const AiProfile := preload("res://scripts/ai/ai_profile.gd")
const AiPlayer := preload("res://scripts/ai/ai_player.gd")
const AiRally := preload("res://scripts/ai/ai_rally.gd")
const HitSurface := preload("res://scripts/player/hit_surface.gd")
const StrokeModel := preload("res://scripts/player/stroke_model.gd")
const BallMachine := preload("res://scripts/practice/ball_machine.gd")

const LEVEL_PATH := "res://ai/levels/level_%d.tres"
const SERVE_REASONS := ["serve_no_own", "serve_double", "serve_miss", "serve_net", "serve_long", "serve_wide", "serve_own_half", "serve_out"]

var tuning := Tuning.new()
## Every AiPlayer created, for the limit and CPU checks.
var made: Array = []


static func profile(level: int, style: String = "allround") -> AiProfile:
	var p: AiProfile = load(LEVEL_PATH % level)
	return p.styled(style)


func player(level: int, side: int, seed_value: int, style: String = "allround") -> AiPlayer:
	var pl := AiPlayer.new(profile(level, style), tuning, side, seed_value)
	made.append(pl)
	return pl


func run_all(opts: Dictionary) -> Array:
	var only: String = opts.get("only", "")
	var g: Array = []
	var want := func(s: String) -> bool: return only == "" or s in only.split(",")
	var sd: int = opts.get("seed", 1)
	if want.call("rally"):
		g.append_array(rally_lengths(opts.get("points", 200), sd))
	if want.call("games"):
		g.append_array(games_vs_reference(opts.get("games", 30), sd))
	if want.call("styles"):
		g.append_array(styles(opts.get("points", 200), sd))
	if want.call("serves"):
		g.append_array(serves(opts.get("serves", 200), sd))
	if want.call("returns"):
		g.append_array(returns_of_bot(opts.get("shots", 150), sd))
	if want.call("determinism"):
		g.append_array(determinism(sd))
	g.append_array(limits())
	g.append(cpu())
	return g


# ---------------------------------------------------------------- 2. rally lengths

## AI vs mirrored AI of the same level, n points per level (serve alternates every 2 points).
func rally_lengths(n: int, sd: int) -> Array:
	var out: Array = []
	var means: Array = []
	var lines: Array = []
	for lv in 4:
		var r := AiRally.new(tuning, player(lv, 0, sd * 1000 + lv * 10 + 1), player(lv, 1, sd * 1000 + lv * 10 + 2))
		var hist := {"1": 0, "2": 0, "3-4": 0, "5-8": 0, "9-16": 0, "17+": 0}
		var reasons := {}
		var total := 0
		for i in n:
			var res := r.play_point((i / 2) % 2)
			var k: int = res.strokes
			total += k
			var b := "1" if k <= 1 else "2" if k == 2 else "3-4" if k <= 4 else "5-8" if k <= 8 else "9-16" if k <= 16 else "17+"
			hist[b] += 1
			reasons[res.reason] = int(reasons.get(res.reason, 0)) + 1
		var mean := float(total) / n
		means.append(mean)
		lines.append("L%d mean %.2f strokes/point, hist %s, endings %s, lets %d" % [lv, mean, hist, _sorted(reasons), r.lets])
	var mono := true
	for i in range(1, 4):
		mono = mono and means[i] > means[i - 1]
	out.append({"name": "rally_length_increases_with_level", "ok": mono,
			"detail": "%d points per level, AI vs mirrored AI | %s" % [n, " | ".join(lines)]})
	return out


static func _sorted(d: Dictionary) -> String:
	var ks := d.keys()
	ks.sort_custom(func(a, b) -> bool: return d[a] > d[b])
	var parts := []
	for k in ks:
		parts.append("%s %d" % [k, d[k]])
	return "{" + ", ".join(parts) + "}"


# ---------------------------------------------------------------- 3. win rates

## Level k (far end, side 1) vs the level-1 all-round reference (near end), n games each.
func games_vs_reference(n: int, sd: int) -> Array:
	var rates: Array = []
	var lines: Array = []
	for lv in 4:
		var me := player(lv, 1, sd * 7000 + lv * 31 + 5)
		var ref := player(1, 0, sd * 9000 + lv * 37 + 3)
		var r := AiRally.new(tuning, ref, me)
		var wins := 0
		var pts := [0, 0]
		for gi in n:
			var gm := r.play_game(gi % 2)
			if gm.winner == 1:
				wins += 1
			pts[0] += gm.score[0]
			pts[1] += gm.score[1]
		var rate := float(wins) / n
		rates.append(rate)
		lines.append("L%d %d/%d games (%.0f%%), points %d-%d" % [lv, wins, n, rate * 100.0, pts[1], pts[0]])
	var mono := true
	for i in range(1, 4):
		mono = mono and rates[i] > rates[i - 1]
	var table := " | ".join(lines)
	return [
		{"name": "win_rate_strictly_increases", "ok": mono, "detail": "vs level 1 all-round, %d games per level: %s" % [n, table]},
		{"name": "level0_loses_most", "ok": rates[0] <= 0.35, "detail": "L0 win rate %.0f%% (gate <= 35%%)" % (rates[0] * 100.0)},
		{"name": "level3_wins_most", "ok": rates[3] >= 0.65, "detail": "L3 win rate %.0f%% (gate >= 65%%)" % (rates[3] * 100.0)},
	]


# ---------------------------------------------------------------- 4. styles

func styles(n: int, sd: int) -> Array:
	var stats := {}
	for st in AiProfile.STYLES:
		var me := player(2, 1, sd * 500 + 17, st)
		var ref := player(1, 0, sd * 500 + 19)
		var r := AiRally.new(tuning, ref, me)
		for i in n:
			r.play_point((i / 2) % 2)
		var cnt := 0
		var behind := 0.0
		var speed := 0.0
		var top := 0.0
		var back := 0
		var kinds := {}
		for s in me.strokes:
			if s.serve:
				continue
			cnt += 1
			behind += float(s.behind)
			speed += float(s.speed_h)
			top += float(s.top)
			if float(s.top) < -20.0:
				back += 1
			kinds[s.kind] = int(kinds.get(s.kind, 0)) + 1
		cnt = maxi(cnt, 1)
		stats[st] = {"n": cnt, "behind": behind / cnt, "speed": speed / cnt, "top": top / cnt,
				"back": float(back) / cnt, "kinds": kinds}
	var lines := []
	for st in AiProfile.STYLES:
		var s: Dictionary = stats[st]
		lines.append("%s: %d strokes, contact %.2f m behind the end line, pace %.2f m/s (%.0f km/h), mean topspin %+.0f rad/s, backspin share %.0f%%, kinds %s" % [
				st, s.n, s.behind, s.speed, s.speed * 3.6, s.top, s.back * 100.0, _sorted(s.kinds)])
	var a: Dictionary = stats.attacker
	var d: Dictionary = stats.defender
	return [
		{"name": "style_attacker_closer", "ok": a.behind < d.behind - 0.3, "detail": " | ".join(lines)},
		{"name": "style_attacker_faster", "ok": a.speed > d.speed * 1.15, "detail": "attacker %.2f m/s vs defender %.2f m/s" % [a.speed, d.speed]},
		{"name": "style_defender_more_backspin", "ok": d.back > a.back + 0.3, "detail": "backspin share defender %.0f%% vs attacker %.0f%%" % [d.back * 100.0, a.back * 100.0]},
	]


# ---------------------------------------------------------------- 5. serves

func serves(n: int, sd: int) -> Array:
	var out: Array = []
	var lines: Array = []
	var pct: Array = []
	for lv in 4:
		var me := player(lv, 1, sd * 300 + lv)
		var r := AiRally.new(tuning, null, me)
		var legal := 0
		var faults := {}
		var kinds := {}
		for i in n:
			var res := r.play_point(1)
			var sk: String = me.plan.get("serve_kind", "?") if not me.plan.is_empty() else str(me.last_stroke.get("kind", "?"))
			if res.reason == "no_bat":
				legal += 1
			else:
				faults[res.reason] = int(faults.get(res.reason, 0)) + 1
		for s in me.strokes:
			pass
		var p := 100.0 * legal / n
		pct.append(p)
		lines.append("L%d %d/%d legal (%.1f%%), lets %d, faults %s" % [lv, legal, n, p, r.lets, _sorted(faults)])
	out.append({"name": "serve_legal_level0_95", "ok": pct[0] >= 95.0, "detail": " | ".join(lines)})
	out.append({"name": "serve_legal_level3_99", "ok": pct[3] >= 99.0, "detail": "L3 %.1f%% (gate >= 99%%)" % pct[3]})
	return out


# ---------------------------------------------------------------- 6. returns of the bot's shots

## The T003 player bot's moderate strokes (swipe 2.5-3.5 m/s up the surface, +-20 deg, 2 cm
## position error, as in test_t003_bat.gd test_c) against ball-machine feeds, kept when they
## land in. Returns [{pos, vel, spin, kind, kmh}].
func bot_shots(n: int, sd: int) -> Array:
	var bm := BallMachine.new(tuning, "mixed", sd * 11 + 2026)
	var sm := StrokeModel.new(tuning)
	var rng := RandomNumberGenerator.new()
	rng.seed = sd * 13 + 77
	var shots: Array = []
	var tries := 0
	while shots.size() < n and tries < n * 4:
		tries += 1
		var f := bm.next_feed()
		var probe := BallSim.new(tuning)
		probe.launch(f.pos, f.vel, f.spin)
		var pr := probe.predict(2.0)
		var c := HitSurface.find_crossing(pr.points, pr.times, pr.events)
		if not c.get("ok", false):
			continue
		var s3 := BallSim.new(tuning)
		s3.launch(f.pos, f.vel, f.spin)
		for k in int(c.index):
			s3._substep([])
		var phi := deg_to_rad(rng.randf_range(-20.0, 20.0))
		var dir := HitSurface.up_dir() * cos(phi) + Vector3.RIGHT * sin(phi)
		var speed := rng.randf_range(2.5, 3.5)
		var err := Vector2(rng.randfn(0.0, 0.02), rng.randfn(0.0, 0.02))
		var contact := {"pos": c.pos, "vel": s3.vel, "spin": s3.spin, "offset": err.length()}
		var shot: Dictionary = sm.compute(contact, {"vel": dir * speed, "speed": speed, "turn": 0.0})
		if not shot.lands_in:
			continue
		shots.append({"pos": c.pos, "vel": shot.vel, "spin": shot.spin, "kind": shot.kind, "kmh": shot.speed_kmh})
	return shots


func returns_of_bot(n: int, sd: int) -> Array:
	var shots := bot_shots(n, sd)
	var kmh := 0.0
	for s in shots:
		kmh += float(s.kmh)
	var lines: Array = []
	var pct: Array = []
	for lv in 4:
		var me := player(lv, 1, sd * 600 + lv * 3)
		var r := AiRally.new(tuning, null, me)
		var ok := 0
		var why := {}
		for s in shots:
			var res := r.run_shot(0, s.pos, s.vel, s.spin)
			if res.winner == 1 and res.reason == "no_bat":
				ok += 1
			else:
				why[res.reason] = int(why.get(res.reason, 0)) + 1
		var p := 100.0 * ok / maxf(1, shots.size())
		pct.append(p)
		lines.append("L%d returned %d/%d (%.0f%%), failures %s" % [lv, ok, shots.size(), p, _sorted(why)])
	var head := "%d bot shots (mean %.0f km/h)" % [shots.size(), kmh / maxf(1, shots.size())]
	return [
		{"name": "returns_level3_85", "ok": pct[3] >= 85.0, "detail": head + " | " + " | ".join(lines)},
		{"name": "returns_level0_40_70", "ok": pct[0] >= 40.0 and pct[0] <= 70.0, "detail": "L0 %.0f%% (gate 40-70%%)" % pct[0]},
	]


# ---------------------------------------------------------------- 7. determinism

## Same seeds -> same rally (stroke count, ending, every contact position, final ball state);
## a different seed -> a different rally (negative control).
func determinism(sd: int) -> Array:
	var sig := func(seed_a: int) -> String:
		var a := AiPlayer.new(profile(2), tuning, 0, seed_a)
		var b := AiPlayer.new(profile(2, "attacker"), tuning, 1, seed_a + 1)
		var r := AiRally.new(tuning, a, b)
		var parts := []
		for i in 6:
			var res := r.play_point(i % 2)
			parts.append("%d:%s:%d" % [i, res.reason, res.strokes])
		for s in a.strokes + b.strokes:
			parts.append("%.6f,%.6f,%.6f/%.6f" % [s.contact.x, s.contact.y, s.contact.z, s.speed_h])
		parts.append(str(r.sim.pos))
		return "|".join(parts)
	var s1: String = sig.call(sd * 41 + 5)
	var s2: String = sig.call(sd * 41 + 5)
	var s3: String = sig.call(sd * 41 + 6)
	return [
		{"name": "determinism_same_seed_same_rally", "ok": s1 == s2,
				"detail": "6 points, signature %d chars, hash %d vs %d" % [s1.length(), s1.hash(), s2.hash()]},
		{"name": "determinism_other_seed_differs", "ok": s1 != s3, "detail": "seed+1 hash %d" % s3.hash()},
	]


# ---------------------------------------------------------------- 8. limits, 10. cpu

func limits() -> Array:
	var near := 0
	var worst_v := -INF
	var worst_a := -INF
	var worst_s := -INF
	var n_strokes := 0
	for pl in made:
		near += pl.near_half_contacts
		worst_v = maxf(worst_v, pl.max_anchor_speed - pl.profile.move_speed)
		worst_a = maxf(worst_a, pl.max_anchor_accel - pl.profile.move_accel)
		worst_s = maxf(worst_s, pl.max_swing_speed - pl.profile.swing_speed_max)
		n_strokes += pl.strokes.size()
	return [
		{"name": "never_contacts_near_half", "ok": near == 0,
				"detail": "%d contacts on the hitter's opponent half over %d strokes by %d AI players" % [near, n_strokes, made.size()]},
		{"name": "never_exceeds_move_speed", "ok": worst_v <= 1e-4,
				"detail": "max (anchor speed - move_speed) %.5f m/s, max (accel - move_accel) %.4f m/s^2" % [worst_v, worst_a]},
		{"name": "never_exceeds_move_accel", "ok": worst_a <= 1e-3, "detail": "%.5f" % worst_a},
		{"name": "never_exceeds_swing_speed", "ok": worst_s <= 0.05,
				"detail": "max (swing speed - swing_speed_max) %.4f m/s (finite difference per frame)" % worst_s},
	]


func cpu() -> Dictionary:
	var n := 0
	var tot := 0.0
	var worst := 0.0
	var by := {}
	for pl in made:
		n += pl.decisions
		tot += pl.decision_ms_total
		worst = maxf(worst, pl.decision_ms_worst)
		for k in pl.decision_stats:
			var a: Array = pl.decision_stats[k]
			var b: Array = by.get(k, [0, 0.0, 0.0])
			b[0] += a[0]
			b[1] += a[1]
			b[2] = maxf(b[2], a[2])
			by[k] = b
	var parts := []
	for k in ["read", "reread", "serve", "strike"]:
		if by.has(k):
			parts.append("%s: %d, avg %.2f ms, worst %.1f ms" % [k, by[k][0], by[k][1] / maxf(1, by[k][0]), by[k][2]])
	return {"name": "cpu_per_decision", "ok": true,
			"detail": "%d decisions: avg %.3f ms, worst %.3f ms | %s" % [n, tot / maxf(1, n), worst, " | ".join(parts)]}
