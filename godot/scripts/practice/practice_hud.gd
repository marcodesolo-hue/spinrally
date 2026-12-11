extends CanvasLayer
## Practice HUD (T003; restyled in T004): returns in a row, best, last shot speed (km/h) and
## spin type, the last result, and a short control hint. Styling comes only from the shared
## theme res://ui/theme.tres (ART_BIBLE section 6) through theme type variations; colours set
## at run time come from UiPalette. The hint is a short pill top-centre, so the lower third of
## the screen stays free for the bat.

const UiPalette := preload("res://scripts/ui/ui_palette.gd")
const THEME := preload("res://ui/theme.tres")

const RESULT_TEXT := {
	"in": "IN", "net": "NET", "long": "LONG", "wide": "WIDE", "own_half": "OWN HALF",
	"out": "OUT", "no_contact": "MISSED",
}
const HINT := "Swipe through the ball  ·  Esc frees the cursor"
const HINT_PAUSED := "Paused: click to play"

var _streak: Label
var _best: Label
var _shot: Label
var _result: Label
var _hint: PanelContainer
var _hint_label: Label
var _drill: Label
var _result_t := 0.0
var _hint_fade := false


func _ready() -> void:
	name = "PracticeHud"
	var root := Control.new()
	root.name = "Root"
	root.theme = THEME
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	var panel := PanelContainer.new()
	panel.position = Vector2(24, 24)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	panel.add_child(v)
	_drill = _label(v, "PRACTICE", &"CaptionLabel")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 32)
	v.add_child(row)
	var c1 := VBoxContainer.new()
	c1.add_theme_constant_override("separation", -6)
	row.add_child(c1)
	_label(c1, "IN A ROW", &"CaptionLabel")
	_streak = _label(c1, "0", &"StatNumber")
	var c2 := VBoxContainer.new()
	c2.add_theme_constant_override("separation", -6)
	row.add_child(c2)
	_label(c2, "BEST", &"CaptionLabel")
	_best = _label(c2, "0", &"StatNumber")
	_best.add_theme_color_override("font_color", UiPalette.GOLD)
	_shot = _label(v, "SWIPE THROUGH THE BALL", &"CaptionLabel")
	_shot.add_theme_color_override("font_color", UiPalette.TEXT)
	_result = Label.new()
	_result.theme_type_variation = &"CalloutLabel"
	# Top-right corner: clear of the ball's path and the machine (ART_BIBLE 7.3).
	_result.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_result.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_result.offset_top = 8
	_result.offset_left = -424
	_result.offset_right = -32
	_result.modulate.a = 0.0
	root.add_child(_result)
	_hint = PanelContainer.new()
	_hint.theme_type_variation = &"HintPill"
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.offset_top = 16
	root.add_child(_hint)
	_hint_label = Label.new()
	_hint_label.theme_type_variation = &"HintLabel"
	_hint_label.text = HINT
	_hint.add_child(_hint_label)


func _label(parent: Node, text: String, variation: StringName) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = variation
	parent.add_child(l)
	return l


func set_drill(drill: String) -> void:
	_drill.text = "PRACTICE  ·  %s" % drill.to_upper()


func set_paused(paused: bool) -> void:
	_hint.modulate.a = 1.0
	_hint_fade = not paused and _hint_fade
	_hint_label.text = HINT_PAUSED if paused else HINT


## Session events of one frame (PracticeSession.update()).
func on_events(events: Array, session) -> void:
	for e in events:
		if e.type == "hit":
			var s: Dictionary = e.shot
			_shot.text = "LAST  %d KM/H  ·  %s" % [roundi(s.speed_kmh), s.spin_label]
		elif e.type == "result":
			_result.text = RESULT_TEXT.get(e.result, e.result.to_upper())
			_result.add_theme_color_override("font_color", UiPalette.GOOD if e.result == "in" else UiPalette.PLAYER)
			_result_t = 0.9
			_result.scale = Vector2.ONE
			if e.result == "in" and session.returns >= 3:
				_hint_fade = true
	_streak.text = str(session.streak)
	_best.text = str(session.best)


func _process(delta: float) -> void:
	if _hint_fade and _hint.modulate.a > 0.0:
		_hint.modulate.a = maxf(0.0, _hint.modulate.a - delta / UiPalette.MOTION_SLOW)
	if _result_t > 0.0:
		_result_t -= delta
		_result.modulate.a = clampf(_result_t / UiPalette.MOTION_SLOW, 0.0, 1.0)
