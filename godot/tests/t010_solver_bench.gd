extends SceneTree
## T010 fix 1: stroke / serve solve cost and accuracy on real contacts.
##   Godot --headless --path godot -s res://tests/t010_solver_bench.gd [-- --record] [--cases=path]
## --record plays seeded bot-vs-wall matches (MatchSession + PlayerBot, inline solves) and saves
## every player stroke / serve input (contact + swipe fit) to the case file. Without --record
## it loads the case file and runs StrokeModel.compute / compute_serve on every case 3 times,
## reporting per-call ms (worst of the 3 repeats per case is not used: the median repeat is,
## so one OS hiccup does not count as a solve) and accuracy: landing vs target distance for
## shots that land in, and the in-rate. Prints one T010_SOLVER line with the gates:
##   worst stroke solve <= 3 ms, worst serve solve <= 3 ms (median-of-3 per case).

const TS := preload("res://scripts/sim/table_spec.gd")
const Tuning := preload("res://scripts/sim/tuning.gd")
const StrokeModel := preload("res://scripts/player/stroke_model.gd")
const ShotSolver := preload("res://scripts/player/shot_solver.gd")
const MatchSession := preload("res://scripts/match/match_session.gd")
const PlayerBot := preload("res://scripts/match/player_bot.gd")
const DEFAULT_CASES := "res://tests/data/t010_solver_cases.txt"


class Rec extends "res://scripts/player/stroke_model.gd":
	var cases: Array = []

	func compute(contact: Dictionary, swipe: Dictionary) -> Dictionary:
		cases.append({"serve": false, "contact": contact.duplicate(), "sw": swipe.duplicate()})
		return super.compute(contact, swipe)

	func compute_serve(contact: Dictionary, swipe: Dictionary, side: int = 0) -> Dictionary:
		cases.append({"serve": true, "contact": contact.duplicate(), "sw": swipe.duplicate()})
		return super.compute_serve(contact, swipe, side)


func _initialize() -> void:
	_run.call_deferred()


func _arg(name: String, def: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % name):
			return a.trim_prefix("--%s=" % name)
	return def


func _run() -> void:
	var path := _arg("cases", DEFAULT_CASES)
	if "--record" in OS.get_cmdline_user_args():
		_record(path)
	else:
		_bench(path)


func _record(path: String) -> void:
	var cases: Array = []
	for m in 6:
		var tuning := Tuning.new()
		var s := MatchSession.new(tuning, 3, m % 2, 300 + m)
		var rec := Rec.new(tuning)
		s.stroke = rec
		var bot := PlayerBot.new(500 + m)
		bot.time_sigma = 0.02
		bot.angle_deg = 32.0
		bot.speed_range = Vector2(2.0, 5.5)
		bot.pos_sigma = 0.035
		bot.miss_chance = 0.05
		bot.wild_chance = 0.1
		s.start()
		var frames := 0
		while s.phase != "match_over" and frames < 60 * 900:
			s.update(1.0 / 60.0, bot.bat_for(s, 1.0 / 60.0))
			frames += 1
		cases.append_array(rec.cases)
	var f := FileAccess.open(ProjectSettings.globalize_path(path), FileAccess.WRITE)
	f.store_string(var_to_str(cases))
	f.close()
	var serves := 0
	for c in cases:
		serves += 1 if c.serve else 0
	print("T010_SOLVER recorded %d cases (%d serves) to %s" % [cases.size(), serves, path])
	quit(0)


func _bench(path: String) -> void:
	var txt := FileAccess.get_file_as_string(ProjectSettings.globalize_path(path))
	var cases: Array = str_to_var(txt)
	var tuning := Tuning.new()
	var sm := StrokeModel.new(tuning)
	var st := {false: [], true: []}
	var acc := {false: [], true: []}
	var ins := {false: 0, true: 0}
	var n := {false: 0, true: 0}
	var whiffs := 0
	var sims_all := {false: [], true: []}
	var verbose := "--verbose" in OS.get_cmdline_user_args()
	for c in cases:
		var serve: bool = c.serve
		var ms3: Array = []
		var r: Dictionary
		var sims0 := ShotSolver.sims_run
		for k in 3:
			var t0 := Time.get_ticks_usec()
			r = sm.compute_serve(c.contact, c.sw, TS.SIDE_PLAYER) if serve else sm.compute(c.contact, c.sw)
			ms3.append((Time.get_ticks_usec() - t0) / 1000.0)
		ms3.sort()
		var sims := (ShotSolver.sims_run - sims0) / 3
		sims_all[serve].append(sims)
		if ms3[1] > 2.0 and verbose:
			print("    slow %s %.2f ms, %d sims, kind %s, in %s, target %s landing %s, contact %s vel %s, swipe %s" % [
					"serve" if serve else "stroke", ms3[1], sims, r.get("kind", ""), r.get("lands_in", false),
					r.get("target", Vector2.ZERO), r.get("landing", Vector2.ZERO), c.contact.pos, c.contact.vel,
					c.sw.vel])
		if r.get("whiff", false):
			whiffs += 1
			continue
		n[serve] += 1
		st[serve].append(ms3[1])
		if r.lands_in:
			ins[serve] += 1
			var d := (r.landing as Vector2).distance_to(r.target)
			acc[serve].append(d)
			if d > 0.02 and verbose:
				print("    off %s %.1f mm, %d sims, target %s landing %s intended %s assisted %s contact %s swipe %s" % [
						"serve" if serve else "stroke", d * 1000.0, sims, r.target, r.landing, r.intended,
						r.assisted, c.contact.pos, c.sw.vel])
	var out := []
	var gates_ok := true
	for serve in [false, true]:
		var a: Array = st[serve]
		a.sort()
		var e: Array = acc[serve]
		e.sort()
		var mean := 0.0
		for x in a:
			mean += x
		mean /= maxf(1, a.size())
		var emean := 0.0
		for x in e:
			emean += x
		emean /= maxf(1, e.size())
		var worst: float = a[-1] if not a.is_empty() else 0.0
		var p99: float = a[int(a.size() * 0.99)] if not a.is_empty() else 0.0
		var label := "serve" if serve else "stroke"
		var sa: Array = sims_all[serve]
		sa.sort()
		var smean := 0.0
		for x in sa:
			smean += x
		smean /= maxf(1, sa.size())
		print("  %-6s sims per call: mean %.1f, worst %d" % [label, smean, sa[-1] if not sa.is_empty() else 0])
		print("  %-6s n %4d  ms mean %.2f  p99 %.2f  worst %.2f | in %d/%d (%.1f%%) | landing-target mean %.1f mm, p95 %.1f mm, worst %.1f mm" % [
				label, n[serve], mean, p99, worst, ins[serve], n[serve], 100.0 * ins[serve] / maxf(1, n[serve]),
				emean * 1000.0, (e[int(e.size() * 0.95)] if not e.is_empty() else 0.0) * 1000.0,
				(e[-1] if not e.is_empty() else 0.0) * 1000.0])
		out.append("%s worst %.2f ms" % [label, worst])
		if worst > 3.0:
			gates_ok = false
	print("  serve grid fallbacks %d" % ShotSolver.serve_fallbacks)
	print("T010_SOLVER %s (%s; whiffs %d; gate <= 3 ms each)" % ["PASS" if gates_ok else "FAIL", ", ".join(out), whiffs])
	quit(0 if gates_ok else 1)
