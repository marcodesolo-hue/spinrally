extends "res://scripts/ui/menu_screen.gd"
## Opponent intro card (T009), shown before every World Tour match: the player's coral block
## "YOU" against the opponent's cyan block (name, home town), "VS" between them, the
## opponent's style (line icon + name) and level, the venue, the cup and the round. Names and
## icons only, never a face or figure (AGENTS.md rule 11). Enter / click starts; Esc goes back.

const TourData := preload("res://scripts/tour/tour_data.gd")
const GameConfigScript := preload("res://scripts/game_config.gd")

var start_button: Button


func _build() -> void:
	var s: Dictionary = data.get("setup", {})
	var cup: Dictionary = TourData.cup(int(s.get("cup", 0)))
	var r: int = int(s.get("round", 0))
	var opp: Dictionary = TourData.opponent(int(s.get("cup", 0)), r)
	var v := centered_panel(1040)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	var top := UiKit.vbox(v, 0)
	var cap := UiKit.label(top, "%s  ·  %s" % [cup.name.to_upper(), TourData.ROUND_NAMES[r].to_upper()], &"CaptionLabel")
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var ven := UiKit.label(top, UiKit.venue_name(cup.venue).to_upper(), &"HeadingLabel")
	ven.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var h := UiKit.hbox(v, 3)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	var you := _block(h, "PlayerBlock", "YOU", "VsNamePlayer", "WORLD RANK #%d" % app.tour.rank(), "ScoreNamePlayer")
	var vs := UiKit.label(h, "VS", &"DisplayLabel")
	vs.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var them := _block(h, "OpponentBlock", opp.name.to_upper(), "VsNameOpponent", opp.home.to_upper(), "ScoreNameOpponent")
	you.custom_minimum_size = Vector2(400, 160)
	them.custom_minimum_size = Vector2(400, 160)
	var info := UiKit.hbox(v, 3)
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	var st := UiKit.panel(info, &"CardPanel")
	var sh := UiKit.hbox(st, 1)
	sh.add_child(LineIcon.make(opp.style, 28, "opponent"))
	UiKit.label(sh, GameConfigScript.STYLE_NAMES[opp.style].to_upper(), &"SubheadingLabel")
	var lv := UiKit.panel(info, &"CardPanel")
	var lh := UiKit.hbox(lv, 1)
	UiKit.label(lh, "LEVEL", &"CaptionLabel").vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	UiKit.label(lh, TourData.level_name(opp.level).to_upper(), &"SubheadingLabel")
	var bo := UiKit.panel(info, &"CardPanel")
	UiKit.label(bo, "BEST OF %d" % int(s.get("best_of", 3)), &"SubheadingLabel")
	var foot := UiKit.hbox(v, 2)
	UiKit.button(foot, "BACK", back)
	UiKit.spacer(foot, 1, true)
	start_button = UiKit.button(foot, "START MATCH", start, true)
	start_button.custom_minimum_size.x = 280
	first_focus = start_button


func _block(parent: Node, panel_var: String, big: String, big_var: String, small: String, small_var: String) -> PanelContainer:
	var p := UiKit.panel(parent, StringName(panel_var))
	var c := UiKit.vbox(p, 0)
	c.alignment = BoxContainer.ALIGNMENT_CENTER
	var b := UiKit.label(c, big, StringName(big_var))
	b.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var sm := UiKit.label(c, small, StringName(small_var))
	sm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sm.modulate.a = 0.75
	return p


func start() -> void:
	var s: Dictionary = data.get("setup", {}).duplicate()
	s["mode"] = "match"
	app.start_game(data.get("kind", "tour"), s)
