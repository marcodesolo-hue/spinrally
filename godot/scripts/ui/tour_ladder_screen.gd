extends "res://scripts/ui/menu_screen.gd"
## World Tour ladder (T009): five cups, one per venue, played in order (Night Series ->
## Summer Open -> Winter Classic -> High Score Cup -> Championship Finals), each a QF / SF /
## Final against named fictional opponents (scripts/tour/tour_data.gd). Shows the ranking, the
## trophies, each cup's state (won / in progress / locked) and the rounds of the selected cup
## (beaten / next / to come). Progress lives in user://tour.save (scripts/tour/tour_progress.gd).
## Opponents are names, home towns and style icons only (AGENTS.md rule 11).

const TourData := preload("res://scripts/tour/tour_data.gd")
const GameConfigScript := preload("res://scripts/game_config.gd")

var selected := 0
var cards: Array = []
var rounds_box: VBoxContainer
var play_button: Button
var reset_button: Button
var status_labels: Array = []


func _build() -> void:
	var tour = app.tour
	selected = mini(tour.cup, TourData.cup_count() - 1)
	var v := centered_panel(1344)
	var top := UiKit.hbox(v, 2)
	heading(top, "Five cups  ·  fifteen opponents", "World tour")
	UiKit.spacer(top, 1, true)
	var pills := UiKit.hbox(top, 1)
	pills.size_flags_vertical = Control.SIZE_SHRINK_END
	var rank := UiKit.panel(pills, &"GoldPill")
	UiKit.label(rank, "WORLD RANK #%d" % tour.rank(), &"TagLabel")
	var tp := UiKit.panel(pills, &"MutedPill")
	var th := UiKit.hbox(tp, 1)
	th.add_child(LineIcon.make("trophy", 18, "gold"))
	UiKit.label(th, "%d / %d" % [tour.trophies.size(), TourData.cup_count()], &"CaptionLabel")
	var row_c := UiKit.hbox(v, 2)
	var group := ButtonGroup.new()
	for i in TourData.cup_count():
		cards.append(_cup_card(row_c, i, group))
	var rp := UiKit.panel(v, &"CardPanel")
	rounds_box = UiKit.vbox(rp, 1)
	var foot := UiKit.hbox(v, 2)
	UiKit.button(foot, "BACK", back)
	reset_button = UiKit.button(foot, "RESET TOUR", _reset, false, &"SmallButton")
	UiKit.spacer(foot, 1, true)
	play_button = UiKit.button(foot, "PLAY", func() -> void: app.tour_next(), true)
	play_button.custom_minimum_size.x = 320
	_show_cup(selected)
	first_focus = play_button if not tour.is_complete() else cards[selected]


func _cup_card(parent: Node, i: int, group: ButtonGroup) -> Button:
	var tour = app.tour
	var cup: Dictionary = TourData.cup(i)
	var b := Button.new()
	b.toggle_mode = true
	b.button_group = group
	b.theme_type_variation = &"CardButton"
	b.custom_minimum_size = Vector2(250, 236)
	b.button_pressed = i == selected
	b.focus_mode = Control.FOCUS_ALL
	UiKit.wire(b)
	parent.add_child(b)
	var inner := UiKit.vbox(b, 1)
	UiKit.full_rect(inner)
	inner.offset_left = UiPalette.GRID
	inner.offset_top = UiPalette.GRID
	inner.offset_right = -UiPalette.GRID
	inner.offset_bottom = -UiPalette.GRID
	var tex := TextureRect.new()
	tex.texture = UiKit.venue_thumb(cup.venue)
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tex.custom_minimum_size = Vector2(234, 112)
	tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(tex)
	var locked: bool = not tour.cup_unlocked(i)
	if locked:
		tex.modulate.a = 0.35
	UiKit.label(inner, cup.name.to_upper(), &"SubheadingLabel")
	UiKit.label(inner, UiKit.venue_name(cup.venue), &"MutedLabel")
	var st := UiKit.hbox(inner, 1)
	if tour.cup_won(i):
		st.add_child(LineIcon.make("trophy", 20, "gold"))
		UiKit.label(st, "WON", &"GoodCaption")
	elif locked:
		st.add_child(LineIcon.make("lock", 20, "muted"))
		UiKit.label(st, "LOCKED", &"CaptionLabel")
	else:
		st.add_child(LineIcon.make("play", 20, "opponent"))
		UiKit.label(st, TourData.ROUND_NAMES[tour.round_no].to_upper(), &"CaptionLabel")
	b.toggled.connect(func(on: bool) -> void:
		if on:
			_show_cup(i))
	return b


func _show_cup(i: int) -> void:
	selected = i
	var tour = app.tour
	var cup: Dictionary = TourData.cup(i)
	app.show_venue(cup.venue)
	for c in rounds_box.get_children():
		rounds_box.remove_child(c)
		c.queue_free()
	status_labels = []
	var head := UiKit.hbox(rounds_box, 1)
	UiKit.label(head, cup.name.to_upper(), &"HeadingLabel")
	var vl := UiKit.label(head, "  ·  " + UiKit.venue_name(cup.venue).to_upper(), &"SubheadingLabel")
	vl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	for r in 3:
		var o: Dictionary = TourData.opponent(i, r)
		var line := UiKit.hbox(rounds_box, 2)
		var rn := UiKit.label(line, TourData.ROUNDS[r], &"CaptionLabel")
		rn.custom_minimum_size.x = 64
		rn.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		line.add_child(LineIcon.make(o.style, 24, "opponent"))
		var nm := UiKit.label(line, o.name.to_upper(), &"SubheadingLabel")
		nm.custom_minimum_size.x = 300
		var meta := UiKit.label(line, "%s  ·  %s" % [GameConfigScript.opponent_label(o.level, o.style), o.home], &"BodyLabel")
		meta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		meta.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		var beaten: bool = tour.cup > i or (tour.cup == i and tour.round_no > r)
		var next: bool = tour.cup == i and tour.round_no == r
		var st := UiKit.hbox(line, 1)
		st.custom_minimum_size.x = 140
		if beaten:
			st.add_child(LineIcon.make("check", 20, "good"))
			status_labels.append(UiKit.label(st, "BEATEN", &"GoodCaption"))
		elif next:
			st.add_child(LineIcon.make("play", 20, "opponent"))
			status_labels.append(UiKit.label(st, "NEXT", &"CaptionLabel"))
		else:
			status_labels.append(UiKit.label(st, "TO COME", &"CaptionLabel"))
	if tour.is_complete():
		play_button.text = "TOUR COMPLETE"
		play_button.disabled = true
	else:
		var o2: Dictionary = TourData.opponent(tour.cup, tour.round_no)
		play_button.text = "PLAY %s  ·  %s" % [TourData.ROUNDS[tour.round_no], o2.name.to_upper()]


## Text of the ladder state for tests: "cup=<i> round=<r> statuses=[...]".
func describe() -> String:
	var st: Array = []
	for l in status_labels:
		st.append(l.text)
	return "cup %d round %d rank #%d trophies %d, %s rounds: %s" % [app.tour.cup, app.tour.round_no,
			app.tour.rank(), app.tour.trophies.size(), TourData.cup(selected).name, ", ".join(st)]


## Reset asks once: the first press turns the button into "CONFIRM RESET".
var _reset_armed := false


func _reset() -> void:
	if not _reset_armed:
		_reset_armed = true
		reset_button.text = "CONFIRM RESET"
		return
	app.tour.reset()
	app.tour.save(app.config.tour_path())
	app.goto("tour", {}, false)
