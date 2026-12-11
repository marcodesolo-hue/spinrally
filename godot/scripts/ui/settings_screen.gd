extends "res://scripts/ui/menu_screen.gd"
## Settings (T009): cursor sensitivity, aim assist (Off / Low / Medium / High), swing
## calibration, landing marker, ball colour (white / orange), graphics quality (Low / Medium /
## High; picked automatically from the measured frame rate on first launch), screen shake,
## master / sfx / crowd / music volume. T014: bat height (Auto: the height follows the ball /
## Manual: the T003 slanted surface). Every change is applied live (also mid-match, from the
## pause menu) and saved to user://settings.cfg (GameConfig.save_settings()). There is no
## invert option (nothing to invert).

var controls: Dictionary = {}
var _sens_value: Label
var _cal_value: Label
var _vol_values: Dictionary = {}


func _build() -> void:
	var c = app.config
	var v := centered_panel(1180)
	heading(v, "Options", "Settings")
	var cols := UiKit.hbox(v, 4)
	var left := UiKit.vbox(cols, 2)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var right := UiKit.vbox(cols, 2)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiKit.label(left, "CONTROLS", &"SubheadingLabel")
	var r := row(left, "Cursor sensitivity", 200)
	controls.sensitivity = UiKit.slider(r, 0.5, 2.0, 0.05, c.sensitivity, func(x: float) -> void:
		c.sensitivity = x
		_sens_value.text = "%.2fx" % x
		app.settings_changed())
	_sens_value = UiKit.label(r, "%.2fx" % c.sensitivity, &"SubheadingLabel")
	controls.assist = UiKit.choices(row(left, "Aim assist", 200), [["off", "OFF"], ["low", "LOW"], ["medium", "MEDIUM"], ["high", "HIGH"]],
			c.assist_name, func(x) -> void:
				c.assist_name = x
				app.settings_changed())
	controls.height_mode = UiKit.choices(row(left, "Bat height", 200), [["auto", "AUTO"], ["manual", "MANUAL"]],
			c.height_mode, func(x) -> void:
				c.height_mode = x
				app.settings_changed())
	var rc := row(left, "Swing", 200)
	_cal_value = UiKit.label(rc, _cal_text(), &"BodyLabel")
	_cal_value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	controls.calibrate = UiKit.button(rc, "CALIBRATE", func() -> void: app.goto("calibration"), false, &"SmallButton")
	controls.marker = UiKit.choices(row(left, "Landing marker", 200), [[false, "OFF"], [true, "ON"]], c.landing_marker,
			func(x) -> void:
				c.landing_marker = x
				app.settings_changed())
	controls.ball = UiKit.choices(row(left, "Ball colour", 200), [["white", "WHITE"], ["orange", "ORANGE"]], c.ball_colour,
			func(x) -> void:
				c.ball_colour = x
				app.settings_changed())
	UiKit.label(right, "VIDEO AND AUDIO", &"SubheadingLabel")
	controls.quality = UiKit.choices(row(right, "Graphics", 160), [["low", "LOW"], ["medium", "MEDIUM"], ["high", "HIGH"]], c.quality,
			func(x) -> void:
				c.quality = x
				c.quality_auto = false
				app.settings_changed())
	controls.shake = UiKit.choices(row(right, "Screen shake", 160), [[true, "ON"], [false, "OFF"]], c.shake_on,
			func(x) -> void:
				c.shake_on = x
				app.settings_changed())
	for k in ["master", "sfx", "crowd", "music"]:
		var rv := row(right, {"master": "Master volume", "sfx": "Effects", "crowd": "Crowd", "music": "Music"}[k], 160)
		var key: String = "vol_" + k
		controls[key] = UiKit.slider(rv, 0.0, 1.0, 0.05, c.get(key), func(x: float) -> void:
			c.set(key, x)
			_vol_values[k].text = "%d%%" % roundi(x * 100.0)
			app.settings_changed())
		_vol_values[k] = UiKit.label(rv, "%d%%" % roundi(float(c.get(key)) * 100.0), &"SubheadingLabel")
		_vol_values[k].custom_minimum_size.x = 64
	var foot := UiKit.hbox(v, 2)
	controls.back = UiKit.button(foot, "BACK", back, true)
	UiKit.spacer(foot, 1, true)
	key_hint(foot, "Changes apply at once and are saved").vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	first_focus = controls.sensitivity


func _cal_text() -> String:
	var c = app.config
	if c.calibrated:
		return "Calibrated: full power at %.1f m/s" % c.swipe_full_speed
	return "Default: full power at %.1f m/s" % c.swipe_full_speed
