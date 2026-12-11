extends SceneTree
## T012 acceptance 2: headless full game per venue. main.tscn in match mode with the venue
## instanced, the T005 AI (level 1, all-round) against the T003/T004 player bot (driving the bat
## through main.bat_driver, so the session, HUD, FX and sound layers all run), best of 1, until
## the match is over. Prints the score log per venue and fails on stuck states (rally timeouts,
## a phase lasting longer than its limit, frame cap reached).
##   Godot --headless --path godot -s res://tests/t012_match_headless.gd [-- --venue=id[,id]]
##        [--level=1] [--style=allround] [--async] [--best-of=1]
## Exit 0 when every venue's game completes cleanly.

const TS := preload("res://scripts/sim/table_spec.gd")
const PlayerBot := preload("res://scripts/match/player_bot.gd")
const ALL := ["neon_rooftop", "sunset_boardwalk", "snow_lodge", "grand_dome", "arcade_hall"]
const DT := 1.0 / 60.0
## Longest a phase may last (s of session clock) before it counts as stuck.
const PHASE_LIMIT := {"serve_ready": 2.0, "toss": 4.0, "bot_serve": 3.0, "bot_toss": 4.0,
		"rally": 40.0, "point_over": 3.0}

var _fail := 0


func _initialize() -> void:
	create_timer(600.0, true, false, true).timeout.connect(func() -> void:
		print("T012_MATCH FAIL watchdog")
		quit(2))
	_run.call_deferred()


func _arg(name: String, def: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % name):
			return a.trim_prefix("--%s=" % name)
	return def


func _run() -> void:
	var ids: Array = Array(_arg("venue", ",".join(ALL)).split(","))
	var level := int(_arg("level", "1"))
	var style := _arg("style", "allround")
	var best_of := int(_arg("best-of", "1"))
	var async := "--async" in OS.get_cmdline_user_args()
	var t_all := Time.get_ticks_msec()
	for i in ids.size():
		await _venue(ids[i], level, style, best_of, async, 1000 + i)
	print("T012_MATCH %s (%d failures, %.1f s)" % ["PASS" if _fail == 0 else "FAIL", _fail,
			(Time.get_ticks_msec() - t_all) / 1000.0])
	quit(0 if _fail == 0 else 1)


func _venue(id: String, level: int, style: String, best_of: int, async: bool, seed_value: int) -> void:
	var t0 := Time.get_ticks_msec()
	var main = load("res://scenes/main.tscn").instantiate()
	main.mode = "match"
	main.autoplay = false
	main.capture_mouse = false
	main.venue_id = id
	main.ai_level = level
	main.ai_style = style
	main.best_of = best_of
	main.machine_seed = seed_value
	main.async_solves = async
	main.intro = false
	var bot := PlayerBot.new(seed_value + 7)
	# A fallible player (as the T004 bot-vs-wall test): rallies end both ways.
	bot.time_sigma = 0.02
	bot.angle_deg = 32.0
	bot.speed_range = Vector2(2.2, 4.5)
	bot.pos_sigma = 0.035
	bot.miss_chance = 0.08
	bot.wild_chance = 0.08
	main.bat_driver = func(s, dt: float) -> Vector3: return bot.bat_for(s, dt)
	root.add_child(main)
	await process_frame
	var s = main.match_session
	var venue_ok: bool = main.venue != null and main.get_node_or_null("Court") == null
	var frames := 0
	var phase := str(s.phase)
	var since := 0.0
	var stuck: Array = []
	var log: Array = []
	var cap := int(1500.0 / DT)
	while s.phase != "match_over" and frames < cap:
		var evs: Array = main.tick(DT)
		frames += 1
		for e in evs:
			if e.type == "point":
				var aw: Dictionary = e.award
				var sc: Array = aw.points if not aw.game_over else s.score.history[-1]
				var why := ""
				if e.winner == 0 and e.reason in ["unreturned", "double_bounce"]:
					var pl: Dictionary = main.ai_opp.ai.plan
					why = "  (AI status %s%s)" % [main.ai_opp.ai.status,
							", plan reachable %s" % pl.get("reachable", "-") if not pl.is_empty() else ""]
				log.append("%2d-%-2d %-4s %-14s %s rally %d%s" % [sc[0], sc[1], "YOU" if e.winner == 0 else "AI",
						e.reason, "serve" if e.serve else "     ", e.rally, why])
		if s.phase != phase:
			phase = s.phase
			since = s.clock
		elif PHASE_LIMIT.has(phase) and s.clock - since > float(PHASE_LIMIT[phase]):
			stuck.append("%s for %.1f s at clock %.1f" % [phase, s.clock - since, s.clock])
			since = s.clock
	var ai = main.ai_opp
	print("== %s: AI %s (level %d %s), %s solves, best of %d" % [id, main.match_hud.opponent_name, level, style,
			"async" if async else "inline", best_of])
	for l in log:
		print("    " + l)
	var reasons := {}
	for p in s.point_log:
		if p.has("reason"):
			reasons[p.reason] = int(reasons.get(p.reason, 0)) + 1
	var st: Dictionary = ai.ai.decision_stats
	print("  games %s history %s; points %d, lets %d, retosses %d, whiffs %d, timeouts %d; hits %s; reasons %s" % [
			s.score.games, s.score.history, s.point_log.size(), s.lets, s.retosses, s.whiffs, s.timeouts, s.hits, reasons])
	print("  AI decisions %s; adapter %s; player solves %s" % [st, ai.stats, s.solve_stats])
	print("  feel: sounds %s, slow-mo %s, hit FX %d (big %d)" % [main.sound_counts, main.slowmo_counts,
			main.hit_fx.hits_total, main.hit_fx.big_total])
	var ok: bool = s.phase == "match_over" and s.timeouts == 0 and stuck.is_empty() and venue_ok \
			and s.hits[1] > 0 and s.hits[0] > 0
	if not ok:
		_fail += 1
	print("%s %s full_game: %s after %.0f s of play (%d frames, %d ms wall); venue instanced %s; stuck %s" % [
			"PASS" if ok else "FAIL", id, "match over" if s.phase == "match_over" else "NOT over (" + s.phase + ")",
			s.clock, frames, Time.get_ticks_msec() - t0, venue_ok, stuck])
	main.queue_free()
	await process_frame
