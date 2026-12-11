extends RefCounted
## T008 acceptance 1, 3 and 5 (headless): bat ribbon buffer + fade timing, slow-mo curve,
## sfx cooldown + pitch mapping, pool caps after 500 events, fx_enabled = false, ribbon
## threshold negative, ball trail clear of the ball, and the audio list (duration, peak dBFS,
## source/licence) read from every file in res://assets/audio/.

const RibbonStrip := preload("res://scripts/fx/ribbon_strip.gd")
const BatRibbon := preload("res://scripts/fx/bat_ribbon.gd")
const BallTrail := preload("res://scripts/fx/ball_trail.gd")
const HitFx := preload("res://scripts/fx/hit_fx.gd")
const SlowMo := preload("res://scripts/fx/slowmo.gd")
const Sfx := preload("res://scripts/audio/sfx.gd")
const Tuning := preload("res://scripts/sim/tuning.gd")
const TS := preload("res://scripts/sim/table_spec.gd")

const DT := 1.0 / 60.0


# ---------------------------------------------------------------- ribbon

func test_a_ribbon_buffer(r) -> void:
	var s := RibbonStrip.new(8)
	for i in 20:
		s.push(Vector3(i, 0, 0), i * 0.01)
	r.check("a_buffer_capped", s.count == 8 and s.get_pos(0).x == 19.0 and s.get_pos(7).x == 12.0,
			"20 pushes into capacity 8: count %d, newest x %.0f, oldest x %.0f (want 8, 19, 12)" % [s.count, s.get_pos(0).x, s.get_pos(s.count - 1).x])
	s.prune(0.19, 0.035)
	r.check("a_buffer_prune", s.count == 4 and s.get_pos(s.count - 1).x == 16.0,
			"prune to 35 ms at t 0.19: count %d, oldest x %.0f (want 4, 16)" % [s.count, s.get_pos(s.count - 1).x])
	# Catmull-Rom passes through its control points and smooths between them.
	var p0 := Vector3(0, 0, 0)
	var p1 := Vector3(1, 0, 0)
	var p2 := Vector3(2, 1, 0)
	var p3 := Vector3(3, 1, 0)
	var a := RibbonStrip.catmull_rom(p0, p1, p2, p3, 0.0)
	var b := RibbonStrip.catmull_rom(p0, p1, p2, p3, 1.0)
	var m := RibbonStrip.catmull_rom(p0, p1, p2, p3, 0.5)
	r.check("a_catmull_rom", a.is_equal_approx(p1) and b.is_equal_approx(p2) and absf(m.y - 0.5) < 1e-5 and absf(m.x - 1.5) < 1e-5,
			"t0 %s t1 %s t0.5 %s" % [a, b, m])
	var n := s.build_spine(4)
	r.check("a_spine_subdiv", n == (s.count - 1) * 4 + 1 and is_equal_approx(s.spine_u(0), 1.0) and is_equal_approx(s.spine_u(n - 1), 0.0),
			"%d samples x 4 subdiv -> %d spine points, u head %.2f tail %.2f" % [s.count, n, s.spine_u(0), s.spine_u(n - 1)])


func test_b_ribbon_fade(r) -> void:
	var rb := BatRibbon.new()
	var p := Vector3.ZERO
	# Fast swing: 5 m/s for 10 frames.
	var frames_to_full := -1
	for i in 10:
		p += Vector3(0, 5.0 * DT, 0)
		rb.advance(DT, p)
		if frames_to_full < 0 and rb.level >= 1.0:
			frames_to_full = i
	r.check("b_fade_in", rb.level == 1.0 and frames_to_full <= 3,
			"level %.2f after 10 frames at 5 m/s, full after frame %d (fade-in %.0f ms)" % [rb.level, frames_to_full, BatRibbon.FADE_IN * 1000.0])
	var samples_fast: int = rb.strip().count
	var span: float = rb.strip().get_time(0) - rb.strip().get_time(samples_fast - 1)
	r.check("b_buffer_span", span <= rb.trail_time + 1e-4 and samples_fast >= 7,
			"%d samples spanning %.3f s (trail_time %.2f s)" % [samples_fast, span, rb.trail_time])
	# Stop: level must reach 0 after fade_out (0.15 s), not before 0.13 s.
	var t := 0.0
	var gone_at := -1.0
	for i in 30:
		rb.advance(DT, p)
		t += DT
		if gone_at < 0.0 and rb.level <= 0.0:
			gone_at = t
	r.check("b_fade_out_timing", gone_at >= 0.13 and gone_at <= 0.15 + DT + 1e-4,
			"after the bat stops the ribbon reaches 0 at %.3f s (fade_out %.2f s)" % [gone_at, rb.fade_out])
	r.check("b_fade_out_clears", rb.strip().count == 0, "samples after fade-out: %d" % rb.strip().count)
	# set_speed overrides the measured speed.
	rb.set_speed(9.0)
	rb.advance(DT, p)
	r.check("b_set_speed", rb.speed == 9.0 and rb.level > 0.0, "set_speed(9) with a still bat: speed %.1f, level %.2f" % [rb.speed, rb.level])
	rb.free()


func test_c_ribbon_negative_below_threshold(r) -> void:
	var tree: SceneTree = r
	var rb := BatRibbon.new()
	rb.autoplay = false
	var target := Node3D.new()
	tree.root.add_child(target)
	tree.root.add_child(rb)
	rb.track(target)
	var max_level := 0.0
	var max_verts := 0
	var any_visible := false
	# 2 s of movement just under the threshold (2.2 m/s): 2.1 m/s, varying direction.
	for i in 120:
		var a := i * 0.1
		target.position += Vector3(cos(a), sin(a), 0).normalized() * 2.1 * DT
		rb.tick(DT)
		max_level = maxf(max_level, rb.level)
		max_verts = maxi(max_verts, rb.vertex_count)
		any_visible = any_visible or rb.visible
	r.check("c_ribbon_never_below_threshold", max_level == 0.0 and max_verts == 0 and not any_visible,
			"120 frames at 2.1 m/s (threshold %.1f): max level %.2f, max verts %d, ever visible %s" % [rb.speed_threshold, max_level, max_verts, any_visible])
	# Same node fast: it shows (control for the negative).
	for i in 6:
		target.position += Vector3(0, 6.0 * DT, 0)
		rb.tick(DT)
	r.check("c_ribbon_shows_above_threshold", rb.visible and rb.vertex_count > 0,
			"6 frames at 6 m/s: visible %s, %d verts" % [rb.visible, rb.vertex_count])
	# fx_enabled = false: cleared and stays off even while fast.
	rb.fx_enabled = false
	for i in 6:
		target.position += Vector3(0, 6.0 * DT, 0)
		rb.tick(DT)
	r.check("c_ribbon_disabled", not rb.visible and rb.strip().count == 0,
			"fx_enabled=false: visible %s, samples %d" % [rb.visible, rb.strip().count])
	rb.queue_free()
	target.queue_free()


# ---------------------------------------------------------------- ball trail

func test_d_ball_trail(r) -> void:
	var tree: SceneTree = r
	var tr := BallTrail.new()
	tr.autoplay = false
	tree.root.add_child(tr)
	# Smash: 20 m/s along -Z with a little drop.
	var p := Vector3(0, 1.1, 1.5)
	var worst := INF
	var max_heat := 0.0
	for i in 12:
		p += Vector3(0, -0.5 * DT, -20.0 * DT)
		tr.push(p, DT)
		if tr.vertex_count > 0:
			worst = minf(worst, tr.min_distance_to(p))
		max_heat = maxf(max_heat, tr.heat)
	r.check("d_trail_smash_hot", tr.visible and max_heat > 0.99,
			"20 m/s: visible %s, heat %.2f, verts %d" % [tr.visible, max_heat, tr.vertex_count])
	r.check("d_trail_clear_of_ball", worst > TS.BALL_R,
			"nearest trail edge %.3f m from the ball centre (ball r %.3f)" % [worst, TS.BALL_R])
	tr.reset()
	var shown := false
	for i in 60:
		p += Vector3(0, 0, -4.0 * DT)
		tr.push(p, DT)
		shown = shown or tr.visible
	r.check("d_trail_none_when_slow", not shown, "4 m/s for 1 s (min %.1f m/s): ever visible %s" % [tr.min_speed, shown])
	tr.fx_enabled = false
	for i in 10:
		p += Vector3(0, 0, -20.0 * DT)
		tr.push(p, DT)
	r.check("d_trail_disabled", not tr.visible and tr.vertex_count == 0, "fx_enabled=false at 20 m/s: visible %s" % tr.visible)
	tr.queue_free()


# ---------------------------------------------------------------- hit FX pools

func test_e_hit_fx_pools(r) -> void:
	var tree: SceneTree = r
	var fx := HitFx.new()
	fx.autoplay = false
	tree.root.add_child(fx)
	var cap: int = fx.capacity()
	var shakes := [0]
	var wobbles := [0]
	fx.shake_requested.connect(func(_s, _d): shakes[0] += 1)
	fx.net_wobble.connect(func(_p, _s): wobbles[0] += 1)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var max_alive := 0
	var max_sparks := 0
	var max_rings := 0
	var max_puffs := 0
	var max_visible := 0
	# 500 events, 4 per frame (far denser than play: 240 events/s).
	for i in 500:
		var p := Vector3(rng.randf_range(-0.7, 0.7), 0.9, rng.randf_range(-1.3, 1.3))
		match i % 4:
			0, 1:
				fx.hit(p, rng.randf_range(4, 24), Vector3(0, 0.2, -1), i % 2, i % 40 == 0)
			2:
				fx.bounce(Vector3(p.x, TS.TOP_Y + TS.BALL_R, p.z), rng.randf_range(3, 16))
			3:
				fx.net_hit(Vector3(p.x, TS.NET_TOP_Y, 0), 6.0)
		if i % 4 == 3:
			fx.tick(DT)
			max_alive = maxi(max_alive, fx.alive_total())
			max_sparks = maxi(max_sparks, fx.sparks.alive_count())
			max_rings = maxi(max_rings, fx.rings.alive_count())
			max_puffs = maxi(max_puffs, fx.puffs.alive_count())
			max_visible = maxi(max_visible, fx.visible_instances)
	var spawned: int = fx.sparks.spawned + fx.rings.spawned + fx.puffs.spawned
	var stolen: int = fx.sparks.stolen + fx.rings.stolen + fx.puffs.stolen
	r.check("e_pools_capped", max_sparks <= HitFx.SPARK_CAP and max_rings <= HitFx.RING_CAP and max_puffs <= HitFx.PUFF_CAP and fx.capacity() == cap and fx.multimesh.instance_count == cap,
			"500 events: %d particles spawned, %d reused; max alive sparks %d/%d rings %d/%d puffs %d/%d, max drawn %d, MultiMesh instances %d -> %d" % [
			spawned, stolen, max_sparks, HitFx.SPARK_CAP, max_rings, HitFx.RING_CAP, max_puffs, HitFx.PUFF_CAP, max_visible, cap, fx.multimesh.instance_count])
	r.check("e_children_fixed", fx.get_child_count() == 0, "hit FX child nodes after 500 events: %d (all in one MultiMesh)" % fx.get_child_count())
	r.check("e_signals", shakes[0] > 0 and wobbles[0] == 125, "shake requests %d, net wobbles %d (125 net hits)" % [shakes[0], wobbles[0]])
	for i in 60:
		fx.tick(DT)
	r.check("e_pools_drain", fx.alive_total() == 0 and fx.visible_instances == 0, "1 s after the last event: alive %d" % fx.alive_total())
	# Speed scaling: a faster hit gets more sparks; a big shot adds the shockwave.
	var n_slow := _sparks_for(fx, 5.0, false)
	var n_fast := _sparks_for(fx, 14.0, false)
	var n_big := _sparks_for(fx, 18.0, false)
	var rings_big: int = fx.rings.alive_count()
	r.check("e_scaled_by_speed", n_slow < n_fast and n_fast < n_big and rings_big == 3,
			"sparks at 5 / 14 / 18 m/s: %d / %d / %d; rings at 18 m/s: %d (flash + shockwave + echo)" % [n_slow, n_fast, n_big, rings_big])
	# Negative: disabled -> nothing spawns.
	fx.clear()
	fx.fx_enabled = false
	var before: int = fx.sparks.spawned + fx.rings.spawned + fx.puffs.spawned
	for i in 50:
		fx.hit(Vector3(0, 1, 1), 20.0, Vector3.FORWARD, 0, true)
		fx.bounce(Vector3(0, TS.TOP_Y + TS.BALL_R, 0.5), 10.0)
		fx.net_hit(Vector3(0, TS.NET_TOP_Y, 0), 8.0)
	fx.tick(DT)
	var after: int = fx.sparks.spawned + fx.rings.spawned + fx.puffs.spawned
	r.check("e_disabled_spawns_nothing", after == before and fx.alive_total() == 0 and fx.visible_instances == 0 and not fx.visible,
			"fx_enabled=false, 150 events: spawned %d -> %d, alive %d, drawn %d" % [before, after, fx.alive_total(), fx.visible_instances])
	fx.queue_free()


func _sparks_for(fx, speed: float, perfect: bool) -> int:
	fx.clear()
	fx.hit(Vector3(0, 1, 1.5), speed, Vector3(0, 0.1, -1), 0, perfect)
	return fx.sparks.alive_count()


func test_f_sparks_avoid_ball_path(r) -> void:
	var fx := HitFx.new()
	var d := Vector3(0.1, 0.2, -1).normalized()
	fx.hit(Vector3(0, 1, 1.5), 20.0, d, 0, false)
	var worst := -1.0
	for i in fx.sparks.cap:
		if fx.sparks.alive(i):
			worst = maxf(worst, fx.sparks.vel[i].normalized().dot(d))
	r.check("f_sparks_away_from_ball", worst <= 0.0,
			"largest spark direction . ball direction = %.3f (must be <= 0)" % worst)
	fx.free()


# ---------------------------------------------------------------- slow-mo

func test_g_slowmo_curve(r) -> void:
	var tuning := Tuning.new()
	tuning.speed_scale = 0.8 # a non-default base must be restored exactly
	var sm := SlowMo.new()
	sm.setup(tuning)
	sm.request(1.0, 0.25)
	var expect := {0.0: 1.0, 0.06: 0.625, 0.12: 0.25, 0.5: 0.25, 0.7: 0.25, 0.85: 0.625, 1.0: 1.0}
	var lines := PackedStringArray()
	var ok := true
	for t in expect:
		var v: float = sm.factor_at(t)
		lines.append("f(%.2f)=%.3f" % [t, v])
		ok = ok and absf(v - float(expect[t])) < 1e-3
	r.check("g_curve_values", ok, " ".join(lines) + " (want 1, .625, .25, .25, .25, .625, 1)")
	var mono_in := true
	var mono_out := true
	var prev := 1.0
	for i in range(1, 13):
		var v := sm.factor_at(i * 0.01)
		mono_in = mono_in and v <= prev + 1e-6
		prev = v
	prev = 0.25
	for i in range(0, 31):
		var v := sm.factor_at(0.7 + i * 0.01)
		mono_out = mono_out and v >= prev - 1e-6
		prev = v
	r.check("g_curve_monotonic", mono_in and mono_out, "ease-in non-increasing %s, ease-out non-decreasing %s" % [mono_in, mono_out])
	# Drive it in real frames: speed_scale follows base * factor, then is restored.
	var mid := 0.0
	var finished := [false]
	sm.finished.connect(func(): finished[0] = true)
	for i in 30:
		sm.advance(DT)
		if i == 20:
			mid = tuning.speed_scale
	r.check("g_scales_sim", absf(mid - 0.8 * 0.25) < 1e-4, "speed_scale mid-hold %.4f (base 0.8 x 0.25 = 0.2)" % mid)
	for i in 40:
		sm.advance(DT)
	r.check("g_restores", not sm.active and finished[0] and tuning.speed_scale == 0.8,
			"after 70 frames: active %s, finished signal %s, speed_scale %.4f (base 0.8)" % [sm.active, finished[0], tuning.speed_scale])
	# The sim stays deterministic: same substeps per simulated second at any scale.
	var a := BallSim.new(Tuning.new())
	var b_t := Tuning.new()
	var b := BallSim.new(b_t)
	a.launch(Vector3(0, 1, 1.2), Vector3(0, 2, -6), Vector3(30, 0, 0))
	b.launch(Vector3(0, 1, 1.2), Vector3(0, 2, -6), Vector3(30, 0, 0))
	for i in 30:
		a.step(DT)
	b_t.speed_scale = 0.25
	for i in 120:
		b.step(DT)
	r.check("g_sim_deterministic", a.ticks == b.ticks and a.pos.is_equal_approx(b.pos),
			"0.5 s at 1x: %d substeps, pos %s; 2 s real at 0.25x: %d substeps, pos %s" % [a.ticks, a.pos, b.ticks, b.pos])
	sm.free()


# ---------------------------------------------------------------- sound bank

func test_h_sfx(r) -> void:
	var tree: SceneTree = r
	var sfx := Sfx.new()
	tree.root.add_child(sfx)
	sfx.clock_override_ms = 1000
	var a: bool = sfx.bat_hit(0.8)
	sfx.clock_override_ms = 1020
	var b: bool = sfx.bat_hit(0.8)
	r.check("h_cooldown_20ms", a and not b and sfx.plays_total == 1,
			"two bat hits 20 ms apart: first %s, second %s, plays %d" % [a, b, sfx.plays_total])
	sfx.clock_override_ms = 1060
	var c: bool = sfx.bat_hit(0.8)
	r.check("h_cooldown_expires", c and sfx.plays_total == 2, "third hit 60 ms after the first: %s" % c)
	var mono := true
	var prev_p := 0.0
	var prev_v := -INF
	var samples := PackedStringArray()
	for i in 26:
		var pw := i * 0.05
		var p := Sfx.hit_pitch(pw)
		var v := Sfx.hit_volume_db(pw)
		mono = mono and p > prev_p and v >= prev_v
		prev_p = p
		prev_v = v
		if i % 5 == 0:
			samples.append("%.2f->x%.3f/%.1fdB" % [pw, p, v])
	r.check("h_pitch_monotonic", mono and Sfx.hit_pitch(0.0) < Sfx.hit_pitch(1.25),
			"power -> pitch/volume (26 steps 0..1.25, strictly rising pitch): " + " ".join(samples))
	# Pool cap: 500 events across every kind.
	var voices: int = sfx.voice_count()
	var children: int = sfx.get_child_count()
	var kinds := ["bat_hit", "bat_edge", "table_bounce", "net_touch", "floor_bounce", "serve_toss", "point_won", "point_lost", "cheer", "ooh", "applause", "ui_click", "ui_hover"]
	var t := 2000
	for i in 500:
		t += 37
		sfx.clock_override_ms = t
		sfx.play(kinds[i % kinds.size()])
	r.check("h_voice_pool_capped", sfx.voice_count() == voices and sfx.get_child_count() == children,
			"500 events: voices %d -> %d, child nodes %d -> %d, plays %d, cooldown drops %d, steals %d" % [voices, sfx.voice_count(), children, sfx.get_child_count(), sfx.plays_total, sfx.cooldown_skips, sfx.steals])
	var missing := PackedStringArray()
	for ev in Sfx.EVENTS.values():
		for f in ev.files:
			if not sfx.streams.has(f):
				missing.append(f)
	for f in Sfx.LOOPS.values():
		if not sfx.streams.has(f):
			missing.append(f)
	r.check("h_all_streams_loaded", missing.is_empty() and sfx.streams.size() == 22, # T010: + music_menu_loop
			"%d streams loaded (%s); missing: %s" % [sfx.streams.size(), sfx.load_report[0].source if sfx.load_report.size() > 0 else "-", ", ".join(missing)])
	var amb: AudioStreamWAV = sfx.streams.get("crowd_ambience_loop")
	r.check("h_loops", amb != null and amb.loop_mode == AudioStreamWAV.LOOP_FORWARD and amb.loop_end > 0,
			"ambience loop mode %d, loop_end %d frames" % [amb.loop_mode if amb else -1, amb.loop_end if amb else -1])
	sfx.enabled = false
	var before: int = sfx.plays_total
	sfx.clock_override_ms = t + 10000
	sfx.bat_hit(1.0)
	sfx.table_bounce()
	r.check("h_disabled", sfx.plays_total == before, "enabled=false: plays %d -> %d" % [before, sfx.plays_total])
	var buses := []
	for i in AudioServer.bus_count:
		buses.append("%s->%s" % [AudioServer.get_bus_name(i), AudioServer.get_bus_send(i)])
	r.check("h_bus_layout", AudioServer.get_bus_index("Sfx") > 0 and AudioServer.get_bus_index("Music") > 0 and AudioServer.get_bus_index("Crowd") > 0,
			"buses: %s; Master effects %d" % [", ".join(buses), AudioServer.get_bus_effect_count(0)])
	sfx.queue_free()


# ---------------------------------------------------------------- audio list (acceptance 3)

func test_i_audio_list(r) -> void:
	var dir := "res://assets/audio/"
	var files := DirAccess.get_files_at(dir)
	files.sort()
	print("  %-26s %8s %8s %6s  %s" % ["file", "dur s", "peak dB", "clip", "source / licence"])
	var n := 0
	var worst := -INF
	var all_ok := true
	for f in files:
		if not f.ends_with(".wav"):
			continue
		n += 1
		var info := _wav_info(dir + f)
		var loaded := AudioStreamWAV.load_from_file(ProjectSettings.globalize_path(dir + f))
		var ok: bool = info.ok and info.peak_db <= -1.0 and info.clipped == 0 and loaded != null and absf(loaded.get_length() - info.duration) < 0.01
		all_ok = all_ok and ok
		worst = maxf(worst, info.peak_db)
		print("  %-26s %8.3f %8.2f %6d  synthesised, tools/audio/synth_sfx.py, project-original%s" % [f, info.duration, info.peak_db, info.clipped, "" if ok else "  <-- FAIL"])
	r.check("i_audio_files", n == 22 and all_ok, # T010: + music_menu_loop
			"%d WAV files, all mono 16-bit 44.1 kHz loaded as streams, loudest peak %.2f dBFS (gate <= -1), 0 clipped samples" % [n, worst])


## Reads a 16-bit PCM WAV: duration, peak dBFS, count of full-scale samples.
func _wav_info(path: String) -> Dictionary:
	var bytes := FileAccess.get_file_as_bytes(path)
	var out := {"ok": false, "duration": 0.0, "peak_db": 0.0, "clipped": 0}
	if bytes.size() < 44 or bytes.slice(0, 4).get_string_from_ascii() != "RIFF":
		return out
	var pos := 12
	var rate := 0
	var bits := 0
	var ch := 0
	while pos + 8 <= bytes.size():
		var id := bytes.slice(pos, pos + 4).get_string_from_ascii()
		var size := bytes.decode_u32(pos + 4)
		if id == "fmt ":
			ch = bytes.decode_u16(pos + 10)
			rate = bytes.decode_u32(pos + 12)
			bits = bytes.decode_u16(pos + 22)
		elif id == "data":
			if bits != 16:
				return out
			var peak := 0
			var clipped := 0
			var end := pos + 8 + size
			var i := pos + 8
			while i < end:
				var v := absi(bytes.decode_s16(i))
				if v > peak:
					peak = v
				if v >= 32767:
					clipped += 1
				i += 2
			out.ok = ch == 1 and rate == 44100
			out.duration = float(size) / (2.0 * ch * rate)
			out.peak_db = 20.0 * log(maxf(peak, 1) / 32768.0) / log(10.0)
			out.clipped = clipped
			return out
		pos += 8 + size + (size % 2)
	return out
