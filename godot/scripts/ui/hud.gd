extends CanvasLayer
## Match HUD (T004, ART_BIBLE.md section 6 "Score bar"): our own score bar top-centre — two
## rounded side-colour blocks (player coral | opponent cyan) with names and big point numbers,
## a gold serve dot beside the server's block, games as pips under the bar, a gold pill tag
## for GAME POINT / MATCH POINT / DEUCE — and a short hint pill under it. A point-result
## callout ("OUT!", "NET", "LET", "ACE!" ...) shows in the centre for ~1 s between points. The
## lower third of the screen stays free for the bat. All styling comes from res://ui/theme.tres
## (theme_type_variation per node in scenes/ui/hud.tscn); colours set at run time come from
## UiPalette. Motion: score numbers pop 1.0 -> 1.15 -> 1.0; callout and hint fade in 150 ms,
## out 250 ms (ease-out).

const UiPalette := preload("res://scripts/ui/ui_palette.gd")
const MatchState := preload("res://scripts/match/match_state.gd")

const CALLOUT_HOLD := 1.0

@onready var _root: Control = $Root
@onready var _bar: PanelContainer = $Root/Top/ScoreBar
@onready var _name_p: Label = $Root/Top/ScoreBar/V/Blocks/PlayerBlock/H/Name
@onready var _name_o: Label = $Root/Top/ScoreBar/V/Blocks/OpponentBlock/H/Name
@onready var _num_p: Label = $Root/Top/ScoreBar/V/Blocks/PlayerBlock/H/Num
@onready var _num_o: Label = $Root/Top/ScoreBar/V/Blocks/OpponentBlock/H/Num
@onready var _dot_p: Panel = $Root/Top/ScoreBar/V/Blocks/ServeDotP
@onready var _dot_o: Panel = $Root/Top/ScoreBar/V/Blocks/ServeDotO
@onready var _pips_p: HBoxContainer = $Root/Top/ScoreBar/V/Pips/PipsP
@onready var _pips_o: HBoxContainer = $Root/Top/ScoreBar/V/Pips/PipsO
@onready var _tag: PanelContainer = $Root/Top/Row/Tag
@onready var _tag_label: Label = $Root/Top/Row/Tag/Label
@onready var _hint: PanelContainer = $Root/Top/Row/Hint
@onready var _hint_label: Label = $Root/Top/Row/Hint/Label
@onready var _callout: VBoxContainer = $Root/Callout
@onready var _callout_big: Label = $Root/Callout/Big
@onready var _callout_sub: Label = $Root/Callout/Sub

var opponent_name := "WALL BOT"
## T009: the app shows a results screen after the match, so the match-over callout drops its
## "click to play again".
var managed := false
var _shown := [-1, -1]
var _callout_tween: Tween
var _hint_tween: Tween
var _hint_text := ""


func _ready() -> void:
	_callout.modulate.a = 0.0
	_tag.visible = false
	_hint.modulate.a = 0.0
	_hint.visible = false


func set_names(player: String, opponent: String) -> void:
	_name_p.text = player.to_upper()
	opponent_name = opponent.to_upper()
	_name_o.text = opponent_name


## Updates numbers, serve dot, pips and tag from the match state. Numbers that changed pop.
func show_score(m: MatchState) -> void:
	for s in 2:
		var lbl: Label = _num_p if s == 0 else _num_o
		var v: int = m.points[s]
		if v != _shown[s]:
			lbl.text = str(v)
			if _shown[s] >= 0:
				_pop(lbl)
			_shown[s] = v
	_dot_p.modulate.a = 1.0 if m.server == 0 and not m.over else 0.0
	_dot_o.modulate.a = 1.0 if m.server == 1 and not m.over else 0.0
	_set_pips(_pips_p, m.games_to_win(), m.games[0], "PipPlayer")
	_set_pips(_pips_o, m.games_to_win(), m.games[1], "PipOpponent")
	var tag := m.tag()
	_tag.visible = tag != ""
	_tag_label.text = tag


func _set_pips(box: HBoxContainer, n: int, won: int, filled: String) -> void:
	while box.get_child_count() < n:
		var p := Panel.new()
		p.custom_minimum_size = Vector2(12, 12)
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(p)
	while box.get_child_count() > n:
		var c := box.get_child(box.get_child_count() - 1)
		box.remove_child(c)
		c.queue_free()
	for i in n:
		(box.get_child(i) as Panel).theme_type_variation = filled if i < won else &"PipEmpty"


func _pop(lbl: Label) -> void:
	lbl.pivot_offset = lbl.size * 0.5
	var tw := create_tween()
	tw.tween_property(lbl, "scale", Vector2.ONE * UiPalette.POP_SCALE, 0.08).set_ease(Tween.EASE_OUT)
	tw.tween_property(lbl, "scale", Vector2.ONE, 0.14).set_ease(Tween.EASE_OUT)


## Short instruction pill under the score bar ("" hides it).
func set_hint(text: String) -> void:
	if text == _hint_text:
		return
	_hint_text = text
	if _hint_tween:
		_hint_tween.kill()
	_hint_tween = create_tween()
	if text == "":
		_hint_tween.tween_property(_hint, "modulate:a", 0.0, UiPalette.MOTION_SLOW).set_ease(Tween.EASE_OUT)
		_hint_tween.tween_callback(func() -> void: _hint.visible = false)
	else:
		_hint_label.text = text
		_hint.visible = true
		_hint_tween.tween_property(_hint, "modulate:a", 1.0, UiPalette.MOTION_FAST).set_ease(Tween.EASE_OUT)


func hint_text() -> String:
	return _hint_text


## Centre callout for ~1 s (hold seconds, then a 250 ms fade).
func show_callout(big: String, sub: String, color: Color, hold: float = CALLOUT_HOLD) -> void:
	_callout_big.text = big
	_callout_sub.text = sub
	_callout_big.add_theme_color_override("font_color", color)
	if _callout_tween:
		_callout_tween.kill()
	_callout.modulate.a = 0.0
	_callout.scale = Vector2.ONE * 0.92
	_callout.pivot_offset = _callout.size * 0.5
	_callout_tween = create_tween().set_parallel(true)
	_callout_tween.tween_property(_callout, "modulate:a", 1.0, UiPalette.MOTION_FAST).set_ease(Tween.EASE_OUT)
	_callout_tween.tween_property(_callout, "scale", Vector2.ONE, UiPalette.MOTION_FAST).set_ease(Tween.EASE_OUT)
	_callout_tween.chain().tween_property(_callout, "modulate:a", 0.0, UiPalette.MOTION_SLOW) \
			.set_delay(hold).set_ease(Tween.EASE_OUT)


## T010: hides a running callout at once (a camera fly-in starts: no ghost text over it).
func clear_callout() -> void:
	if _callout_tween:
		_callout_tween.kill()
	_callout.modulate.a = 0.0


func callout_visible() -> bool:
	return _callout.modulate.a > 0.01


## Callout text for a referee decision: [big, sub, colour]. From the player's point of view.
func callout_for(d: Dictionary) -> Array:
	if d.get("let", false):
		return ["LET", "REPLAY THE SERVE", UiPalette.GOLD]
	var you: bool = int(d.winner) == 0
	var who := "POINT TO YOU" if you else "POINT TO " + opponent_name
	# The winner's colour: `good` for the player, the opponent's cyan for the bot (coral is the
	# player's own side colour, so it never marks a point lost).
	var col: Color = UiPalette.GOOD if you else UiPalette.OPPONENT
	var reason: String = d.reason
	match reason:
		"unreturned", "double_bounce":
			if d.get("serve", false) and int(d.get("rally", 0)) == 0:
				return ["ACE!", who, UiPalette.GOLD if you else col]
			return ["WINNER!" if you else "MISSED", who, col]
		"long":
			return ["OUT!", "LONG  ·  " + who, col]
		"wide":
			return ["OUT!", "WIDE  ·  " + who, col]
		"side_face":
			return ["OUT!", "OFF THE SIDE  ·  " + who, col]
		"net", "serve_net":
			return ["NET", who, col]
		"own_side":
			return ["OWN SIDE", who, col]
		"volley":
			return ["VOLLEY", "HIT BEFORE THE BOUNCE  ·  " + who, col]
		"double_hit":
			return ["DOUBLE HIT", who, col]
		"serve_no_own", "serve_double":
			return ["FAULT", "SERVE MUST BOUNCE ON YOUR SIDE  ·  " + who if not you else "BAD SERVE  ·  " + who, col]
	return ["OUT!", who, col]


## Session events of one frame (MatchSession.update()): callouts, hints, score.
func on_events(events: Array, session) -> void:
	var m: MatchState = session.score
	for e in events:
		match e.type:
			"point":
				var c := callout_for(e)
				var aw: Dictionary = e.award
				if aw.match_over:
					var won: bool = aw.match_winner == 0
					var sub := "GAMES %d-%d" % [m.games[0], m.games[1]]
					if not managed:
						sub += "  ·  CLICK TO PLAY AGAIN"
					show_callout("YOU WIN!" if won else opponent_name + " WINS", sub,
							UiPalette.GOLD if won else UiPalette.OPPONENT, 3600.0)
				elif aw.game_over:
					var g: Array = m.history[-1]
					show_callout(c[0], "GAME %d-%d  ·  %s" % [g[0], g[1], "GAME TO YOU" if aw.game_winner == 0 else "GAME TO " + opponent_name], c[2], 1.8)
				else:
					show_callout(c[0], c[1], c[2])
			"let":
				var c2 := callout_for({"let": true})
				show_callout(c2[0], c2[1], c2[2])
			"serve_ready":
				set_hint("Your serve: click to toss, then swipe up through the ball" if e.server == 0 else "%s serves" % opponent_name)
			"retoss", "whiff":
				set_hint("Toss again: click, then swipe up through the falling ball")
			"toss":
				set_hint("Swipe up through the ball as it falls")
			"hit":
				if e.id == 0 or (e.id == 1 and not e.get("serve", false)):
					set_hint("")
	show_score(m)


## The root control (for tests: layout rectangles).
func bar_rect() -> Rect2:
	return _bar.get_global_rect()


func top_rect() -> Rect2:
	var r := _bar.get_global_rect()
	if _tag.visible:
		r = r.merge(_tag.get_global_rect())
	if _hint.visible:
		r = r.merge(_hint.get_global_rect())
	return r
