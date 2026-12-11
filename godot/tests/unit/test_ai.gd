extends RefCounted
## T005: AI opponent, reduced versions of the acceptance measurements so run_all stays fast
## (the full-size numbers come from tests/visual/t005_bench.gd). Same library, same code paths.

const TS := preload("res://scripts/sim/table_spec.gd")
const Tuning := preload("res://scripts/sim/tuning.gd")
const AiBench := preload("res://tests/visual/t005_bench_lib.gd")
const AiProfile := preload("res://scripts/ai/ai_profile.gd")
const AiPlayer := preload("res://scripts/ai/ai_player.gd")
const AiRally := preload("res://scripts/ai/ai_rally.gd")
const OpponentBatView := preload("res://scripts/ai/opponent_bat_view.gd")

var lib := AiBench.new()


func _gates(r, gates: Array, prefix: String) -> void:
	for g in gates:
		r.check(prefix + g.name, g.ok, g.detail)


func test_a_profiles(r) -> void:
	var lines := []
	var ok := true
	var prev: AiProfile = null
	for lv in 4:
		var p: AiProfile = load(AiBench.LEVEL_PATH % lv)
		ok = ok and p != null and p.level == lv
		if p == null:
			break
		lines.append("L%d %s: react %.2f s, move %.1f m/s / %.0f m/s2, aim %.3f, pitch %.3f, pace %.1f-%.1f" % [
				lv, p.display_name, p.reaction_time, p.move_speed, p.move_accel, p.aim_sigma, p.pitch_sigma, p.pace_min, p.pace_max])
		if prev != null:
			ok = ok and p.reaction_time < prev.reaction_time and p.move_speed > prev.move_speed \
					and p.aim_sigma < prev.aim_sigma and p.pitch_sigma < prev.pitch_sigma and p.pace_max > prev.pace_max
		prev = p
	r.check("ai_levels_load_and_scale", ok, " | ".join(lines))
	var base: AiProfile = load(AiBench.LEVEL_PATH % 2)
	var at: AiProfile = base.styled("attacker")
	var de: AiProfile = base.styled("defender")
	r.check("ai_styles_apply", at.preferred_depth < base.preferred_depth and de.preferred_depth > base.preferred_depth
			and at.pace_max > de.pace_max and de.chop_chance > at.chop_chance and base.style == "allround",
			"attacker depth %.2f pace %.1f chop %.2f | allround depth %.2f | defender depth %.2f pace %.1f chop %.2f" % [
			at.preferred_depth, at.pace_max, at.chop_chance, base.preferred_depth, de.preferred_depth, de.pace_max, de.chop_chance])


func test_b_determinism(r) -> void:
	_gates(r, lib.determinism(3), "ai_")


func test_c_serves(r) -> void:
	# 40 serves per level here (200 in the bench).
	var gates := lib.serves(40, 2)
	_gates(r, gates, "ai_")


func test_d_rally_and_returns(r) -> void:
	# Level 0 vs level 3 mirrored rallies, 24 points each: L3 rallies must be clearly longer.
	var means := []
	var lines := []
	for lv in [0, 3]:
		var a := lib.player(lv, 0, 500 + lv)
		var b := lib.player(lv, 1, 600 + lv)
		var ral := AiRally.new(lib.tuning, a, b)
		var tot := 0
		for i in 24:
			tot += int(ral.play_point((i / 2) % 2).strokes)
		means.append(tot / 24.0)
		lines.append("L%d %.2f strokes/point" % [lv, tot / 24.0])
	r.check("ai_rally_longer_at_level3", means[1] > means[0] * 1.5, ", ".join(lines))
	# 40 of the T003 bot's moderate shots per level (150 in the bench).
	var g := lib.returns_of_bot(40, 4)
	var det: String = g[0].detail
	var l3 := _pct(det, "L3 returned")
	var l0 := _pct(det, "L0 returned")
	r.check("ai_returns_ordered", l3 >= 80.0 and l0 < l3,
			"L0 %.0f%%, L3 %.0f%% (gates here: L3 >= 80%%, L0 < L3; bench at 150 shots: L3 >= 85%%, L0 40-70%%) | %s" % [l0, l3, det])


static func _pct(s: String, key: String) -> float:
	var i := s.find(key)
	if i < 0:
		return -1.0
	var j := s.find("(", i)
	var k := s.find("%", j)
	return float(s.substr(j + 1, k - j - 1))


func test_e_limits_and_cpu(r) -> void:
	_gates(r, lib.limits(), "ai_")
	var c := lib.cpu()
	r.check("ai_" + c.name, c.ok, c.detail)


func test_f_bat_view(r) -> void:
	# The floating bat view follows the AI's swing: phases, pose change, forehand flip,
	# celebrate / sulk, and never anything but a bat (no body/arm nodes).
	var tuning := Tuning.new()
	var ai := AiPlayer.new(AiBench.profile(3), tuning, TS.SIDE_OPPONENT, 9)
	var v := OpponentBatView.new()
	r.root.add_child(v)
	v.setup(ai, tuning)
	var rally := AiRally.new(tuning, AiPlayer.new(AiBench.profile(3), tuning, TS.SIDE_PLAYER, 10), ai)
	rally.begin_point(0)
	var phases := {}
	var closes := {}
	var sides := {}
	var dt := 1.0 / 120.0
	for i in 120 * 8:
		var res := rally.tick(dt)
		v.update_view(dt)
		var ph: String = v.pose.phase
		phases[ph] = int(phases.get(ph, 0)) + 1
		closes[ph] = v.pose.close_deg
		sides[v.forehand] = true
		if not res.is_empty():
			break
	var y0 := v.global_position.y
	v.celebrate()
	var ymax := y0
	for i in 30:
		v.update_view(dt)
		ymax = maxf(ymax, v.global_position.y)
	v.sulk()
	var ymin := v.global_position.y
	for i in 60:
		v.update_view(dt)
		ymin = minf(ymin, v.global_position.y)
	var meshes := v.find_children("*", "MeshInstance3D", true, false)
	var names := []
	for m in meshes:
		names.append(m.name)
	var phase_ok: bool = phases.has("backswing") and phases.has("swing") and phases.has("follow")
	r.check("ai_bat_view_swing_phases", phase_ok and absf(float(closes.get("backswing", 0.0)) - float(closes.get("follow", 0.0))) > 20.0,
			"phase frames %s, face close at the end of each phase %s (deg), model %s" % [phases, closes, v.model_source])
	r.check("ai_bat_view_celebrate_sulk", ymax > y0 + 0.03 and ymin < y0 - 0.05,
			"rest y %.3f, celebrate peak %.3f, sulk low %.3f" % [y0, ymax, ymin])
	var bat_only := true
	for n in names:
		var ln := String(n).to_lower()
		if "arm" in ln or "hand" in ln or "body" in ln or "head" in ln:
			bat_only = false
	r.check("ai_bat_view_bat_only", bat_only and meshes.size() <= 8, "mesh nodes: %s (AGENTS rule 11: floating bat only)" % [names])
	v.queue_free()
