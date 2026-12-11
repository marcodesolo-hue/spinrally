extends SceneTree
## T005 acceptance 2-8 and 10 at full size (headless; too slow for run_all's 120 s watchdog, so
## run_all has reduced versions in tests/unit/test_ai.gd):
##   Godot --headless --path godot -s res://tests/visual/t005_bench.gd [-- --only=rally,games,...]
##     [--points=200] [--games=30] [--serves=200] [--shots=150] [--seed=1]
## Sections: rally (AI vs mirrored AI, 200 points per level: rally length distribution and
## error breakdown), games (level k vs level 1 all-round reference, >= 30 games each: win
## table), styles (attacker vs defender distance / pace / backspin), serves (200 serves per
## level: legality), returns (T003 player-bot moderate shots returned per level),
## determinism, limits (never on the near half, never over the speed limits), cpu.
## Exit 0 only if every gate passes.

const AiBench := preload("res://tests/visual/t005_bench_lib.gd")

var _fail := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var opts := {"points": 200, "games": 30, "serves": 200, "shots": 150, "seed": 1, "only": ""}
	for a in OS.get_cmdline_user_args():
		for k in opts:
			if a.begins_with("--%s=" % k):
				var v := a.trim_prefix("--%s=" % k)
				opts[k] = v if k == "only" else int(v)
	var t0 := Time.get_ticks_msec()
	var lib := AiBench.new()
	var gates: Array = lib.run_all(opts)
	for g in gates:
		print("%s %s: %s" % ["PASS" if g.ok else "FAIL", g.name, g.detail])
		if not g.ok:
			_fail += 1
	print("== T005 bench: %d gates, %d failed (%.1f s)" % [gates.size(), _fail, (Time.get_ticks_msec() - t0) / 1000.0])
	quit(0 if _fail == 0 else 1)
