extends RefCounted
## T004 acceptance 1-4: referee decision table, match state (serve order, win by 2, best of),
## bot-vs-wall full game headless, negatives (a let never scores; the score never changes
## during a rally).

const TS := preload("res://scripts/sim/table_spec.gd")
const RallyReferee := preload("res://scripts/match/rally_referee.gd")
const MatchState := preload("res://scripts/match/match_state.gd")
const MatchSession := preload("res://scripts/match/match_session.gd")
const PlayerBot := preload("res://scripts/match/player_bot.gd")

const ME := 0
const OPP := 1


# ---------------------------------------------------------------- event helpers

## Paddle contact by id at z (default: behind that player's end line).
static func P(id: int, z: float = NAN, x: float = 0.0) -> Dictionary:
	if is_nan(z):
		z = (TS.HALF_L + 0.24) * (1.0 if id == ME else -1.0)
	return {"type": "paddle", "id": id, "pos": Vector3(x, TS.TOP_Y + 0.2, z)}


## Table bounce on a half (z defaults to mid-half).
static func T(side: int, edge: bool = false, x: float = 0.1) -> Dictionary:
	var z := 0.7 if side == ME else -0.7
	var e := {"type": "table", "side": side, "pos": Vector3(x, TS.TOP_Y + TS.BALL_R, z)}
	if edge:
		e["edge"] = true
		e.pos.x = TS.HALF_W + 0.012
	return e


static func N(part: String = "body", z: float = 0.03) -> Dictionary:
	return {"type": "net", "part": part, "pos": Vector3(0.1, TS.TOP_Y + 0.1, z)}


static func F(x: float, z: float) -> Dictionary:
	return {"type": "floor", "pos": Vector3(x, TS.BALL_R, z)}


static func S(face: String, x: float, z: float) -> Dictionary:
	return {"type": "table_side", "face": face, "pos": Vector3(x, TS.TOP_Y - 0.01, z)}


# ---------------------------------------------------------------- 1. referee table

func _cases() -> Array:
	# [name, server, events, expected: "w0:reason" | "w1:reason" | "let" | "retoss"]
	var serve_good := [P(ME), T(ME), T(OPP)] # player's serve, landed well
	var rally_back := serve_good + [P(OPP), T(ME)] # opponent returns onto the player's half
	return [
		["good serve, not returned (ace)", ME, serve_good + [F(0.2, -3.0)], "w0:unreturned"],
		["good serve, double bounce on receiver", ME, serve_good + [T(OPP)], "w0:double_bounce"],
		["serve straight onto receiver half", ME, [P(ME), T(OPP)], "w1:serve_no_own"],
		["serve bounces twice on own half", ME, [P(ME), T(ME), T(ME)], "w1:serve_double"],
		["serve into the net, falls back on own half", ME, [P(ME), T(ME), N(), T(ME)], "w1:serve_net"],
		["serve into the net, drops to the floor", ME, [P(ME), T(ME), N(), F(0.1, 0.4)], "w1:serve_net"],
		["serve clips the net and lands: let", ME, [P(ME), T(ME), N("tape"), T(OPP)], "let"],
		["serve clips the net and goes long", ME, [P(ME), T(ME), N("tape"), F(0.1, -3.0)], "w1:long"],
		["opponent serve good, returned, opponent misses", OPP, [P(OPP), T(OPP), T(ME), P(ME), T(OPP), F(0.0, -3.2)], "w0:unreturned"],
		["rally: return lands, player misses", ME, rally_back + [F(0.1, 3.0)], "w1:unreturned"],
		["volley: hit over the table before the bounce", ME, serve_good + [P(OPP), P(ME, 1.0)], "w1:volley"],
		["hit before the bounce past the end line: it was long", ME, serve_good + [P(OPP), P(ME, 1.75)], "w0:long"],
		["return bounces on the hitter's own half", ME, serve_good + [P(OPP), T(OPP)], "w0:own_side"],
		["return long (floor beyond the end)", ME, serve_good + [P(OPP), F(0.2, 3.1)], "w0:long"],
		["return wide (floor beside the table)", ME, serve_good + [P(OPP), F(1.25, 0.8)], "w0:wide"],
		["net not over: into the net, floor on own side", ME, serve_good + [P(OPP), N("body", -0.03), F(0.1, -0.3)], "w0:net"],
		["into the net, falls on own half", ME, serve_good + [P(OPP), N("body", -0.03), T(OPP)], "w0:net"],
		["edge ball counted in", ME, serve_good + [P(OPP), T(ME, true), F(1.2, 1.6)], "w1:unreturned"],
		["side face is out", ME, serve_good + [P(OPP), S("side", 0.78, 0.6)], "w0:side_face"],
		["net cord in a rally plays on", ME, serve_good + [P(OPP), N("tape", -0.03), T(ME), F(0.0, 3.0)], "w1:unreturned"],
		["double hit", ME, serve_good + [P(OPP), T(ME), P(ME), P(ME)], "w1:double_hit"],
		["toss falls without a stroke: retoss", ME, [T(ME)], "retoss"],
		["good ball spins back over the net", ME, serve_good + [T(ME)], "w0:double_bounce"],
		["long rally ends with a wide return", OPP, [P(OPP), T(OPP), T(ME), P(ME), T(OPP), P(OPP), T(ME), P(ME), F(-1.3, -0.9)], "w1:wide"],
	]


static func _outcome(d: Dictionary) -> String:
	if d.is_empty():
		return "(none)"
	if d.get("let", false):
		return "let"
	if d.get("retoss", false):
		return "retoss"
	return "w%d:%s" % [d.winner, d.reason]


func test_a_referee_table(r) -> void:
	var cases := _cases()
	var ok_n := 0
	print("  %-52s %-7s %-17s %-17s %s" % ["case", "server", "expected", "got", "events"])
	for c in cases:
		var ref := RallyReferee.new()
		ref.start_point(c[1])
		var first := {}
		var decisions := 0
		for e in c[2]:
			var d := ref.on_event(e)
			if not d.is_empty():
				decisions += 1
				if first.is_empty():
					first = d
		var got := _outcome(first)
		var names := []
		for e in c[2]:
			names.append(("P%d" % e.id) if e.type == "paddle" else (("T%d%s" % [e.side, "e" if e.get("edge", false) else ""]) if e.type == "table" else e.type.substr(0, 1).to_upper() + (e.get("part", e.get("face", "")) as String).substr(0, 1)))
		var ok: bool = got == c[3] and decisions == 1
		if ok:
			ok_n += 1
		print("  %-52s %-7d %-17s %-17s %s%s" % [c[0], c[1], c[3], got, " ".join(names), "" if ok else "   <-- MISMATCH"])
	r.check("t004_referee_table", ok_n == cases.size() and cases.size() >= 15,
			"%d/%d scripted sequences decided as expected (exactly one decision each)" % [ok_n, cases.size()])


func test_b_referee_ignores_after_decision(r) -> void:
	var ref := RallyReferee.new()
	ref.start_point(ME)
	var d1 := ref.on_event(P(ME))
	var d2 := ref.on_event(T(OPP)) # serve_no_own -> point
	var later := []
	for e in [T(ME), F(0.0, 3.0), P(OPP), T(OPP)]:
		later.append(ref.on_event(e))
	var none := true
	for d in later:
		if not d.is_empty():
			none = false
	r.check("t004_referee_over_ignores", d1.is_empty() and _outcome(d2) == "w1:serve_no_own" and none,
			"after %s the next 4 events gave %s" % [_outcome(d2), later])


# ---------------------------------------------------------------- 2. match state

func test_c_match_state(r) -> void:
	# Alternate points to 10-10, then alternate two more; record who served each point.
	var m := MatchState.new(3, ME)
	var seq := []
	var servers := []
	var w := 0
	while not (m.points[0] == 10 and m.points[1] == 10):
		servers.append(m.server)
		seq.append("%d-%d s%d" % [m.points[0], m.points[1], m.server])
		m.award(w)
		w = 1 - w
	var deuce_servers := []
	for i in 4:
		deuce_servers.append(m.server)
		seq.append("%d-%d s%d" % [m.points[0], m.points[1], m.server])
		m.award(i % 2) # 11-10, 11-11, 12-11, 12-12
	print("  serve order: " + ", ".join(seq))
	var every2 := true
	for i in servers.size():
		if servers[i] != (i / 2) % 2:
			every2 = false
	var every1 := deuce_servers == [0, 1, 0, 1]
	r.check("t004_match_serve_every_2", every2 and servers.size() == 20,
			"0-0 .. 9-10: servers %s (changes every 2 points)" % [servers])
	r.check("t004_match_serve_every_1_from_10_10", every1 and m.tag() == "DEUCE",
			"from 10-10: servers %s (alternate every point); at %s tag '%s'" % [deuce_servers, m.points, m.tag()])
	# Win by two.
	var g := MatchState.new(3, ME)
	g.set_score([10, 9], [0, 0])
	var a1 := g.award(ME) # 11-9
	var h := MatchState.new(3, ME)
	h.set_score([10, 10], [0, 0])
	var b1 := h.award(ME) # 11-10: not over
	var tag_1110 := h.tag()
	var b2 := h.award(ME) # 12-10
	r.check("t004_match_11_9_wins", a1.game_over and a1.game_winner == ME and g.games == [1, 0] and g.points == [0, 0],
			"10-9 -> point -> game_over %s, games %s, new game %s, game 2 first server %d" % [a1.game_over, g.games, g.points, g.game_first_server])
	r.check("t004_match_11_10_not_over", not b1.game_over and tag_1110 == "GAME POINT" and b2.game_over,
			"11-10: game_over %s, tag '%s'; then 12-10: game_over %s (history %s)" % [b1.game_over, tag_1110, b2.game_over, h.history])
	# Best of 3: two games for one player ends the match; best of 5 needs 3; best of 1 needs 1.
	var lines := []
	var ends := {}
	for bo in [1, 3, 5]:
		var mm := MatchState.new(bo, OPP)
		var played := 0
		while not mm.over and played < 200:
			var res := mm.award(ME)
			played += 1
			if res.game_over:
				lines.append("bo%d game %d -> %s (next first server %d)" % [bo, mm.history.size(), mm.history[-1], mm.game_first_server])
		ends[bo] = [mm.games.duplicate(), mm.winner]
	r.check("t004_match_best_of", ends[1][0] == [1, 0] and ends[3][0] == [2, 0] and ends[5][0] == [3, 0] and ends[3][1] == ME,
			"games at match end: bo1 %s, bo3 %s, bo5 %s | %s" % [ends[1][0], ends[3][0], ends[5][0], "; ".join(lines)])
	# Tags for the HUD.
	var t := MatchState.new(3, ME)
	var tags := []
	for st in [[[10, 8], [0, 0]], [[10, 8], [1, 0]], [[8, 10], [1, 0]], [[8, 10], [1, 1]], [[10, 10], [0, 0]], [[9, 9], [0, 0]]]:
		t.set_score(st[0], st[1])
		tags.append("%s g%s '%s'" % [st[0], st[1], t.tag()])
	var want := ["[10, 8] g[0, 0] 'GAME POINT'", "[10, 8] g[1, 0] 'MATCH POINT'", "[8, 10] g[1, 0] 'GAME POINT'",
			"[8, 10] g[1, 1] 'MATCH POINT'", "[10, 10] g[0, 0] 'DEUCE'", "[9, 9] g[0, 0] ''"]
	r.check("t004_match_tags", tags == want, "; ".join(tags))


# ---------------------------------------------------------------- 3 + 4. full game, negatives

func _play(best_of: int, seed_value: int, first_server: int, max_s: float) -> Dictionary:
	var s := MatchSession.new(null, best_of, first_server, seed_value)
	var b := PlayerBot.new(seed_value + 100)
	# A fallible player: T003 accuracy plus seeded clear mistakes so rallies end.
	b.time_sigma = 0.02
	b.angle_deg = 32.0
	b.speed_range = Vector2(2.2, 4.5)
	b.pos_sigma = 0.035
	b.miss_chance = 0.08
	b.wild_chance = 0.08
	s.start()
	var dt := 1.0 / 60.0
	var frames := 0
	var bad_changes := 0 # score changes in a frame without a "point" event
	var rally_changes := 0 # score changes while the rally was running
	var let_scored := 0
	var lets := 0
	var log := []
	var longest_phase := {}
	var phase_since := 0.0
	var last_phase := s.phase
	while s.phase != "match_over" and frames < int(max_s * 60.0):
		frames += 1
		var before := [s.score.points.duplicate(), s.score.games.duplicate()]
		var phase_before := s.phase
		var evs := s.update(dt, b.bat_for(s, dt))
		var after := [s.score.points.duplicate(), s.score.games.duplicate()]
		var had_point := false
		for e in evs:
			if e.type == "point":
				had_point = true
				log.append("%2d-%-2d %-3s %-14s %s rally %d" % [e.award.points[0] if not e.award.game_over else s.score.history[-1][0],
						e.award.points[1] if not e.award.game_over else s.score.history[-1][1],
						"YOU" if e.winner == 0 else "BOT", e.reason, "serve" if e.serve else "     ", e.rally])
			elif e.type == "let":
				lets += 1
				if after != before:
					let_scored += 1
		if after != before and not had_point:
			bad_changes += 1
		if after != before and phase_before == "rally" and not had_point:
			rally_changes += 1
		if s.phase != last_phase:
			longest_phase[last_phase] = maxf(float(longest_phase.get(last_phase, 0.0)), s.clock - phase_since)
			phase_since = s.clock
			last_phase = s.phase
	return {"s": s, "frames": frames, "bad": bad_changes, "rally_changes": rally_changes,
			"let_scored": let_scored, "lets": lets, "log": log, "longest": longest_phase}


func test_d_full_game_bot_vs_wall(r) -> void:
	var t0 := Time.get_ticks_msec()
	var res := _play(1, 2026, ME, 900.0)
	var s = res.s
	print("  point log (score after the point, winner, reason):")
	for l in res.log:
		print("    " + l)
	var hist: Array = s.score.history
	var fin: Array = hist[0] if hist.size() > 0 else [0, 0]
	var ok: bool = s.phase == "match_over" and hist.size() == 1 and maxi(fin[0], fin[1]) >= 11 \
			and absi(fin[0] - fin[1]) >= 2 and s.timeouts == 0
	var reasons := {}
	for p in s.point_log:
		if p.has("reason"):
			reasons[p.reason] = int(reasons.get(p.reason, 0)) + 1
	r.check("t004_full_game_completes", ok,
			"game %s in %.0f s of play (%d frames, %d ms); points %d, lets %d, retosses %d, whiffs %d, stuck timeouts %d; hits %s; reasons %s; longest phase %s" % [
			fin, s.clock, res.frames, Time.get_ticks_msec() - t0, s.point_log.size(), s.lets, s.retosses, s.whiffs,
			s.timeouts, s.hits, reasons, res.longest])
	r.check("t004_negative_score_only_on_point", res.bad == 0 and res.rally_changes == 0,
			"frames where the score changed without a point decision: %d; during a running rally: %d" % [res.bad, res.rally_changes])


func test_e_best_of_3_and_bot_serving_first(r) -> void:
	var res := _play(3, 99, OPP, 1500.0)
	var s = res.s
	var serves_by := [0, 0]
	for p in s.point_log:
		if p.has("server"):
			serves_by[p.server] += 1
	r.check("t004_full_best_of_3", s.phase == "match_over" and s.score.over and maxi(s.score.games[0], s.score.games[1]) == 2 and s.timeouts == 0,
			"games %s, history %s, %d points (served: player %d, bot %d), lets %d, timeouts %d, %.0f s of play" % [
			s.score.games, s.score.history, s.point_log.size(), serves_by[0], serves_by[1], s.lets, s.timeouts, s.clock])


func test_f_negative_let_never_scores(r) -> void:
	# Referee level: every let sequence returns a let and no winner.
	var ref := RallyReferee.new()
	ref.start_point(OPP)
	var d := {}
	for e in [P(OPP), T(OPP), N("tape", -0.02), T(ME)]:
		var x := ref.on_event(e)
		if not x.is_empty():
			d = x
	# Session level: a let decision leaves points, games and server untouched and replays.
	var s := MatchSession.new(null, 3, ME, 5)
	s.start()
	s.score.set_score([7, 5], [1, 0])
	var before := [s.score.points.duplicate(), s.score.games.duplicate(), s.score.server]
	var out: Array = []
	s.referee.start_point(s.score.server)
	s._decide({"let": true, "reason": "let", "point": false}, out)
	var mid := [s.score.points.duplicate(), s.score.games.duplicate(), s.score.server]
	# Let the pause run out: the same server must serve again.
	for i in 120:
		out.append_array(s.update(1.0 / 60.0, s._bat))
	var replay_server := -1
	for e in out:
		if e.type == "serve_ready":
			replay_server = e.server
	r.check("t004_negative_let_no_point", d.get("let", false) and not d.has("winner") and before == mid and replay_server == before[2],
			"referee: %s; session score/games/server before %s, after the let %s; replay served by %d" % [
			_outcome(d), before, mid, replay_server])
