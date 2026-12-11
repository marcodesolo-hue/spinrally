extends SceneTree
## Headless test runner (AGENTS.md rule 3):
##   Godot --headless --path godot -s res://tests/run_all.gd [-- --only=<substring>]
## Loads every res://tests/unit/test_*.gd (extends RefCounted), calls each method named test_*
## with this runner as its argument, and prints one PASS/FAIL line per check. A test method
## records checks with r.check(name, ok, detail). A method that records no check (for example
## because it hit a script error) counts as a failure. Exit code 0 only if every check passed.
## A 120 s watchdog quits with exit code 2 if something hangs.

const UNIT_DIR := "res://tests/unit/"
const WATCHDOG_S := 120.0

var passed := 0
var failed := 0
var _current := ""


func _initialize() -> void:
	create_timer(WATCHDOG_S, true, false, true).timeout.connect(func() -> void:
		print("FAIL watchdog: tests did not finish within %d s" % int(WATCHDOG_S))
		quit(2))
	_run.call_deferred()


func check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		passed += 1
	else:
		failed += 1
	print("%s %s%s" % ["PASS" if ok else "FAIL", name, (": " + detail) if detail != "" else ""])


func _run() -> void:
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=")
	var t0 := Time.get_ticks_msec()
	var files := DirAccess.get_files_at(UNIT_DIR)
	files.sort()
	for f in files:
		if not (f.begins_with("test_") and f.ends_with(".gd")):
			continue
		var path := UNIT_DIR + f
		var script = load(path)
		if script == null or not script.can_instantiate():
			check(f, false, "could not load/compile")
			continue
		var inst = script.new()
		print("== %s" % f)
		for m in inst.get_method_list():
			var mname: String = m.name
			if not mname.begins_with("test_"):
				continue
			if only != "" and not (only in mname or only in f):
				continue
			var before := passed + failed
			_current = mname
			inst.call(mname, self)
			if passed + failed == before:
				check(mname, false, "recorded no checks (script error?)")
	print("== %d passed, %d failed (%d ms)" % [passed, failed, Time.get_ticks_msec() - t0])
	quit(0 if failed == 0 and passed > 0 else 1)
