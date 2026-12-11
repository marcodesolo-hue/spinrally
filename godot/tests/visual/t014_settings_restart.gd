extends SceneTree
## T014 acceptance 6: the bat height mode persists across a restart. Two separate processes on
## the profile "t014_restart" (user://t014_restart/settings.cfg):
##   --phase=write  boots the real app (scenes/ui/app.tscn), opens Settings, presses MANUAL on
##                  the "Bat height" row (the button's own toggled signal -> settings_changed ->
##                  save), quits
##   --phase=read   boots the app again in a new process and prints the loaded height mode and
##                  the button shown pressed; exits 0 only if both are "manual"
##   --phase=reset  presses AUTO the same way (restores the default; also checked on read)
## Godot --headless --path godot -s res://tests/visual/t014_settings_restart.gd -- --profile=t014_restart --phase=write

var app


func _initialize() -> void:
	_run.call_deferred()


func _phase() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--phase="):
			return a.trim_prefix("--phase=")
	return "read"


func _run() -> void:
	var phase := _phase()
	app = load("res://scenes/ui/app.tscn").instantiate()
	root.add_child(app)
	for i in 5:
		await process_frame
	var screen = app.goto("settings")
	for i in 3:
		await process_frame
	var row: HBoxContainer = screen.controls.height_mode
	var pressed := ""
	for b in row.get_children():
		if b is Button and b.button_pressed:
			pressed = b.get_meta("id")
	var path: String = app.config.settings_path() if app.config.has_method("settings_path") else "(profile %s)" % app.config.profile
	print("T014_RESTART phase %s pid %d: loaded height_mode %s, button pressed %s, file %s" % [phase, OS.get_process_id(),
			app.config.height_mode, pressed, path])
	var code := 0
	if phase == "write" or phase == "reset":
		var want := "manual" if phase == "write" else "auto"
		for b in row.get_children():
			if b is Button and b.get_meta("id") == want:
				b.button_pressed = true
		await process_frame
		print("T014_RESTART pressed %s -> config %s" % [want, app.config.height_mode])
		code = 0 if app.config.height_mode == want else 1
	else:
		code = 0 if app.config.height_mode == "manual" and pressed == "manual" else 1
		print("T014_RESTART %s" % ("PASS" if code == 0 else "FAIL"))
	quit(code)
