extends "res://scripts/ui/menu_screen.gd"
## Tutorial (T009; first launch, skippable, replayable from Practice): five short steps played
## in a practice venue, each completed by doing it, with a pill hint top-centre:
##   1 MOVE THE BAT      move the bat about (1.2 m of bat travel); T014: the hint names the
##                       auto-height control (cursor = side / forward-back, height automatic)
##   2 BLOCK             hold the bat still in the ball's path (a "block" contact)
##   3 SWIPE TO HIT      swipe through the ball (a drive or chop)
##   4 SPIN              swipe up through the ball (topspin) and down (backspin)
##   5 SERVE             click to toss, swipe up through the falling ball (a match vs Rookie)
## Steps 1-4 run on the ball machine (main.tscn practice mode), step 5 in match mode with the
## score bar hidden. Progress lives in app.tutorial so the pause menu (Esc: Resume / Skip step /
## End tutorial) and the switch to match mode keep it. This overlay never takes the mouse.

const STEPS := [
	["MOVE THE BAT", "Move the cursor: side to side and forward or back. The height is automatic"],
	["BLOCK", "Hold the bat still where the ball will come: it bounces back"],
	["SWIPE TO HIT", "Swipe through the ball as it arrives for a drive"],
	["TOPSPIN AND BACKSPIN", "Swipe up through the ball for topspin, down for backspin"],
	["SERVE", "Click to toss the ball, then swipe up through it as it falls"],
]
## T014: step 1's hint in the manual bat height mode (the T003 control).
const MOVE_MANUAL := "Move the cursor: up lifts the bat toward the net, sideways moves it across"
const TRAVEL := 1.2
const ADVANCE_AFTER := 0.9

var pill: PanelContainer
var step_tag: Label
var hint: Label
var pips: HBoxContainer
var _last_bat := Vector3.INF
var _advance_at := -1.0


func blocks_input() -> bool:
	return false


func _build() -> void:
	var top := UiKit.vbox(self, 1)
	top.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	top.offset_left = -480
	top.offset_right = 480
	top.offset_top = 3 * UiPalette.GRID
	top.alignment = BoxContainer.ALIGNMENT_BEGIN
	pill = UiKit.panel(top, &"HintPill")
	pill.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var h := UiKit.hbox(pill, 2)
	var tag := UiKit.panel(h, &"GoldPill")
	tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	step_tag = UiKit.label(tag, "", &"TagLabel")
	hint = UiKit.label(h, "", &"HintLabel")
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pips = UiKit.hbox(top, 1)
	pips.alignment = BoxContainer.ALIGNMENT_CENTER
	for i in STEPS.size():
		var p := Panel.new()
		p.custom_minimum_size = Vector2(12, 12)
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pips.add_child(p)
	var fp := UiKit.panel(top, &"MutedPill")
	fp.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	key_hint(fp, "Esc: pause, skip a step or end the tutorial")
	main_panel = pill
	if app.game:
		app.game.session_events.connect(on_events)
		_hide_game_hud()
	_show()


func _hide_game_hud() -> void:
	var g = app.game
	if g.hud:
		g.hud.visible = false
	if g.match_hud:
		g.match_hud.visible = false


func state() -> Dictionary:
	return app.tutorial


func step() -> int:
	return int(state().step)


func _show() -> void:
	var i := mini(step(), STEPS.size() - 1)
	if step() >= STEPS.size():
		step_tag.text = "DONE"
		hint.text = "Tutorial complete. Have a good game!"
	else:
		step_tag.text = "%d / %d  ·  %s" % [i + 1, STEPS.size(), STEPS[i][0]]
		var extra := ""
		if i == 3:
			var got: Dictionary = state().got
			extra = "   [topspin %s  ·  backspin %s]" % ["done" if got.has("TOPSPIN") else "to do",
					"done" if got.has("BACKSPIN") else "to do"]
		var text: String = STEPS[i][1]
		if i == 0 and app.config and app.config.height_mode == "manual":
			text = MOVE_MANUAL
		hint.text = text + extra
	for k in pips.get_child_count():
		(pips.get_child(k) as Panel).theme_type_variation = &"PipPlayer" if k < step() else &"PipEmpty"


## Session events from the game (practice or match).
func on_events(events: Array) -> void:
	if _advance_at > 0.0 or step() >= STEPS.size():
		return
	for e in events:
		if e.type != "hit":
			continue
		var shot: Dictionary = e.get("shot", {})
		var kind: String = shot.get("kind", "")
		match step():
			1:
				if kind == "block":
					complete_step()
			2:
				if kind in ["drive", "chop"]:
					complete_step()
			3:
				var lab: String = shot.get("spin_label", "")
				if lab in ["TOPSPIN", "BACKSPIN"]:
					state().got[lab] = true
					_show()
					if state().got.has("TOPSPIN") and state().got.has("BACKSPIN"):
						complete_step()
			4:
				if int(e.get("id", -1)) == 0 and e.get("serve", false):
					complete_step()


func complete_step() -> void:
	if _advance_at > 0.0:
		return
	print("[tutorial] step %d done (%s)" % [step() + 1, STEPS[step()][0]])
	step_tag.text = "NICE!"
	if app.has_method("tutorial_step_done"):
		app.tutorial_step_done(step())
	_advance_at = 0.0001 + ADVANCE_AFTER


func _process(delta: float) -> void:
	if app == null or app.game == null or app.paused:
		return
	if _advance_at > 0.0:
		_advance_at -= delta
		if _advance_at <= 0.0:
			_advance_at = -1.0
			app.tutorial_advance()
		return
	if step() == 0 and app.game.bat:
		var p: Vector3 = app.game.bat.contact_pos
		if _last_bat.x != INF:
			state().travel = float(state().travel) + p.distance_to(_last_bat)
			if float(state().travel) >= TRAVEL:
				complete_step()
		_last_bat = p


func back() -> void:
	app.pause()
