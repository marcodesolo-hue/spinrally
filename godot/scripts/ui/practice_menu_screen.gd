extends "res://scripts/ui/menu_screen.gd"
## Practice (T009): ball-machine drill picker (mixed, topspin, backspin, fast, wide: the T003
## drills, scripts/practice/ball_machine.gd), mode (free returns, or the target-ring mode: three
## gold rings on the far half that score when a return lands in them) and the tutorial.

const BallMachine := preload("res://scripts/practice/ball_machine.gd")

var drill := "mixed"
var targets := false
var drill_row: HBoxContainer
var mode_row: HBoxContainer
var start_button: Button


func _build() -> void:
	drill = app.config.drill if app.config.drill in BallMachine.DRILLS else "mixed"
	var v := centered_panel(880)
	heading(v, "Ball machine", "Practice")
	var opts: Array = []
	for d in BallMachine.DRILLS:
		opts.append([d, d.to_upper()])
	drill_row = UiKit.choices(row(v, "Drill"), opts, drill, func(x) -> void: drill = x)
	mode_row = UiKit.choices(row(v, "Mode"), [[false, "FREE RETURNS"], [true, "TARGET RINGS"]], targets,
			func(x) -> void: targets = x)
	var desc := UiKit.paragraph(v, "Target rings: three gold rings on the far half. Land a return inside one for 100 points, in its centre for 150.", &"MutedLabel")
	desc.custom_minimum_size.x = 780
	var foot := UiKit.hbox(v, 2)
	UiKit.button(foot, "BACK", back)
	UiKit.button(foot, "TUTORIAL", func() -> void: app.start_tutorial(), false)
	UiKit.spacer(foot, 1, true)
	start_button = UiKit.button(foot, "START", start, true)
	start_button.custom_minimum_size.x = 240
	first_focus = start_button


func start() -> void:
	app.start_game("practice", {"mode": "practice", "venue": app.config.venue if app.config.venue != "" else "grand_dome",
			"drill": drill, "targets": targets})
