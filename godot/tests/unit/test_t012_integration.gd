extends RefCounted
## T012 integration checks (headless): GameConfig parsing, the AI behind MatchSession (inline
## and async), the threaded AI read matching the inline read exactly, main.tscn with a venue
## (placeholder court gone, autoloads present, floating bats only), slow-mo triggers, quality.

const TS := preload("res://scripts/sim/table_spec.gd")
const Tuning := preload("res://scripts/sim/tuning.gd")
const GameConfigScript := preload("res://scripts/game_config.gd")
const MatchSession := preload("res://scripts/match/match_session.gd")
const AiOpponent := preload("res://scripts/match/ai_opponent.gd")
const PlayerBot := preload("res://scripts/match/player_bot.gd")

const DT := 1.0 / 60.0


func test_a_game_config(r) -> void:
	var c = GameConfigScript.new()
	var unknown: Array = c.apply_cmdline(PackedStringArray(["--venue=snow_lodge", "--level=2", "--style=defender",
			"--quality=high", "--mode=practice", "--best-of=5", "--no-intro", "--bogus=1", "--level=9"]))
	var ok: bool = c.venue == "snow_lodge" and c.ai_level == 3 and c.ai_style == "defender" and c.quality == "high" \
			and c.mode == "practice" and c.best_of == 5 and not c.intro and unknown == ["--bogus=1"] \
			and c.explicit.has("venue") and not c.explicit.has("seed")
	r.check("t012_game_config_cmdline", ok, c.describe() + "; unknown %s; explicit %s" % [unknown, c.explicit.keys()])
	r.check("t012_opponent_name", c.opponent_name("Club") == "CLUB · DEFENDER" and c.opponent_label(1, "allround") == "CLUB · ALL-ROUND",
			"%s / %s (T010: one spelling, upper case)" % [c.opponent_name("Club"), c.opponent_label(1, "allround")])
	var c2 = GameConfigScript.new()
	c2.apply_cmdline(PackedStringArray(["--venue=moon", "--quality=ultra", "--style=x"]))
	r.check("t012_game_config_rejects_bad_values", c2.venue == "grand_dome" and c2.quality == "medium" and c2.ai_style == "allround",
			c2.describe())
	c.free()
	c2.free()


func _session(async: bool, seed_value: int) -> Array:
	var tuning := Tuning.new()
	var prof: Resource = (load("res://ai/levels/level_1.tres") as Resource).styled("allround")
	var ai := AiOpponent.new(prof, tuning, seed_value, async)
	var s := MatchSession.new(tuning, 3, 1, seed_value, null, ai)
	s.async_solves = async
	s.defer_strokes = async # T010: the deferred-stroke path stays covered (opt-in since T010)
	var b := PlayerBot.new(seed_value + 3)
	b.miss_chance = 0.1
	s.start()
	var seen := {}
	var hit_events := 0
	var frames := 0
	while s.point_log.size() < 6 and frames < 60 * 240:
		frames += 1
		for e in s.update(DT, b.bat_for(s, DT)):
			seen[e.type] = true
			if e.type == "hit":
				hit_events += 1
		if async:
			OS.delay_usec(2000) # let workers finish like a real frame would
	return [s, seen, hit_events, frames]


func test_b_ai_in_session_inline(r) -> void:
	var res := _session(false, 12)
	var s = res[0]
	var seen: Dictionary = res[1]
	var ok: bool = s.point_log.size() >= 6 and s.timeouts == 0 and s.hits[1] > 0 and seen.has("bot_toss") \
			and res[2] == s.hits[0] + s.hits[1]
	r.check("t012_ai_session_inline", ok, "points %d (score %s), hits %s, hit events %d, timeouts %d, events %s, AI %s" % [
			s.point_log.size(), s.score.points, s.hits, res[2], s.timeouts, seen.keys(), s.ai.ai.decision_stats])
	s.shutdown()


func test_c_ai_in_session_async(r) -> void:
	var res := _session(true, 12)
	var s = res[0]
	var ok: bool = s.point_log.size() >= 6 and s.timeouts == 0 and s.solve_stats.deferred > 0 \
			and s.ai.stats.async > 0 and res[2] == s.hits[0] + s.hits[1]
	r.check("t012_ai_session_async", ok, "points %d, hits %s, hit events %d (every deferred hit delivered), solves %s, adapter %s" % [
			s.point_log.size(), s.hits, res[2], s.solve_stats, s.ai.stats])
	s.shutdown()


## The threaded read is the inline read: same plan, same RNG state afterwards.
func test_d_threaded_read_equals_inline(r) -> void:
	var tuning := Tuning.new()
	var prof: Resource = (load("res://ai/levels/level_2.tres") as Resource).styled("attacker")
	var sim := BallSim.new(tuning)
	sim.launch(Vector3(0.2, 1.0, 1.5), Vector3(-0.4, 1.2, -9.0), Vector3(60, 0, 0))
	var out := []
	for threaded in [false, true]:
		var a := AiOpponent.new(prof, tuning, 99, threaded)
		a.ai.clock = 0.3
		a._on_decide("read", sim)
		a._finish_job()
		out.append([a.ai.plan.get("tc", -1.0), a.ai.plan.get("p", Vector3.ZERO), a.ai.plan.get("vel_out", Vector3.ZERO),
				a.ai.status, a.ai.rng.state])
	r.check("t012_threaded_read_equals_inline", out[0] == out[1] and out[0][3] != "idle",
			"inline %s / threaded %s" % [out[0], out[1]])


func _main(r, venue: String, mode: String = "match") -> Node:
	var m = load("res://scenes/main.tscn").instantiate()
	m.mode = mode
	m.autoplay = false
	m.capture_mouse = false
	m.venue_id = venue
	m.machine_seed = 5
	m.intro = false
	r.root.add_child(m)
	return m


func test_e_main_with_venue(r) -> void:
	var m = _main(r, "snow_lodge")
	var court_gone: bool = m.get_node_or_null("Court") == null and m.get_node_or_null("WorldEnvironment") == null
	var auto_ok: bool = r.root.get_node_or_null("GameConfig") != null and r.root.get_node_or_null("Sfx") != null
	r.check("t012_main_instances_venue", m.venue != null and m.venue.def.id == "snow_lodge" and court_gone and m.venue.table != null,
			"venue %s, placeholder court removed %s, table %s" % [m.venue.def.id if m.venue else "-", court_gone, m.venue.table])
	r.check("t012_autoloads_registered", auto_ok and m.sfx == r.root.get_node("Sfx"), "GameConfig and Sfx autoloads under /root; main uses the Sfx autoload")
	r.check("t012_hud_names_ai", m.match_hud.opponent_name == "CLUB · ALL-ROUND", m.match_hud.opponent_name)
	# Rule 11: floating bats only. No skeletons, no figure-like nodes anywhere in the scene.
	var bad: Array = []
	# Whole-word match on the name split at camelCase / '_' / digits (so "LampWarm" is no "arm").
	const FIGURE_WORDS := ["arm", "arms", "hand", "hands", "body", "torso", "head", "avatar", "character",
			"figure", "person", "player_model", "skeleton", "mannequin", "spectator"]
	var split := RegEx.create_from_string("[A-Z]?[a-z]+|[A-Z]+(?![a-z])")
	for n in m.find_children("*", "", true, false):
		var words: Array = []
		for mt in split.search_all(String(n.name)):
			words.append(mt.get_string().to_lower())
		var hit := n is Skeleton3D
		for w in words:
			hit = hit or w in FIGURE_WORDS
		if hit:
			bad.append(n.get_path())
	r.check("t012_negative_no_characters", bad.is_empty(), "%d nodes scanned; figure-like / skeleton nodes: %s" % [
			m.find_children("*", "", true, false).size(), bad])
	# Slow-mo: a 19 m/s smash, then a match-winning point.
	m.slowmo.cancel()
	m._feel([{"type": "hit", "id": 0, "serve": false, "shot": {"vel": Vector3(0, -2, -19), "contact": {"pos": Vector3(0, 1.0, 1.4)}}}], DT, {})
	var smash: bool = m.slowmo.active and m.slowmo_counts.smash == 1
	m._feel([{"type": "hit", "id": 1, "serve": false, "shot": {"vel": Vector3(0, 0, 12), "contact": {"pos": Vector3(0, 1.0, -1.4)}}}], DT, {})
	var no_slow_12: bool = m.slowmo_counts.smash == 1
	m._feel([{"type": "point", "winner": 0, "reason": "long", "serve": false, "rally": 3,
			"award": {"game_over": true, "match_over": true, "match_winner": 0, "points": [11, 5]}}], DT, {})
	r.check("t012_slowmo_triggers", smash and no_slow_12 and m.slowmo_counts.match == 1 and m.slowmo.target <= 0.35,
			"smash 19 m/s -> slow-mo %s; 12 m/s drive -> none %s; match-winning point -> %d; scale %.2f, duration %.2f s" % [
			smash, no_slow_12, m.slowmo_counts.match, m.slowmo.target, m.slowmo.duration])
	# Quality.
	m.set_quality("low")
	var low: bool = not m.venue.key_light.shadow_enabled and m.get_viewport().msaa_3d == Viewport.MSAA_DISABLED and m.hit_fx.density == 0.5
	m.set_quality("high")
	var high: bool = m.venue.quality_high and m.venue.environment.ssr_enabled and m.venue.key_light.shadow_enabled \
			and m.get_viewport().msaa_3d == Viewport.MSAA_4X
	m.set_quality("medium")
	var med: bool = not m.venue.environment.ssr_enabled and m.venue.key_light.shadow_enabled and m.get_viewport().msaa_3d == Viewport.MSAA_2X
	r.check("t012_quality_setting", low and high and med, "low %s, high %s, medium %s" % [low, high, med])
	m.free()


func test_f_other_modes_still_run(r) -> void:
	var p = _main(r, "", "practice")
	for i in 120:
		p.tick(DT)
	var ok_p: bool = p.session != null and p.session.feeds > 0 and p.venue != null
	p.free()
	var l = _main(r, "", "launcher")
	l.fire_next()
	for i in 60:
		l.advance(DT)
	var ok_l: bool = l.venue == null and l.get_node_or_null("Court") != null and l.shots_fired == 1
	l.free()
	r.check("t012_negative_practice_and_launcher_modes", ok_p and ok_l,
			"practice ran 2 s in the default venue with %s; launcher kept the placeholder court %s" % ["machine feeds" if ok_p else "NO feeds", ok_l])
