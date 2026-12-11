extends Node3D
## T005 standalone demo: the AI (far end, side 1) rallies against a mirrored AI (near end) on a
## venue table, seen from the play camera. Both are floating bats only (AGENTS.md rule 11).
##   Godot --path godot res://scenes/ai_demo.tscn -- [--level=3] [--style=attacker]
##        [--near-level=2] [--near-style=allround] [--venue=grand_dome] [--seed=1]
## Tests drive it with autoplay = false and advance(dt) (tests/visual/t005_capture.gd).

const TS := preload("res://scripts/sim/table_spec.gd")
const Tuning := preload("res://scripts/sim/tuning.gd")
const AiPlayer := preload("res://scripts/ai/ai_player.gd")
const AiRally := preload("res://scripts/ai/ai_rally.gd")
const OpponentBatView := preload("res://scripts/ai/opponent_bat_view.gd")
const BlobShadow := preload("res://scripts/player/blob_shadow.gd")

const BALL_GLB := "res://assets/models/ball.glb"
const LEVEL_PATH := "res://ai/levels/level_%d.tres"
const POINT_PAUSE := 1.3

@export var far_level := 3
@export var far_style := "allround"
@export var near_level := 2
@export var near_style := "allround"
@export var venue_id := "grand_dome"
@export var seed_value := 1
@export var autoplay := true

var tuning := Tuning.new()
var rally: AiRally
var far_ai: AiPlayer
var near_ai: AiPlayer
var far_view: Node3D
var near_view: Node3D
var venue: Node3D
var ball: Node3D
var ball_shadow: MeshInstance3D
var points := 0
var score := [0, 0]
var last_result := {}
var _pause := 0.0

@onready var camera: Camera3D = $PlayCamera


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--level="):
			far_level = int(a.trim_prefix("--level="))
		elif a.begins_with("--style="):
			far_style = a.trim_prefix("--style=")
		elif a.begins_with("--near-level="):
			near_level = int(a.trim_prefix("--near-level="))
		elif a.begins_with("--near-style="):
			near_style = a.trim_prefix("--near-style=")
		elif a.begins_with("--venue="):
			venue_id = a.trim_prefix("--venue=")
		elif a.begins_with("--seed="):
			seed_value = int(a.trim_prefix("--seed="))
	build()


func build() -> void:
	var vs: PackedScene = load("res://scenes/venues/%s.tscn" % venue_id)
	if vs != null:
		venue = vs.instantiate()
		add_child(venue)
	far_ai = AiPlayer.new(_profile(far_level, far_style), tuning, TS.SIDE_OPPONENT, seed_value * 2 + 1)
	near_ai = AiPlayer.new(_profile(near_level, near_style), tuning, TS.SIDE_PLAYER, seed_value * 2 + 2)
	rally = AiRally.new(tuning, near_ai, far_ai)
	far_view = OpponentBatView.new()
	add_child(far_view)
	far_view.setup(far_ai, tuning)
	near_view = OpponentBatView.new()
	add_child(near_view)
	near_view.setup(near_ai, tuning)
	_make_ball()
	camera.make_current()
	rally.begin_point(1)
	_sync()


func _profile(level: int, style: String) -> Resource:
	var p: Resource = load(LEVEL_PATH % clampi(level, 0, 3))
	return p.styled(style)


func _make_ball() -> void:
	if ResourceLoader.exists(BALL_GLB):
		ball = (load(BALL_GLB) as PackedScene).instantiate()
	else:
		ball = MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = TS.BALL_R
		sm.height = TS.BALL_R * 2.0
		(ball as MeshInstance3D).mesh = sm
	ball.name = "Ball"
	add_child(ball)
	# White, slight emission so it never disappears (ART_BIBLE section 4).
	for mi in ball.find_children("*", "MeshInstance3D", true, false) + ([ball] if ball is MeshInstance3D else []):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(1, 1, 1)
		m.roughness = 0.35
		m.emission_enabled = true
		m.emission = Color(1, 1, 1)
		m.emission_energy_multiplier = 0.35
		mi.material_override = m
	ball_shadow = BlobShadow.make("BallShadow")
	add_child(ball_shadow)


func _process(delta: float) -> void:
	if autoplay:
		advance(minf(delta, 1.0 / 30.0))


## One frame of the demo: rally tick, views, point pause and next serve.
func advance(dt: float) -> Dictionary:
	var res := {}
	if _pause > 0.0:
		_pause -= dt
		# Keep the bats alive (bob / celebrate) while the ball is dead.
		far_ai.update(far_ai.clock + dt, dt, rally.sim)
		near_ai.update(near_ai.clock + dt, dt, rally.sim)
		if _pause <= 0.0:
			points += 1
			rally.clock = far_ai.clock
			rally.begin_point(1 if (points / 2) % 2 == 0 else 0)
	else:
		res = rally.tick(dt)
		if not res.is_empty():
			last_result = res
			score[int(res.winner)] += 1
			var win_view: Node3D = far_view if int(res.winner) == TS.SIDE_OPPONENT else near_view
			var lose_view: Node3D = near_view if win_view == far_view else far_view
			win_view.celebrate()
			lose_view.sulk()
			_pause = POINT_PAUSE
	far_view.update_view(dt)
	near_view.update_view(dt)
	_sync()
	return res


func _sync() -> void:
	var p := rally.sim.get_render_position()
	ball.global_position = p
	BlobShadow.place(ball_shadow, p, 0.06, 0.5)
