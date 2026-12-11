extends RefCounted
## Launcher presets: each solves, lands on the player's half at its target, and is repeatable.

const Launcher := preload("res://scripts/sim/launcher.gd")
const TS := preload("res://scripts/sim/table_spec.gd")


func test_presets_land_on_player_half(r) -> void:
	var t0 := Time.get_ticks_usec()
	var l := Launcher.new()
	for name in Launcher.ORDER:
		var shot := l.solve(name)
		var s := BallSim.new()
		l.fire(s, name)
		var first := {}
		for i in 240:
			var evs := s.step(1.0 / 60.0)
			if not evs.is_empty():
				first = evs[0]
				break
		var ok: bool = shot.ok and first.get("type", "") == "table" and first.get("side", -1) == TS.SIDE_PLAYER
		var tgt: Vector2 = Launcher.PRESETS[name].target
		var miss := Vector2(first.get("pos", Vector3.INF).x, first.get("pos", Vector3.INF).z).distance_to(tgt)
		r.check("launcher_%s" % name, ok and miss < 0.02,
				"%.1f m/s pitch %.2f deg yaw %.2f deg spin %s -> first event %s side %s at (x %.3f, z %.3f), target (%.2f, %.2f), miss %.4f m, flight %.3f s" % [
				Launcher.PRESETS[name].speed, shot.pitch_deg, shot.yaw_deg, shot.spin, first.get("type", "none"),
				str(first.get("side", "-")), first.get("pos", Vector3.ZERO).x, first.get("pos", Vector3.ZERO).z,
				tgt.x, tgt.y, miss, first.get("t", -1.0)])
	r.check("launcher_solve_time", true, "5 presets solved in %.1f ms" % ((Time.get_ticks_usec() - t0) / 1000.0))


func test_fire_is_repeatable(r) -> void:
	var l := Launcher.new()
	var a := BallSim.new()
	var b := BallSim.new()
	l.fire(a, "sidespin")
	l.fire(b, "sidespin")
	for i in 90:
		a.step(1.0 / 60.0)
		b.step(1.0 / 60.0)
	r.check("launcher_repeatable", a.pos == b.pos, "%s == %s" % [a.pos, b.pos])
