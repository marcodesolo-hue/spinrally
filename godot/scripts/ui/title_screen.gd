extends "res://scripts/ui/menu_screen.gd"
## Title / main menu (T009): our own wordmark "SPINRALLY" (Oswald, two colours: SPIN in the
## player's coral, RALLY in the opponent's cyan; no copied logos) over the slow orbit of the
## current venue, and the main buttons: Quick Match, World Tour, Practice, Settings, Quit.

var buttons: Dictionary = {}


func _build() -> void:
	# A soft navy scrim on the left third keeps the wordmark and buttons readable over the
	# busy venue (bg token, fading to transparent).
	var scrim := TextureRect.new()
	var g := Gradient.new()
	g.set_color(0, Color(UiPalette.BG, 0.92))
	g.set_color(1, Color(UiPalette.BG, 0.0))
	g.set_offset(0, 0.35)
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.width = 256
	gt.height = 4
	scrim.texture = gt
	scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scrim.stretch_mode = TextureRect.STRETCH_SCALE
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scrim.anchor_bottom = 1.0
	scrim.anchor_right = 0.55
	add_child(scrim)
	var col := UiKit.vbox(self, 3)
	col.anchor_top = 0.5
	col.anchor_bottom = 0.5
	col.offset_left = 12 * UiPalette.GRID
	col.offset_top = -44 * UiPalette.GRID
	col.offset_right = 12 * UiPalette.GRID + 400
	col.offset_bottom = 44 * UiPalette.GRID
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	main_panel = col
	var logo := UiKit.vbox(col, 0)
	var word := UiKit.hbox(logo, 0)
	UiKit.label(word, "SPIN", &"LogoPlayer")
	UiKit.label(word, "RALLY", &"LogoOpponent")
	UiKit.label(logo, "ARCADE TABLE TENNIS", &"CaptionLabel")
	var p := UiKit.panel(col)
	var v := UiKit.vbox(p, 2)
	buttons.quick = UiKit.button(v, "QUICK MATCH", func() -> void: app.goto("quick_match"), true)
	buttons.tour = UiKit.button(v, "WORLD TOUR", func() -> void: app.goto("tour"))
	buttons.practice = UiKit.button(v, "PRACTICE", func() -> void: app.goto("practice"))
	buttons.settings = UiKit.button(v, "SETTINGS", func() -> void: app.goto("settings"))
	buttons.quit = UiKit.button(v, "QUIT", func() -> void: app.quit_game())
	for b in buttons.values():
		b.custom_minimum_size = Vector2(320, 56)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	first_focus = buttons.quick
	# Tour standing, bottom left.
	var foot := UiKit.hbox(col, 1)
	var pill := UiKit.panel(foot, &"GoldPill")
	UiKit.label(pill, "WORLD RANK #%d" % app.tour.rank(), &"TagLabel")
	var trophies: int = app.tour.trophies.size()
	if trophies > 0:
		var tp := UiKit.panel(foot, &"MutedPill")
		var th := UiKit.hbox(tp, 1)
		th.add_child(LineIcon.make("trophy", 18, "gold"))
		UiKit.label(th, "%d" % trophies, &"CaptionLabel")
	key_hint(col, "Arrows / Tab to move  ·  Enter to select  ·  Esc to go back")


func back() -> void:
	pass # the title is the top level: Esc does nothing (Quit is a button)
