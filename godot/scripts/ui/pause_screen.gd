extends "res://scripts/ui/menu_screen.gd"
## Pause menu (T009; Esc during play): the game is frozen (the app disables the World's
## processing) and the cursor is free. Resume, Restart, Settings, Quit to menu; in the
## tutorial: Resume, Skip step, End tutorial. Esc resumes.

var buttons: Dictionary = {}


func dims_game() -> bool:
	return true


func _build() -> void:
	var v := centered_panel(420)
	heading(v, _caption(), "Paused")
	buttons.resume = UiKit.button(v, "RESUME", func() -> void: app.resume(), true)
	if app.game_kind == "tutorial":
		buttons.skip = UiKit.button(v, "SKIP STEP", func() -> void:
			app.tutorial_skip_step()
			app.resume())
		buttons.quit = UiKit.button(v, "END TUTORIAL", func() -> void: app.tutorial_finished())
	else:
		buttons.restart = UiKit.button(v, "RESTART", func() -> void: app.restart())
		buttons.settings = UiKit.button(v, "SETTINGS", func() -> void: app.goto("settings", {}, true))
		buttons.quit = UiKit.button(v, "QUIT TO MENU", func() -> void: app.quit_to_menu())
	for b in buttons.values():
		b.custom_minimum_size = Vector2(360, 56)
	key_hint(v, "Esc to resume")
	first_focus = buttons.resume


func _caption() -> String:
	match app.game_kind:
		"tour":
			return "World tour"
		"practice":
			return "Practice"
		"tutorial":
			return "Tutorial"
	return "Quick match"


func back() -> void:
	app.resume()
