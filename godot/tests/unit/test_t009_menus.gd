extends RefCounted
## T009 unit checks (headless): settings save / load round trip, World Tour progression and
## save / load, calibration maths (monotonic mapping, swing peak), the opponent table, the
## debug short game, match stats, and the "no hard-coded colours or fonts" scan of the new UI
## files. Files go to user://test_t009_unit/ (never the player's own settings).

const GameConfigScript := preload("res://scripts/game_config.gd")
const TourData := preload("res://scripts/tour/tour_data.gd")
const TourProgress := preload("res://scripts/tour/tour_progress.gd")
const MatchStats := preload("res://scripts/tour/match_stats.gd")
const ShortMatchState := preload("res://scripts/tour/short_match_state.gd")
const CalibrationMath := preload("res://scripts/ui/calibration_math.gd")

const DIR := "user://test_t009_unit/"

## New T009 UI / flow files that must not hard-code colours or fonts (ART_BIBLE 6).
const SCAN_DIRS := ["res://scripts/ui/", "res://scripts/tour/", "res://scenes/ui/"]
## Files allowed to define colours / fonts: the palette, the theme builder, and pre-T009 files.
const SCAN_SKIP := ["ui_palette.gd", "ui_theme_builder.gd", "hud.gd", "hud.tscn"]


func _clean() -> void:
	var abs := ProjectSettings.globalize_path(DIR)
	if DirAccess.dir_exists_absolute(abs):
		for f in DirAccess.get_files_at(abs):
			DirAccess.remove_absolute(abs.path_join(f))
	DirAccess.make_dir_recursive_absolute(abs)


func test_a_settings_round_trip(r) -> void:
	_clean()
	var a = GameConfigScript.new()
	a.profile = "test_t009_unit"
	r.check("t009_first_launch_without_file", a.is_first_launch() and not a.load_settings(), a.settings_path())
	a.sensitivity = 1.35
	a.assist_name = "high"
	a.quality = "low"
	a.quality_auto = false
	a.shake_on = false
	a.vol_master = 0.8
	a.vol_sfx = 0.55
	a.vol_crowd = 0.25
	a.vol_music = 0.0
	a.ball_colour = "orange"
	a.landing_marker = true
	a.swipe_full_speed = 3.9
	a.calibrated = true
	a.calibration_speeds = [2.1, 2.4, 2.6]
	a.tutorial_done = true
	a.first_launch_done = true
	var saved: bool = a.save_settings()
	var b = GameConfigScript.new()
	b.profile = "test_t009_unit"
	var loaded: bool = b.load_settings()
	var diffs: Array = []
	for k in GameConfigScript.SAVED:
		if str(a.get(k)) != str(b.get(k)):
			diffs.append("%s: %s != %s" % [k, a.get(k), b.get(k)])
	r.check("t009_settings_round_trip", saved and loaded and diffs.is_empty() and not b.is_first_launch(),
			"saved %s loaded %s, %d keys compared, diffs %s; derived assist %.2f shake %.1f" % [saved, loaded,
			GameConfigScript.SAVED.size(), diffs, b.assist, b.shake])
	r.check("t009_settings_derived", is_equal_approx(b.assist, 0.9) and b.shake == 0.0, "assist %.2f shake %.1f" % [b.assist, b.shake])
	# Negative: a file with bad values is sanitised, not trusted.
	var cf := ConfigFile.new()
	cf.set_value("settings", "sensitivity", 40.0)
	cf.set_value("settings", "assist_name", "turbo")
	cf.set_value("settings", "quality", "ultra")
	cf.set_value("settings", "ball_colour", "pink")
	cf.set_value("settings", "vol_sfx", 7.0)
	cf.set_value("settings", "swipe_full_speed", "fast")
	cf.save(DIR + "bad.cfg")
	var c = GameConfigScript.new()
	c.load_settings(DIR + "bad.cfg")
	r.check("t009_settings_bad_values_sanitised", c.sensitivity == 3.0 and c.assist_name == "medium" and c.quality == "medium" \
			and c.ball_colour == "white" and c.vol_sfx == 1.0 and c.swipe_full_speed == 5.0,
			"sensitivity %.1f assist %s quality %s ball %s vol_sfx %.1f full %.1f" % [c.sensitivity, c.assist_name,
			c.quality, c.ball_colour, c.vol_sfx, c.swipe_full_speed])
	a.free()
	b.free()
	c.free()


func test_b_tour_progression(r) -> void:
	_clean()
	var t := TourProgress.new()
	var log: Array = []
	var r0 := t.rank()
	t.record_result(false)
	var loss_ok := t.cup == 0 and t.round_no == 0 and t.lost == 1
	log.append("QF loss -> cup %d round %d" % [t.cup, t.round_no])
	t.record_result(true)
	var qf_ok := t.cup == 0 and t.round_no == 1
	log.append("QF win -> round %d" % t.round_no)
	t.record_result(false)
	var sf_loss_ok := t.round_no == 1
	log.append("SF loss -> round %d" % t.round_no)
	t.record_result(true)
	var sf_ok := t.round_no == 2
	log.append("SF win -> round %d" % t.round_no)
	var res := t.record_result(true)
	var final_ok: bool = t.cup == 1 and t.round_no == 0 and res.cup_won and t.cup_won(0) and t.cup_unlocked(1) \
			and not t.cup_unlocked(2)
	log.append("Final win -> cup %d round %d, trophies %s, cup_won %s" % [t.cup, t.round_no, t.trophies, res.cup_won])
	r.check("t009_tour_loss_keeps_round", loss_ok and sf_loss_ok, ", ".join(log))
	r.check("t009_tour_qf_sf_final_unlocks_next_cup", qf_ok and sf_ok and final_ok, ", ".join(log))
	r.check("t009_tour_ranking_rises", t.rank() < r0, "rank #%d -> #%d (points %d)" % [r0, t.rank(), t.points])
	# Save / load.
	var path := DIR + "tour.save"
	var saved := t.save(path)
	var u := TourProgress.new()
	var loaded := u.load_from(path)
	var same: bool = u.cup == t.cup and u.round_no == t.round_no and u.trophies == t.trophies and u.points == t.points \
			and u.played == t.played and u.won == t.won and u.lost == t.lost
	r.check("t009_tour_save_load", saved and loaded and same, "saved %s loaded %s: cup %d round %d trophies %s points %d played %d" % [
			saved, loaded, u.cup, u.round_no, u.trophies, u.points, u.played])
	var fresh := TourProgress.new()
	r.check("t009_tour_missing_save_is_fresh", not fresh.load_from(DIR + "nope.save") and fresh.cup == 0 and fresh.round_no == 0, "")
	# Whole tour: 15 wins win every cup, rank #1.
	var w := TourProgress.new()
	var n := 0
	while not w.is_complete() and n < 40:
		w.record_result(true)
		n += 1
	r.check("t009_tour_complete_after_15_wins", n == 15 and w.trophies.size() == 5 and w.rank() == 1 and w.last.tour_complete,
			"%d wins, trophies %d, rank #%d" % [n, w.trophies.size(), w.rank()])


func test_c_opponent_table(r) -> void:
	var opps := TourData.all_opponents()
	var names := {}
	var levels: Array = []
	var rising := true
	var styles_ok := true
	for i in opps.size():
		names[opps[i].name] = true
		levels.append(opps[i].level)
		if i > 0 and opps[i].level < opps[i - 1].level:
			rising = false
		styles_ok = styles_ok and opps[i].style in GameConfigScript.STYLES
	r.check("t009_opponents_15_unique", opps.size() == 15 and names.size() == 15, "%d opponents, %d unique names" % [opps.size(), names.size()])
	r.check("t009_opponent_levels_rise", rising and levels[-1] > levels[0] and styles_ok, "levels %s" % [levels])
	var venues: Array = []
	for c in TourData.CUPS:
		venues.append(c.venue)
	r.check("t009_cups_one_per_venue", venues == ["neon_rooftop", "sunset_boardwalk", "snow_lodge", "arcade_hall", "grand_dome"],
			"%s" % [venues])
	var s := TourData.match_setup(4, 2)
	r.check("t009_tour_match_setup", s.venue == "grand_dome" and s.level == 3 and s.best_of == 5 and s.opponent == "Bram Ellingwood", "%s" % s)


func test_d_calibration(r) -> void:
	var prev := -1.0
	var mono := true
	var vals: Array = []
	for i in 40:
		var v := 0.5 + i * 0.25
		var f := CalibrationMath.full_speed_for([v * 0.9, v, v * 1.1])
		vals.append("%.2f->%.2f" % [v, f])
		if f < prev - 1e-9:
			mono = false
		prev = f
	r.check("t009_calibration_monotonic", mono, "median -> full: " + ", ".join(vals.slice(0, 40, 6)))
	var typical := 3.0
	var full := CalibrationMath.full_speed_for([2.8, 3.0, 3.6])
	var power := (typical - 0.6) / (full - 0.6)
	r.check("t009_calibration_typical_is_medium_drive", absf(power - CalibrationMath.MEDIUM_POWER) < 1e-6,
			"median %.1f m/s -> swipe_full_speed %.2f -> power %.2f" % [typical, full, power])
	r.check("t009_calibration_clamped", CalibrationMath.full_speed_for([0.1, 0.1, 0.1]) == CalibrationMath.MIN_FULL \
			and CalibrationMath.full_speed_for([40.0, 40.0, 40.0]) == CalibrationMath.MAX_FULL and CalibrationMath.full_speed_for([]) == 5.0, "")
	# Peak of a synthetic swing: 0.2 s at 2000 px/s between still samples, at 240 Hz.
	var samples: Array = []
	for i in 120:
		var t := i / 240.0
		var x := 0.0
		if t > 0.1:
			x = minf(t - 0.1, 0.2) * 2000.0
		samples.append([t, Vector2(400 + x, 500)])
	var peak := CalibrationMath.peak_px_speed(samples)
	r.check("t009_calibration_peak", absf(peak - 2000.0) < 60.0, "peak %.0f px/s (2000 expected)" % peak)
	var mpp := CalibrationMath.metres_per_px(Vector2(1440, 900), 1.0)
	var mpp2 := CalibrationMath.metres_per_px(Vector2(1440, 900), 1.5)
	r.check("t009_calibration_px_to_m", mpp > 0.0005 and mpp < 0.01 and mpp2 > mpp,
			"%.5f m/px at sensitivity 1.0 (%.2f m/s for 1500 px/s), %.5f at 1.5" % [mpp, 1500.0 * mpp, mpp2])


func test_e_short_game_and_stats(r) -> void:
	var m := ShortMatchState.new(1, 0, 3)
	var seq := [0, 1, 0, 1, 0]
	var last := {}
	for w in seq:
		last = m.award(w)
	r.check("t009_short_game_to_3", m.over and m.winner == 0 and m.history == [[3, 2]] and last.match_over,
			"history %s over %s" % [m.history, m.over])
	var m2 := ShortMatchState.new(1, 0, 3)
	m2.award(0)
	m2.award(0)
	r.check("t009_short_game_tag", m2.tag() == "MATCH POINT", m2.tag())
	# Stats from synthetic events.
	var st := MatchStats.new()
	var fake := {"point_log": [{"server": 0}], "score": m}
	var evs := [
		{"type": "hit", "id": 0, "shot": {"vel": Vector3(0, 0, -10)}},
		{"type": "hit", "id": 1, "shot": {"vel": Vector3(0, 0, 8)}},
		{"type": "point", "winner": 0, "reason": "unreturned", "rally": 4, "award": {"match_over": false}},
	]
	st.on_events(evs, fake)
	fake.point_log = [{"server": 0}]
	st.on_events([{"type": "point", "winner": 1, "reason": "long", "rally": 7, "award": {"match_over": true, "match_winner": 1}}], fake)
	var s := st.summary()
	r.check("t009_match_stats", s.serve_points == [1, 0] and absf(s.fastest_kmh[0] - 36.0) < 0.01 and s.winners == [1, 0] \
			and s.errors == [1, 0] and s.longest_rally == 7 and s.match_winner == 1, "%s" % s)


## ART_BIBLE 6 / acceptance 4: no hard-coded colours (Color literals, named colours, hex) or
## font paths in the new UI files. UiPalette tokens (e.g. Color(UiPalette.GOLD, 0.5)) are fine.
func test_f_no_hardcoded_style(r) -> void:
	var re_color := RegEx.create_from_string("Color\\(\\s*[\"0-9.]|Color\\.[A-Z]|#[0-9a-fA-F]{6}\\b|\"[0-9a-fA-F]{6}\"")
	var re_font := RegEx.create_from_string("\\.ttf|\\.otf|\\.woff|FontFile|SystemFont|add_theme_font_override|add_theme_font_size_override")
	var scanned := 0
	var hits: Array = []
	for d in SCAN_DIRS:
		for f in DirAccess.get_files_at(d):
			if not (f.ends_with(".gd") or f.ends_with(".tscn")) or f in SCAN_SKIP:
				continue
			scanned += 1
			var lines := FileAccess.get_file_as_string(d + f).split("\n")
			for i in lines.size():
				var line: String = lines[i]
				var code := line.split("##")[0] if f.ends_with(".gd") else line
				if re_color.search(code) or re_font.search(code):
					hits.append("%s:%d: %s" % [f, i + 1, line.strip_edges()])
	print("t009 style scan: %d files, %d hits" % [scanned, hits.size()])
	for h in hits:
		print("  " + h)
	r.check("t009_no_hardcoded_colours_or_fonts", scanned >= 20 and hits.is_empty(), "%d files scanned, hits %s" % [scanned, hits])
	# Negative control: the scan does flag a literal.
	r.check("t009_style_scan_catches_literals", re_color.search("x.color = Color(1, 0, 0)") != null \
			and re_color.search("c = Color(\"ff0000\")") != null and re_font.search("load(\"res://a.ttf\")") != null, "")
