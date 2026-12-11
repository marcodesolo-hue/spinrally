extends "res://scripts/ui/menu_screen.gd"
## Swing calibration (T009; from Settings and on first launch): "swing three times". The
## player swipes the cursor as for a normal drive; each swing's peak speed is measured over a
## swipe-sized window (scripts/ui/calibration_math.gd), converted to bat speed through the play
## camera's cursor -> hitting-surface mapping at the current sensitivity, and shown. Apply sets
## Tuning.swipe_full_speed (GameConfig.swipe_full_speed) so the median swing gives a medium
## drive; Redo clears; Skip keeps the current value.

const CalibrationMath := preload("res://scripts/ui/calibration_math.gd")
const SWINGS := 3

## Measured bat speeds (m/s) and the raw peaks (px/s).
var speeds: Array = []
var peaks_px: Array = []
var m_per_px := 0.0
var slots: Array = []
var status: Label
var result: Label
var apply_button: Button
var redo_button: Button
var area: PanelContainer
## Current swing: samples [[t, pos]], state.
var _samples: Array = []
var _in_swing := false
var _slow_since := -1.0
var _last_pos := Vector2(-1, -1)
var _last_t := 0.0
## Tests feed time (s) themselves; the screen uses the real clock otherwise.
var manual_clock := false


func _build() -> void:
	var vs := get_viewport().get_visible_rect().size if is_inside_tree() else Vector2(1440, 900)
	m_per_px = CalibrationMath.metres_per_px(vs, app.config.sensitivity)
	var v := centered_panel(960)
	heading(v, "Trackpad and mouse", "Calibrate your swing")
	UiKit.paragraph(v, "Swing three times as you would for a normal drive: a quick, smooth swipe across the box below. Your typical swing becomes a medium-power drive in the game.", &"BodyLabel").custom_minimum_size.x = 880
	area = UiKit.panel(v, &"CardPanel")
	area.custom_minimum_size = Vector2(880, 260)
	area.mouse_filter = Control.MOUSE_FILTER_PASS
	var av := UiKit.vbox(area, 2)
	av.alignment = BoxContainer.ALIGNMENT_CENTER
	status = UiKit.label(av, "", &"HeadingLabel")
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var sh := UiKit.hbox(av, 2)
	sh.alignment = BoxContainer.ALIGNMENT_CENTER
	for i in SWINGS:
		var p := UiKit.panel(sh, &"MutedPill")
		p.custom_minimum_size = Vector2(200, 0)
		var l := UiKit.label(p, "SWING %d  ·  --" % (i + 1), &"CaptionLabel")
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		slots.append([p, l])
	result = UiKit.label(av, "", &"BodyLabel")
	result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var foot := UiKit.hbox(v, 2)
	UiKit.button(foot, "SKIP", skip)
	redo_button = UiKit.button(foot, "REDO", redo)
	UiKit.spacer(foot, 1, true)
	apply_button = UiKit.button(foot, "APPLY", apply, true)
	apply_button.custom_minimum_size.x = 200
	first_focus = apply_button
	_refresh()


func _refresh() -> void:
	var n := speeds.size()
	status.text = "SWING %d OF %d" % [mini(n + 1, SWINGS), SWINGS] if n < SWINGS else "DONE"
	for i in SWINGS:
		var l: Label = slots[i][1]
		var p: PanelContainer = slots[i][0]
		if i < n:
			l.text = "SWING %d  ·  %.1f M/S" % [i + 1, speeds[i]]
			p.theme_type_variation = &"GoodPill"
			l.theme_type_variation = &"TagLabel"
		else:
			l.text = "SWING %d  ·  --" % (i + 1)
			p.theme_type_variation = &"MutedPill"
			l.theme_type_variation = &"CaptionLabel"
	apply_button.disabled = n < SWINGS
	if n >= SWINGS:
		var full := CalibrationMath.full_speed_for(speeds, 0.6, app.config.DEFAULT_FULL_SPEED)
		result.text = "Typical swing %.1f m/s (median)  ->  full power at %.1f m/s (was %.1f)" % [
				CalibrationMath.median(speeds), full, app.config.swipe_full_speed]
	else:
		result.text = "Measured as bat speed in the hitting plane (m/s)"


## One cursor sample (viewport px) at time t (s).
func add_sample(t: float, pos: Vector2) -> void:
	if speeds.size() >= SWINGS:
		return
	if _last_pos.x >= 0.0 and t > _last_t:
		var inst := pos.distance_to(_last_pos) / (t - _last_t)
		if not _in_swing and inst > CalibrationMath.START_PX:
			_in_swing = true
			_samples = [[_last_t, _last_pos]]
			_slow_since = -1.0
		if _in_swing:
			_samples.append([t, pos])
			if inst < CalibrationMath.END_PX:
				if _slow_since < 0.0:
					_slow_since = t
				elif t - _slow_since >= CalibrationMath.END_HOLD:
					_end_swing()
			else:
				_slow_since = -1.0
	_last_pos = pos
	_last_t = t


## Ends the current swing if the cursor has been still (no samples) for END_HOLD.
func tick(t: float) -> void:
	if _in_swing and t - _last_t >= CalibrationMath.END_HOLD:
		_end_swing()


func _end_swing() -> void:
	_in_swing = false
	var peak := CalibrationMath.peak_px_speed(_samples)
	_samples = []
	if peak < CalibrationMath.MIN_PEAK_PX:
		return
	peaks_px.append(peak)
	speeds.append(peak * m_per_px)
	print("[calibration] swing %d: peak %.0f px/s -> %.2f m/s" % [speeds.size(), peak, speeds[-1]])
	_refresh()
	if speeds.size() >= SWINGS:
		apply_button.grab_focus()


func _input(event: InputEvent) -> void:
	if manual_clock or not is_visible_in_tree():
		return
	if event is InputEventMouseMotion:
		add_sample(Time.get_ticks_usec() / 1e6, event.position)


func _process(_dt: float) -> void:
	if not manual_clock:
		tick(Time.get_ticks_usec() / 1e6)


func redo() -> void:
	speeds = []
	peaks_px = []
	_in_swing = false
	_last_pos = Vector2(-1, -1)
	_refresh()


func apply() -> void:
	if speeds.size() < SWINGS:
		return
	var c = app.config
	c.swipe_full_speed = CalibrationMath.full_speed_for(speeds, 0.6, c.DEFAULT_FULL_SPEED)
	c.calibrated = true
	c.calibration_speeds = speeds.duplicate()
	app.settings_changed()
	app.calibration_done()


func skip() -> void:
	app.settings_changed()
	app.calibration_done()


func back() -> void:
	skip()
