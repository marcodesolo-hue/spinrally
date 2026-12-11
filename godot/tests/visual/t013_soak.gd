extends SceneTree
## T013 acceptance 4 (negative): a 20 s live match vs the AI (level 1 all-round, neon_rooftop)
## in a minimized window (TestWindow); the T004 PlayerBot drives the cursor with injected mouse
## motion. Every frame:
##   - the face of each bat the camera sees (sign of dot(red normal, eye - drawn bat)) is
##     sampled; a change red <-> black is counted (gate: 0 for both bats; player sees black,
##     opponent shows red)
##   - when a ribbon is drawn and the ball is on screen, the frame is rendered with the ribbons
##     on and off and the ball's pixel compared (gate: never changed by > 0.12, as T010)
## Frames are stepped by hand (main.tick(1/60)), each followed by one process frame so the
## renderer has the tick's transforms before the draw.
##   Godot --path godot -s res://tests/visual/t013_soak.gd [-- --seconds=20] [--venue=id]

const TestWindow := preload("res://tests/test_window.gd")
const PlayerBot := preload("res://scripts/match/player_bot.gd")
const DT := 1.0 / 60.0

var _fail := 0


func _initialize() -> void:
	create_timer(400.0, true, false, true).timeout.connect(func() -> void:
		print("T013_SOAK FAIL watchdog")
		quit(2))
	_run.call_deferred()


func _arg(name: String, def: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % name):
			return a.trim_prefix("--%s=" % name)
	return def


func _gate(name: String, ok: bool, detail: String) -> void:
	if not ok:
		_fail += 1
	print("%s %s: %s" % ["PASS" if ok else "FAIL", name, detail])


static func _face(pivot: Node3D, eye: Vector3) -> float:
	return signf(pivot.global_transform.basis.z.dot(eye - pivot.global_position))


func _run() -> void:
	TestWindow.prepare(root)
	var seconds := float(_arg("seconds", "20"))
	var main = load("res://scenes/main.tscn").instantiate()
	main.mode = "match"
	main.autoplay = false
	main.capture_mouse = false
	main.venue_id = _arg("venue", "neon_rooftop")
	main.ai_level = 1
	main.ai_style = "allround"
	main.quality = "medium"
	main.machine_seed = 77
	main.intro = false
	main.sound = false
	root.add_child(main)
	var cam: Camera3D = main.play_camera
	var bot := PlayerBot.new(31)
	bot.time_sigma = 0.012
	bot.speed_range = Vector2(2.8, 5.5)
	bot.miss_chance = 0.04
	var s = main.match_session
	var n := int(seconds / DT)
	var pv_player: Node3D = main.bat.get_node("Pivot")
	var pv_opp: Node3D = main.opp_bat.get_node("Pivot")
	var last := {"player": 0.0, "opp": 0.0}
	var switches := {"player": 0, "opp": 0}
	var seen := {"player": {}, "opp": {}}
	var roll_range := Vector2(INF, -INF)
	var opp_roll_range := Vector2(INF, -INF)
	var max_off := 0.0
	var ribbon_frames := 0
	var covered := 0
	var worst_dc := 0.0
	var hits := 0
	var ribbon_seen := 0
	for f in n:
		var p: Vector3 = bot.bat_for(s, DT)
		var ev := InputEventMouseMotion.new()
		ev.position = cam.unproject_position(p)
		ev.global_position = ev.position
		Input.parse_input_event(ev)
		await process_frame
		var evs: Array = main.tick(DT)
		for e in evs:
			if e.type == "hit" and e.id == 0:
				hits += 1
		var eye := cam.global_position
		for k in [["player", pv_player], ["opp", pv_opp]]:
			var sg := _face(k[1], eye)
			seen[k[0]][sg] = true
			if last[k[0]] != 0.0 and sg != last[k[0]]:
				switches[k[0]] += 1
			last[k[0]] = sg
		roll_range = Vector2(minf(roll_range.x, main.bat.roll_deg), maxf(roll_range.y, main.bat.roll_deg))
		opp_roll_range = Vector2(minf(opp_roll_range.x, main.opp_bat.roll_deg), maxf(opp_roll_range.y, main.opp_bat.roll_deg))
		max_off = maxf(max_off, (main.bat.visual_offset - main.bat.arc_offset(main.bat.contact_pos)).length())
		# Ribbon vs ball: same frame, ribbons on and off.
		var rib_on: bool = main.ribbon_player.visible or main.ribbon_opp.visible
		var bp: Vector3 = main.ball.global_position
		if rib_on and main.ball.visible and not cam.is_position_behind(bp):
			await process_frame # flush this tick's transforms to the renderer
			var vs := root.get_visible_rect().size
			var sp := cam.unproject_position(bp)
			if sp.x >= 0.0 and sp.y >= 0.0 and sp.x < vs.x and sp.y < vs.y:
				ribbon_frames += 1
				var a := TestWindow.capture(root.get_viewport())
				var vp: bool = main.ribbon_player.visible
				var vo: bool = main.ribbon_opp.visible
				main.ribbon_player.visible = false
				main.ribbon_opp.visible = false
				var b := TestWindow.capture(root.get_viewport())
				main.ribbon_player.visible = vp
				main.ribbon_opp.visible = vo
				var q := Vector2i(sp * Vector2(a.get_size()) / vs)
				var c1 := a.get_pixelv(q)
				var c2 := b.get_pixelv(q)
				var dc := Vector3(c1.r - c2.r, c1.g - c2.g, c1.b - c2.b).length()
				worst_dc = maxf(worst_dc, dc)
				# Sanity: the toggle really removes the ribbon (some pixels change, 8-px grid).
				var changed := 0
				for gy in range(0, a.get_height(), 8):
					for gx in range(0, a.get_width(), 8):
						var g1 := a.get_pixel(gx, gy)
						var g2 := b.get_pixel(gx, gy)
						if absf(g1.r - g2.r) + absf(g1.g - g2.g) + absf(g1.b - g2.b) > 0.1:
							changed += 1
				if changed > 0:
					ribbon_seen += 1
				if dc > 0.12:
					covered += 1
					print("  frame %d: ribbon changed the ball pixel by %.2f" % [f, dc])
		else:
			RenderingServer.force_draw(false, DT)
	print("soak %d frames (%.0f s), player hits %d, rally hits %s, score %s" % [n, seconds, hits, s.hits, s.score.points])
	print("player bat: faces seen %s, roll %.1f..%.1f deg, largest lunge+follow offset %.3f m" % [
			seen.player.keys(), roll_range.x, roll_range.y, max_off])
	print("opponent bat: faces seen %s, own-frame roll %.1f..%.1f deg" % [seen.opp.keys(), opp_roll_range.x, opp_roll_range.y])
	print("face switch count: player %d, opponent %d" % [switches.player, switches.opp])
	_gate("t013_soak_no_face_switch", switches.player == 0 and switches.opp == 0 and seen.player.keys() == [-1.0] \
			and seen.opp.keys() == [1.0], "player %d, opponent %d switches over %d frames" % [switches.player, switches.opp, n])
	_gate("t013_soak_ribbon_never_covers_ball", covered == 0 and ribbon_frames > 0,
			"%d frames with a ribbon drawn and the ball on screen (toggling the ribbons changed the image in %d of them); ball pixel changed in %d (worst %.3f, gate 0.12)" % [
			ribbon_frames, ribbon_seen, covered, worst_dc])
	_gate("t013_soak_rally_played", hits >= 5, "player hits %d" % hits)
	print("T013_SOAK %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	quit(0 if _fail == 0 else 1)
