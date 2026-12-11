extends SceneTree
## T008 acceptance 4: windowed, minimized (TestWindow) perf run of scenes/fx_demo.tscn with
## stress_rate = 20 extra hits/bounces per second on top of the scripted rally (>= 200 events
## in 10 s), all sounds on. 600 frames of 1/60 s, vsync and low-processor sleep off, each frame
## rendered with RenderingServer.force_draw(false, 1/60) (a minimized window does not present).
## Two passes on the same timeline: FX on, then fx_enabled = false; draw calls added by the FX
## = per-frame difference. Gates: >= 200 events, FX draw calls added <= 8.
##   Godot --path godot -s res://tests/visual/t008_perf.gd [-- --show]

const TestWindow := preload("res://tests/test_window.gd")
const FRAMES := 600
const DT := 1.0 / 60.0

var _fail := 0


func _initialize() -> void:
	create_timer(180.0, true, false, true).timeout.connect(func() -> void:
		print("T008_PERF FAIL watchdog")
		quit(2))
	_run.call_deferred()


func _gate(name: String, ok: bool, detail: String) -> void:
	if not ok:
		_fail += 1
	print("%s %s: %s" % ["PASS" if ok else "FAIL", name, detail])


func _pass(fx_on: bool) -> Dictionary:
	var demo = load("res://scenes/fx_demo.tscn").instantiate()
	demo.autoplay = false
	demo.stress_rate = 20.0
	demo.sound = true
	root.add_child(demo)
	demo.fx_enabled = fx_on
	for i in 5:
		await process_frame
	var times := PackedFloat32Array()
	var draws := PackedInt32Array()
	var prims := PackedInt32Array()
	var max_alive := 0
	for f in FRAMES:
		await process_frame # flush transforms (no draw: the window is minimized)
		var t0 := Time.get_ticks_usec()
		demo.tick(DT)
		RenderingServer.force_draw(false, DT)
		var t1 := Time.get_ticks_usec()
		times.append((t1 - t0) / 1000.0)
		draws.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		prims.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
		max_alive = maxi(max_alive, demo.hit_fx.alive_total())
	var out := {
		"times": times, "draws": draws, "prims": prims,
		"events": demo.stress_events + demo.events_fired, "stress": demo.stress_events,
		"scripted": demo.events_fired, "hits": demo.hit_fx.hits_total, "max_alive": max_alive,
		"plays": demo.sfx.plays_total, "skips": demo.sfx.cooldown_skips, "steals": demo.sfx.steals,
	}
	demo.queue_free()
	await process_frame
	return out


static func _stats(a: PackedFloat32Array, skip: int = 10) -> Dictionary:
	var s := 0.0
	var worst := 0.0
	var n := 0
	var sorted := Array(a.slice(skip))
	sorted.sort()
	for i in range(skip, a.size()):
		s += a[i]
		worst = maxf(worst, a[i])
		n += 1
	return {"avg": s / n, "max": worst, "p99": sorted[int(sorted.size() * 0.99) - 1]}


func _run() -> void:
	TestWindow.prepare(root)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	OS.low_processor_usage_mode = false
	await TestWindow.settle(root, 0.5)
	var on: Dictionary = await _pass(true)
	var off: Dictionary = await _pass(false)
	var st_on := _stats(on.times)
	var st_off := _stats(off.times)
	var added_max := 0
	var added_sum := 0.0
	var n := 0
	for i in range(10, FRAMES):
		var d: int = on.draws[i] - off.draws[i]
		added_max = maxi(added_max, d)
		added_sum += d
		n += 1
	var max_on := 0
	var max_off := 0
	for i in range(10, FRAMES):
		max_on = maxi(max_on, on.draws[i])
		max_off = maxi(max_off, off.draws[i])
	print("FX on : %d events in %.1f s (%d stress + %d scripted), %d hit FX calls, max live particles %d, sfx plays %d (cooldown drops %d, voice steals %d)" % [
			on.events, FRAMES * DT, on.stress, on.scripted, on.hits, on.max_alive, on.plays, on.skips, on.steals])
	print("FX on : wall ms/frame (tick + force_draw) avg %.2f, p99 %.2f, worst %.2f; draw calls max %d" % [st_on.avg, st_on.p99, st_on.max, max_on])
	print("FX off: wall ms/frame (tick + force_draw) avg %.2f, p99 %.2f, worst %.2f; draw calls max %d" % [st_off.avg, st_off.p99, st_off.max, max_off])
	print("FX draw calls added per frame: avg %.2f, max %d" % [added_sum / n, added_max])
	_gate("events_200", on.events >= 200, "%d hits/bounces in 10 s" % on.events)
	_gate("fx_draw_calls_le_8", added_max <= 8, "max %d draw calls added by the FX (gate <= 8)" % added_max)
	_gate("fx_off_spawns_nothing", off.hits == 0 and off.max_alive == 0, "fx_enabled=false pass: hit FX calls %d, live particles %d" % [off.hits, off.max_alive])
	_gate("frame_budget", st_on.avg < 16.7, "avg %.2f ms/frame (60 fps budget 16.7 ms)" % st_on.avg)
	print("T008_PERF %s (%d failed)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	quit(0 if _fail == 0 else 1)
