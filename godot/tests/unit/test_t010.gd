extends RefCounted
## T010 unit checks (headless): the lean solver loop is bit-identical to BallSim._substep, the
## stroke solve hits its target within the sim budget, AI serve faults lose the point, the
## opponent label is spelled one way, and the sound bank carries the menu music loop.

const TS := preload("res://scripts/sim/table_spec.gd")
const Tuning := preload("res://scripts/sim/tuning.gd")
const BallSim := preload("res://scripts/sim/ball_sim.gd")
const ShotSolver := preload("res://scripts/player/shot_solver.gd")
const GameConfigScript := preload("res://scripts/game_config.gd")
const MatchSession := preload("res://scripts/match/match_session.gd")
const AiOpponent := preload("res://scripts/match/ai_opponent.gd")
const PlayerBot := preload("res://scripts/match/player_bot.gd")
const Sfx := preload("res://scripts/audio/sfx.gd")


## Reference: the plain BallSim loop up to its first non-tape event.
func _plain_first(tuning, p: Vector3, v: Vector3, w: Vector3) -> Dictionary:
	var sim := BallSim.new(tuning)
	sim.launch(p, v, w)
	var evs: Array = []
	for i in int(ShotSolver.MAX_T / BallSim.SUBSTEP):
		sim._substep(evs)
		while not evs.is_empty():
			var ev: Dictionary = evs.pop_front()
			if ev.type == "net" and ev.part == "tape":
				continue
			return ev
		if sim.pos.y < TS.TOP_Y - 0.03:
			return {}
	return {}


func test_a_lean_loop_bit_identical(r) -> void:
	var tuning := Tuning.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 1010
	var compared := 0
	var bad := 0
	var detail := ""
	for i in 60:
		var p := Vector3(rng.randf_range(-0.5, 0.5), TS.TOP_Y + rng.randf_range(0.05, 0.4), TS.HALF_L + rng.randf_range(0.0, 0.6))
		var v := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(0.5, 2.5), -rng.randf_range(4.0, 9.0))
		var w := Vector3(rng.randf_range(-150, 150), rng.randf_range(-40, 40), rng.randf_range(-40, 40))
		var ref := _plain_first(tuning, p, v, w)
		if ref.is_empty() or ref.type != "table":
			continue
		var lean := ShotSolver.first_contact(tuning, p, v, w, -1.0)
		compared += 1
		if lean.type != ref.type or lean.x != ref.pos.x or lean.z != ref.pos.z or lean.t != ref.t:
			bad += 1
			detail = " first mismatch: lean (%s, %f, %f, %f) plain (%s, %f, %f, %f)" % [lean.type, lean.x, lean.z, lean.t,
					ref.type, ref.pos.x, ref.pos.z, ref.t]
	r.check("t010_lean_loop_bit_identical", compared >= 20 and bad == 0,
			"%d table landings compared, %d differ (exact float equality)%s" % [compared, bad, detail])


func test_b_stroke_solve_accuracy(r) -> void:
	var tuning := Tuning.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 2020
	var errs: Array = []
	var worst_sims := 0
	var not_ok := 0
	for i in 40:
		var p := Vector3(rng.randf_range(-0.6, 0.6), TS.TOP_Y + rng.randf_range(0.1, 0.35), TS.HALF_L + rng.randf_range(0.1, 0.8))
		var target := Vector2(rng.randf_range(-0.6, 0.6), -rng.randf_range(0.5, 1.2))
		var w := Vector3(rng.randf_range(-120, 120), 0.0, 0.0)
		var s0 := ShotSolver.sims_run
		var s := ShotSolver.solve(tuning, p, target, rng.randf_range(5.0, 9.0), w)
		worst_sims = maxi(worst_sims, ShotSolver.sims_run - s0)
		if not s.ok:
			not_ok += 1
			continue
		errs.append((s.landing as Vector2).distance_to(target))
	errs.sort()
	var p95: float = errs[int(errs.size() * 0.95)] if not errs.is_empty() else 1.0
	r.check("t010_stroke_solve_accuracy", errs.size() >= 34 and p95 < 0.01 and worst_sims <= ShotSolver.MAX_SOLVE_SIMS + 2,
			"%d/40 solved, landing-target p95 %.1f mm (gate < 10), worst %d sims (budget %d)" % [errs.size(), p95 * 1000.0,
			worst_sims, ShotSolver.MAX_SOLVE_SIMS])


func test_c_serve_fault_loses_point(r) -> void:
	var tuning := Tuning.new()
	var prof: Resource = (load("res://ai/levels/level_0.tres") as Resource).styled("allround")
	prof.serve_fault = 1.0
	var ai := AiOpponent.new(prof, tuning, 77, false)
	var s := MatchSession.new(tuning, 1, TS.SIDE_OPPONENT, 77, null, ai)
	var bot := PlayerBot.new(9)
	s.start()
	var frames := 0
	var ai_serve_points: Array = []
	while frames < 60 * 120 and ai_serve_points.size() < 4:
		s.update(1.0 / 60.0, bot.bat_for(s, 1.0 / 60.0))
		frames += 1
		ai_serve_points.clear()
		for p in s.point_log:
			if p.has("winner") and p.server == TS.SIDE_OPPONENT:
				ai_serve_points.append(p)
	var lost := 0
	for p in ai_serve_points:
		lost += 1 if p.winner == TS.SIDE_PLAYER and p.rally == 0 else 0
	var l0: Resource = load("res://ai/levels/level_0.tres")
	var l3: Resource = load("res://ai/levels/level_3.tres")
	r.check("t010_serve_fault_loses_point", ai_serve_points.size() >= 2 and lost == ai_serve_points.size() and ai.ai.serve_faults >= lost
			and l0.serve_fault > 0.0 and l3.serve_fault == 0.0,
			"forced faults: %d AI serves, %d lost before any return (reasons %s); L0 chance %.3f, L3 %.3f" % [
			ai_serve_points.size(), lost, ai_serve_points.map(func(p): return p.reason), l0.serve_fault, l3.serve_fault])
	s.shutdown()


func test_d_naming_and_music(r) -> void:
	var c = GameConfigScript.new()
	var names := [c.opponent_label(0, "allround"), c.opponent_label(1, "allround"), c.opponent_label(3, "defender")]
	var ok := true
	for n in names:
		ok = ok and n == n.to_upper() and " · " in n
	c.free()
	r.check("t010_opponent_label_one_spelling", ok and names[1] == "CLUB · ALL-ROUND", str(names))
	var sfx = Sfx.new()
	sfx._setup()
	var music: AudioStreamPlayer = sfx.get_node_or_null("MenuMusic")
	var st: AudioStream = sfx.streams.get("music_menu_loop")
	r.check("t010_menu_music_loop", music != null and st != null and str(music.bus) in ["Music", "Master"]
			and st.get_length() > 15.0 and not sfx.music_playing(),
			"MenuMusic on bus %s, %.1f s, playing %s" % [music.bus if music else "-", st.get_length() if st else 0.0,
			sfx.music_playing() if music else false])
	sfx.free()
