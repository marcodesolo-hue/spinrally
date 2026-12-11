extends "res://scripts/ui/menu_screen.gd"
## Results (T009): winner banner (gold "YOU WIN" / cyan "<OPPONENT> WINS"), game scores, and
## stats for both sides: points won on serve, longest rally, fastest shot (km/h), winners,
## errors (scripts/tour/match_stats.gd). Buttons: Rematch / Menu (quick match); Next match /
## Ladder / Menu after a tour win (Retry after a loss). When a cup is won, a trophy fades and
## scales in (250 ms ease-out; nothing bounces or spins, ART_BIBLE 6 "Motion").

const TourData := preload("res://scripts/tour/tour_data.gd")

var buttons: Dictionary = {}
var banner: Label
var trophy: Control


func dims_game() -> bool:
	return true


func _build() -> void:
	var st: Dictionary = data.get("stats", {})
	var res: Dictionary = data.get("result", {})
	var kind: String = data.get("kind", "quick")
	var s: Dictionary = data.get("setup", {})
	var won: bool = res.get("won", false)
	var opp_name: String = s.get("opponent", "")
	if opp_name == "":
		opp_name = app.config.opponent_label(int(s.get("level", 1)), str(s.get("style", "allround")))
	var v := centered_panel(800)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	var cap := "%s  ·  %s" % [UiKit.venue_name(s.get("venue", "grand_dome")).to_upper(),
			("WORLD TOUR  ·  " + TourData.cup(int(s.get("cup", 0))).name.to_upper() + "  ·  " + TourData.ROUND_NAMES[int(s.get("round", 0))].to_upper()) if kind == "tour" else "QUICK MATCH"]
	var cl := UiKit.label(v, cap, &"CaptionLabel")
	cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if res.get("cup_won", false):
		var tb := UiKit.vbox(v, 1)
		tb.alignment = BoxContainer.ALIGNMENT_CENTER
		# A plain holder: containers reset their children's scale on every sort.
		var holder := Control.new()
		holder.custom_minimum_size = Vector2(120, 120)
		holder.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tb.add_child(holder)
		trophy = LineIcon.make("trophy", 120, "gold")
		trophy.size = Vector2(120, 120)
		holder.add_child(trophy)
		var champ := UiKit.label(tb, "%s CHAMPION" % TourData.cup(int(res.get("cup", 0))).name.to_upper(), &"GoldHeading")
		champ.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_animate_trophy.call_deferred()
	banner = UiKit.label(v, "YOU WIN" if won else "%s WINS" % opp_name.to_upper(), &"BannerWin" if won else &"BannerLose")
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# Game scores.
	var games := UiKit.hbox(v, 1)
	games.alignment = BoxContainer.ALIGNMENT_CENTER
	var hist: Array = st.get("games", [])
	for i in hist.size():
		var g: Array = hist[i]
		var pw: bool = g[0] > g[1]
		var gp := UiKit.panel(games, &"PlayerBlock" if pw else &"OpponentBlock")
		var gl := UiKit.label(gp, "GAME %d   %d-%d" % [i + 1, g[0], g[1]], &"ScoreNamePlayer" if pw else &"ScoreNameOpponent")
		gl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# Stats table.
	var tp := UiKit.panel(v, &"CardPanel")
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 6 * UiPalette.GRID)
	grid.add_theme_constant_override("v_separation", 0)
	tp.add_child(grid)
	UiKit.label(grid, "", &"CaptionLabel")
	UiKit.label(grid, "YOU", &"CaptionLabel").horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiKit.label(grid, opp_name.to_upper(), &"CaptionLabel").horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var sp: Array = st.get("serve_points", [0, 0])
	var fk: Array = st.get("fastest_kmh", [0.0, 0.0])
	var wn: Array = st.get("winners", [0, 0])
	var er: Array = st.get("errors", [0, 0])
	var rows := [
		["POINTS WON ON SERVE", str(sp[0]), str(sp[1])],
		["FASTEST SHOT", "%d KM/H" % roundi(fk[0]), "%d KM/H" % roundi(fk[1])],
		["WINNERS", str(wn[0]), str(wn[1])],
		["ERRORS", str(er[0]), str(er[1])],
	]
	for r in rows:
		var l := UiKit.label(grid, r[0], &"CaptionLabel")
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UiKit.label(grid, r[1], &"StatPlayer").horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		UiKit.label(grid, r[2], &"StatOpponent").horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var lr := UiKit.hbox(v, 2)
	lr.alignment = BoxContainer.ALIGNMENT_CENTER
	UiKit.label(lr, "LONGEST RALLY", &"CaptionLabel").vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	UiKit.label(lr, "%d HITS" % int(st.get("longest_rally", 0)), &"GoldHeading")
	# Buttons.
	var foot := UiKit.hbox(v, 2)
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	if kind == "tour":
		if won and not res.get("tour_complete", false):
			buttons.next = UiKit.button(foot, "NEXT MATCH", func() -> void: app.tour_next(), true)
		elif not won:
			buttons.rematch = UiKit.button(foot, "RETRY", func() -> void: app.rematch(), true)
		buttons.ladder = UiKit.button(foot, "LADDER", func() -> void: app.end_game("tour"))
	else:
		buttons.rematch = UiKit.button(foot, "REMATCH", func() -> void: app.rematch(), true)
	buttons.menu = UiKit.button(foot, "MENU", func() -> void: app.quit_to_menu())
	for b in buttons.values():
		b.custom_minimum_size.x = 200
	first_focus = buttons.get("next", buttons.get("rematch", buttons.menu))


func _animate_trophy() -> void:
	if trophy == null:
		return
	trophy.pivot_offset = trophy.size * 0.5
	trophy.scale = Vector2.ONE * 0.6
	trophy.modulate.a = 0.0
	var tw := create_tween().set_parallel(true)
	tw.tween_property(trophy, "scale", Vector2.ONE, UiPalette.MOTION_SLOW).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(trophy, "modulate:a", 1.0, UiPalette.MOTION_SLOW).set_ease(Tween.EASE_OUT)


func back() -> void:
	app.quit_to_menu()
