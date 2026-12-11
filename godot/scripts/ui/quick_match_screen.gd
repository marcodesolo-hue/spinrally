extends "res://scripts/ui/menu_screen.gd"
## Quick Match setup (T009): venue picker (5 cards with a thumbnail of each venue's play view,
## assets/ui/venue_thumbs/<id>.png from tools/make_venue_thumbs.sh), opponent level (Rookie /
## Club / Pro / Champion = AI levels 0-3), style (All-round / Attacker / Defender), best of
## 1 / 3 / 5, Play. Picking a venue shows it behind the menu.

const GameConfigScript := preload("res://scripts/game_config.gd")
const LEVELS := [[0, "ROOKIE"], [1, "CLUB"], [2, "PRO"], [3, "CHAMPION"]]
const STYLES := [["allround", "ALL-ROUND"], ["attacker", "ATTACKER"], ["defender", "DEFENDER"]]
const BEST_OF := [[1, "BEST OF 1"], [3, "BEST OF 3"], [5, "BEST OF 5"]]

var venue := "grand_dome"
var level := 1
var style := "allround"
var best_of := 3
var cards: Dictionary = {}
var level_row: HBoxContainer
var style_row: HBoxContainer
var best_row: HBoxContainer
var play_button: Button


func _build() -> void:
	var c = app.config
	venue = c.venue if c.venue in GameConfigScript.VENUES else "grand_dome"
	level = c.ai_level
	style = c.ai_style
	best_of = c.best_of
	var v := centered_panel(1240)
	heading(v, "Play now", "Quick match")
	UiKit.label(v, "VENUE", &"CaptionLabel")
	var row_c := UiKit.hbox(v, 2)
	var group := ButtonGroup.new()
	for id in GameConfigScript.VENUES:
		var card := _venue_card(row_c, id, group)
		cards[id] = card
	var opts := UiKit.vbox(v, 2)
	level_row = UiKit.choices(row(opts, "Opponent level"), LEVELS, level, func(x) -> void: level = x)
	style_row = UiKit.choices(row(opts, "Style"), STYLES, style, func(x) -> void: style = x)
	best_row = UiKit.choices(row(opts, "Match"), BEST_OF, best_of, func(x) -> void: best_of = x)
	var foot := UiKit.hbox(v, 2)
	UiKit.button(foot, "BACK", back)
	UiKit.spacer(foot, 1, true)
	play_button = UiKit.button(foot, "PLAY", play, true)
	play_button.custom_minimum_size.x = 240
	first_focus = cards[venue]


func _venue_card(parent: Node, id: String, group: ButtonGroup) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.button_group = group
	b.theme_type_variation = &"CardButton"
	b.custom_minimum_size = Vector2(232, 196)
	b.button_pressed = id == venue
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
	tex.texture = UiKit.venue_thumb(id)
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tex.custom_minimum_size = Vector2(216, 135)
	tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(tex)
	var name_l := UiKit.label(inner, UiKit.venue_name(id).to_upper(), &"SubheadingLabel")
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.toggled.connect(func(on: bool) -> void:
		if on:
			venue = id
			app.show_venue(id))
	return b


func play() -> void:
	app.start_quick({"mode": "match", "venue": venue, "level": level, "style": style, "best_of": best_of})
