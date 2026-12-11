extends SceneTree
## T006 acceptance 2: per venue, rendered triangles and draw calls from the preview scene
## (play camera, Medium = quality_high off) and ms/frame over 300 frames, minimized window.
##   Godot --path godot -s res://tests/visual/t006_perf.gd -- [--venue=id[,id]] [--frames=300] [--high]
## Loop as in t001_frametime.gd: vsync off, no low-processor sleep, each frame
## RenderingServer.force_draw(false, 1/60) then one process frame; wall ms per frame reported.
## Counts are read right after a forced draw (AGENTS render-side rule): total over all passes
## (RenderingServer.get_rendering_info) and the visible (colour) pass only
## (viewport_get_render_info VISIBLE). Gates (brief): visible triangles <= 150k,
## total draw calls <= 120.

const TestWindow := preload("res://tests/test_window.gd")
const ALL := ["neon_rooftop", "sunset_boardwalk", "snow_lodge", "grand_dome", "arcade_hall"]
const DRAW_STEP := 1.0 / 60.0

var _fail := 0


func _initialize() -> void:
	create_timer(300.0, true, false, true).timeout.connect(func() -> void:
		print("T006_PERF FAIL watchdog")
		quit(2))
	_run.call_deferred()


func _run() -> void:
	TestWindow.prepare(root)
	var ids: Array = ALL.duplicate()
	var frames := 300
	var high := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--venue="):
			ids = Array(a.trim_prefix("--venue=").split(","))
		elif a.begins_with("--frames="):
			frames = int(a.trim_prefix("--frames="))
		elif a == "--high":
			high = true
	var preview = (load("res://scenes/venue_preview.tscn") as PackedScene).instantiate()
	preview.auto_load = false
	root.add_child(preview)
	var vp := root.get_viewport_rid()
	var sleep_us := OS.low_processor_usage_mode_sleep_usec
	OS.low_processor_usage_mode_sleep_usec = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	RenderingServer.viewport_set_measure_render_time(vp, true)
	print("quality: %s, viewport %s" % ["High" if high else "Medium", root.get_visible_rect().size])
	for id in ids:
		preview.load_venue(id, high)
		for i in 30:   # probe + radiance settle
			RenderingServer.force_draw(false, DRAW_STEP)
			await process_frame
		RenderingServer.force_draw(false, DRAW_STEP)
		var tris_total := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		var draws_total := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		var objs_total := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)
		var tris_vis := RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE,
				RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
		var draws_vis := RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE,
				RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
		var draws_shadow := RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW,
				RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
		var tris_shadow := RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW,
				RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
		var cpu := 0.0
		var gpu := 0.0
		var worst := 0.0
		var t0 := Time.get_ticks_usec()
		var last := t0
		for f in frames:
			RenderingServer.force_draw(false, DRAW_STEP)
			await process_frame
			cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu()
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
			var now := Time.get_ticks_usec()
			worst = maxf(worst, (now - last) / 1000.0)
			last = now
		var wall_ms := (Time.get_ticks_usec() - t0) / 1000.0
		# Uncapped: the process loop above is paced by the 120 Hz display even with vsync off
		# (as in T001). Back-to-back force_draws without process frames measure render
		# throughput; the RenderingDevice blocks when its frames in flight are used up, so the
		# wall time per draw approaches the real CPU+GPU cost.
		var t1 := Time.get_ticks_usec()
		for f in frames:
			RenderingServer.force_draw(false, DRAW_STEP)
		var tight_ms := (Time.get_ticks_usec() - t1) / 1000.0 / frames
		# Worst-case camera: the wide overview sees the whole stands / city / crowd.
		var cam := Camera3D.new()
		cam.fov = 60.0
		preview.add_child(cam)
		cam.look_at_from_position(Vector3(4.2, 4.4, 8.6), Vector3(0, 0.6, -3.0), Vector3.UP)
		cam.current = true
		for i in 4:
			RenderingServer.force_draw(false, DRAW_STEP)
			await process_frame
		RenderingServer.force_draw(false, DRAW_STEP)
		var w_tris := RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE,
				RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
		var w_draws := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		var t2 := Time.get_ticks_usec()
		for f in 120:
			RenderingServer.force_draw(false, DRAW_STEP)
		var w_ms := (Time.get_ticks_usec() - t2) / 1000.0 / 120.0
		cam.free()
		preview.camera.make_current()
		var info: Dictionary = preview.venue.info()
		var scene_tris := _scene_tris(preview)
		print("%s: analytic scene triangles (mesh tris x MultiMesh instances, all visible geometry incl. table/ball): %d" % [id, scene_tris])
		print("%s: visible pass %d tris / %d draw calls; shadow pass %d tris / %d draws; all passes %d tris / %d draw calls / %d objects; crowd %d paddles, %d lights" % [
				id, tris_vis, draws_vis, tris_shadow, draws_shadow, tris_total, draws_total, objs_total, info.crowd, info.lights])
		print("%s: %d frames, avg %.3f ms/frame (%.0f fps, display-paced), worst %.3f ms, render cpu %.3f ms; uncapped %.3f ms/frame (%.0f fps)" % [
				id, frames, wall_ms / frames, 1000.0 * frames / wall_ms, worst, cpu / frames, tight_ms, 1000.0 / tight_ms])
		print("%s: wide overview camera (worst case): %d visible tris, %d draw calls, uncapped %.3f ms/frame" % [
				id, w_tris, w_draws, w_ms])
		var tris_gate := maxi(tris_vis, scene_tris)
		var ok_tris := tris_gate <= 150000
		var ok_draws := draws_total <= 120
		if not (ok_tris and ok_draws):
			_fail += 1
		print("%s %s perf_budget: triangles %d (max of rendered %d and analytic %d, <= 150000), draw calls %d (<= 120)" % [
				"PASS" if ok_tris and ok_draws else "FAIL", id, tris_gate, tris_vis, scene_tris, draws_total])
	OS.low_processor_usage_mode_sleep_usec = sleep_us
	RenderingServer.viewport_set_measure_render_time(vp, false)
	print("T006_PERF %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	quit(0 if _fail == 0 else 1)


## Godot's render info counts a MultiMesh draw's primitives once, not per instance, so the
## gate also uses this count: triangles of every visible mesh times its instance count.
func _scene_tris(n: Node) -> int:
	var total := 0
	for g in n.find_children("*", "GeometryInstance3D", true, false):
		var gi := g as GeometryInstance3D
		if not gi.is_visible_in_tree():
			continue
		var mesh: Mesh = null
		var count := 1
		if gi is MeshInstance3D:
			mesh = (gi as MeshInstance3D).mesh
		elif gi is MultiMeshInstance3D:
			var mm := (gi as MultiMeshInstance3D).multimesh
			mesh = mm.mesh
			count = mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
		elif gi is GPUParticles3D:
			mesh = (gi as GPUParticles3D).draw_pass_1
			count = (gi as GPUParticles3D).amount
		if mesh == null:
			continue
		var t := 0
		for i in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(i)
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			t += idx.size() / 3 if idx.size() > 0 else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
		total += t * count
	return total
