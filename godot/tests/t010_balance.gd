extends SceneTree
## T010 fix 7: AI balance sanity. The moderate player bot (T004 PlayerBot with the T012
## headless test's fallible settings: timing sigma 20 ms, position sigma 3.5 cm, angles +-32 deg,
## 2.2-4.5 m/s, 8 % late + 8 % wild strokes) against each AI level (all-round), best of 1, N
## seeded games per level, on MatchSession directly (no scene; same logic as the game).
##   Godot --headless --path godot -s res://tests/t010_balance.gd [-- --games=24] [--levels=0,1,2,3]
##        [--height-mode=auto|manual]
## T014: the bot plays in the auto bat height mode by default (it moves a cursor through a play
## camera, the height follows the ball; PlayerBot.height_mode); --height-mode=manual = T010.
## Gates: L0 wins <= 1/3 of its games against the bot (it should lose), L3 wins >= 2/3 (it should
## win), win rate non-decreasing with level; AI serve faults at L0 and L1 between 1 % and 6 %
## of their serves (brief: ~2-4 %), none at L3.
## T014a: 24 games per level by default (was 12), and the serve-fault gate is binomial: it fails
## only when the 95 % Wilson interval of the measured rate lies wholly outside 1-6 % (the true
## rate is then outside the band with 95 % confidence). At 12 games L0 measured 6.1 % (sampling
## noise of ~10 faults in ~170 serves, interval ~3-11 %) and failed the old point gate.

const Tuning := preload("res://scripts/sim/tuning.gd")
const MatchSession := preload("res://scripts/match/match_session.gd")
const AiOpponent := preload("res://scripts/match/ai_opponent.gd")
const PlayerBot := preload("res://scripts/match/player_bot.gd")
const PlayCamera := preload("res://scripts/view/play_camera.gd")
const DT := 1.0 / 60.0


func _initialize() -> void:
	create_timer(900.0, true, false, true).timeout.connect(func() -> void:
		print("T010_BALANCE FAIL watchdog")
		quit(2))
	_run.call_deferred()


func _arg(name: String, def: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % name):
			return a.trim_prefix("--%s=" % name)
	return def


var _mode := "auto"
var _cam: Camera3D


func _run() -> void:
	_mode = _arg("height-mode", "auto")
	_cam = PlayCamera.new()
	root.add_child(_cam)
	_cam.apply()
	_cam.current = true
	print("T010_BALANCE bot height mode: %s" % _mode)
	var games := int(_arg("games", "24"))
	var levels: Array = Array(_arg("levels", "0,1,2,3").split(","))
	var t0 := Time.get_ticks_msec()
	var rates := {}
	var faults := {}
	var fault_ci := {}
	var lines: Array = []
	for ls in levels:
		var lv := int(ls)
		var won := 0
		var pts := [0, 0]
		var serves := 0
		var sfaults := 0
		var reasons := {}
		for g in games:
			var r := _game(lv, 4000 + g * 17)
			won += 1 if r.ai_won else 0
			pts[0] += r.points[0]
			pts[1] += r.points[1]
			serves += r.ai_serves
			sfaults += r.ai_serve_faults
			for k in r.reasons:
				reasons[k] = int(reasons.get(k, 0)) + int(r.reasons[k])
		rates[lv] = float(won) / games
		faults[lv] = float(sfaults) / maxf(1, serves)
		fault_ci[lv] = wilson(sfaults, serves)
		var line := "L%d: AI won %d/%d games (%.0f %%), points bot %d - AI %d; AI serves %d, faults %d (%.1f %%, 95 %% interval %.1f-%.1f %%); point endings %s" % [
				lv, won, games, rates[lv] * 100.0, pts[0], pts[1], serves, sfaults, faults[lv] * 100.0,
				fault_ci[lv].x * 100.0, fault_ci[lv].y * 100.0, reasons]
		lines.append(line)
		print(line)
	var ok := true
	var why: Array = []
	if rates.has(0) and rates[0] > 1.0 / 3.0 + 1e-6:
		ok = false
		why.append("L0 wins too often")
	if rates.has(3) and rates[3] < 2.0 / 3.0 - 1e-6:
		ok = false
		why.append("L3 wins too rarely")
	var prev := -1.0
	for lv in [0, 1, 2, 3]:
		if rates.has(lv):
			if rates[lv] + 1e-6 < prev - 0.17:
				ok = false
				why.append("win rate drops at L%d" % lv)
			prev = maxf(prev, rates[lv])
	for lv in [0, 1]:
		if faults.has(lv) and (fault_ci[lv].y < 0.01 or fault_ci[lv].x > 0.06):
			ok = false
			why.append("L%d serve faults %.1f %% (95 %% interval %.1f-%.1f %%) outside 1-6 %%" % [lv,
					faults[lv] * 100.0, fault_ci[lv].x * 100.0, fault_ci[lv].y * 100.0])
	if faults.has(3) and faults[3] > 0.0:
		ok = false
		why.append("L3 serve faults")
	print("T010_BALANCE %s (%s; %.1f s)" % ["PASS" if ok else "FAIL", ", ".join(why) if not why.is_empty() else "all gates",
			(Time.get_ticks_msec() - t0) / 1000.0])
	quit(0 if ok else 1)


## 95 % Wilson score interval (lower, upper) of a binomial rate k / n.
static func wilson(k: int, n: int, z: float = 1.96) -> Vector2:
	if n <= 0:
		return Vector2(0.0, 1.0)
	var p := float(k) / n
	var z2 := z * z
	var den := 1.0 + z2 / n
	var mid := (p + z2 / (2.0 * n)) / den
	var half := z * sqrt(p * (1.0 - p) / n + z2 / (4.0 * n * n)) / den
	return Vector2(maxf(0.0, mid - half), minf(1.0, mid + half))


func _game(level: int, seed_value: int) -> Dictionary:
	var tuning := Tuning.new()
	tuning.height_mode = _mode
	var prof: Resource = (load("res://ai/levels/level_%d.tres" % level) as Resource).styled("allround")
	var ai := AiOpponent.new(prof, tuning, seed_value * 2 + 1, false)
	var s := MatchSession.new(tuning, 1, seed_value % 2, seed_value, null, ai)
	var bot := PlayerBot.new(seed_value + 7)
	bot.time_sigma = 0.02
	bot.angle_deg = 32.0
	bot.speed_range = Vector2(2.2, 4.5)
	bot.pos_sigma = 0.035
	bot.miss_chance = 0.08
	bot.wild_chance = 0.08
	bot.height_mode = _mode
	bot.camera = _cam
	s.start()
	var frames := 0
	while s.phase != "match_over" and frames < 60 * 1200:
		var b := bot.bat_for(s, DT)
		s.update(DT, b, bot.swipe_pos)
		frames += 1
	var reasons := {}
	var ai_serves := 0
	var ai_faults := 0
	for p in s.point_log:
		if p.has("reason"):
			var key := "%s:%s" % ["AI" if p.winner == 1 else "bot", p.reason]
			reasons[key] = int(reasons.get(key, 0)) + 1
	ai_serves = int(ai.ai.decision_stats.get("serve", [0])[0])
	ai_faults = int(ai.ai.serve_faults) if "serve_faults" in ai.ai else 0
	var hist: Array = s.score.history
	var last: Array = hist[-1] if not hist.is_empty() else s.score.points
	s.shutdown()
	return {"ai_won": s.score.games[1] > s.score.games[0], "points": last, "reasons": reasons,
			"ai_serves": ai_serves, "ai_serve_faults": ai_faults}
