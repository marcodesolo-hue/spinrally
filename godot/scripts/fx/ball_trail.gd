extends MeshInstance3D
## Ball trail (T008, ART_BIBLE 4 "thin trail at speed", 7.3 "effects never cover the ball's
## path"). A thin additive strip behind the ball, shown above `min_speed`; smashes (speed >=
## `smash_speed`) make it hotter (warmer, brighter) and longer. It never covers the ball: the
## strip starts `gap` metres of path behind the ball centre (more than 2 ball diameters) and is
## never wider than `width` (0.6 of the ball's diameter) so it reads as a tail, not a halo.
##
## API
##   track(node: Node3D)       follow the ball's node (its global position)
##   push(pos, dt)             or feed positions yourself (e.g. sim.get_render_position())
##   set_speed(v)              ball speed (m/s) this frame; measured from motion otherwise
##   reset()                   clear (new rally, ball teleported)
##   tick(dt)                  advance (from _process unless `autoplay` is false)
##   fx_enabled                false = clears and never draws
##
## Preload it: const BallTrail := preload("res://scripts/fx/ball_trail.gd")

const RibbonStrip := preload("res://scripts/fx/ribbon_strip.gd")
const UiPalette := preload("res://scripts/ui/ui_palette.gd")
const TS := preload("res://scripts/sim/table_spec.gd")
const SHADER := preload("res://assets/fx/ribbon.gdshader")

## Below this speed (m/s) there is no trail (serves, lobs and rolling balls stay clean).
@export var min_speed := 6.0
## At or above this speed the trail is a smash trail (brief: smash > ~16 m/s).
@export var smash_speed := 16.0
@export var trail_time := 0.07
@export var smash_trail_time := 0.14
@export var width := 0.024 ## m (ball diameter 0.04)
@export var smash_width := 0.03
@export var gap := 0.09 ## m of path left clear behind the ball centre
@export var color := Color(1.0, 1.0, 1.0, 0.55)
@export var smash_color := Color(1.0, 0.86, 0.45, 0.95) ## warm white -> UiPalette.GOLD tint
@export var autoplay := true
@export var fx_enabled := true:
	set(v):
		fx_enabled = v
		if not v:
			reset()
			visible = false

var level := 0.0
var heat := 0.0 ## 0 normal .. 1 smash
var speed := 0.0
var vertex_count := 0

var _strip := RibbonStrip.new(40)
var _target: Node3D
var _ext_speed := -1.0
var _clock := 0.0
var _last := Vector3.ZERO
var _has_last := false
var _mat: ShaderMaterial


func _init() -> void:
	mesh = ImmediateMesh.new()
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_mat.set_shader_parameter("intensity", 1.0)
	_mat.set_shader_parameter("core", 0.7)
	_mat.set_shader_parameter("cover", 0.2)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	top_level = true
	visible = false
	name = "BallTrail"


func _ready() -> void:
	global_transform = Transform3D.IDENTITY


func track(node: Node3D) -> void:
	_target = node
	reset()


func set_speed(v: float) -> void:
	_ext_speed = v


func reset() -> void:
	_strip.clear()
	_has_last = false
	level = 0.0
	heat = 0.0
	if mesh:
		mesh.clear_surfaces()


func _process(delta: float) -> void:
	if autoplay:
		tick(delta)


func tick(dt: float) -> void:
	if not fx_enabled or _target == null or not is_instance_valid(_target):
		return
	push(_target.global_position, dt)


## Feeds one ball position (call once per rendered frame).
func push(p: Vector3, dt: float) -> void:
	if not fx_enabled:
		return
	_clock += dt
	var measured := 0.0
	if _has_last and dt > 0.0:
		measured = p.distance_to(_last) / dt
	_last = p
	_has_last = true
	speed = _ext_speed if _ext_speed >= 0.0 else measured
	_ext_speed = -1.0
	var goal := 1.0 if speed >= min_speed else 0.0
	level = move_toward(level, goal, dt / (0.03 if goal > level else 0.12))
	var hot_goal := clampf(inverse_lerp(smash_speed - 2.0, smash_speed, speed), 0.0, 1.0)
	heat = move_toward(heat, hot_goal, dt / (0.02 if hot_goal > heat else 0.25))
	if level > 0.0:
		_strip.push(p, _clock)
	else:
		_strip.clear()
	_strip.prune(_clock, lerpf(trail_time, smash_trail_time, heat))
	_rebuild()


func _rebuild() -> void:
	if level <= 0.0 or _strip.count < 2:
		visible = false
		vertex_count = 0
		mesh.clear_surfaces()
		return
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var eye := cam.global_position if cam != null else Vector3(0, 2, 4)
	var n := _strip.build_spine(3, gap)
	var c := color.lerp(smash_color, heat)
	c.a *= level
	_mat.set_shader_parameter("intensity", lerpf(1.0, 1.6, heat))
	_mat.set_shader_parameter("cover", lerpf(0.2, 0.45, heat))
	vertex_count = _strip.write_mesh(mesh, _mat, n, eye, lerpf(width, smash_width, heat), 0.5, c, 1.4)
	visible = vertex_count > 0


## Distance (m) from the ball centre to the nearest trail vertex this frame (tests: > ball r).
func min_distance_to(p: Vector3, n_hint: int = -1) -> float:
	var n := _strip.build_spine(3, gap) if n_hint < 0 else n_hint
	var best := INF
	for i in n:
		best = minf(best, _strip.spine_point(i).distance_to(p) - lerpf(width, smash_width, heat) * 0.5)
	return best
