extends MeshInstance3D
## Bat swing ribbon (T008, ART_BIBLE 4: "Swing trail = bright ribbon in the player's colour").
## A bright, additive, unshaded strip following a point on the bat's blade edge. It fades in
## (FADE_IN) once the bat moves faster than `speed_threshold` and fades out over `fade_out`
## (0.15 s) when it slows down; below the threshold it never appears. Tapered toward the tail,
## smoothed with Catmull-Rom over the sampled points, one ImmediateMesh surface = one draw call.
##
## API
##   track(node: Node3D)   follow this node (e.g. a marker on the blade's top edge);
##                         `edge_offset` is added in the node's local space
##   set_color(c: Color)   side colour: UiPalette.PLAYER (coral) / UiPalette.OPPONENT (cyan)
##   set_speed(v: float)   bat speed (m/s) for this frame; when not called, the speed is
##                         measured from the tracked point's motion
##   tick(dt)              advance (called from _process unless `autoplay` is false)
##   fx_enabled            false = clears and never draws
##
## Preload it: const BatRibbon := preload("res://scripts/fx/bat_ribbon.gd")

const RibbonStrip := preload("res://scripts/fx/ribbon_strip.gd")
const UiPalette := preload("res://scripts/ui/ui_palette.gd")
const SHADER := preload("res://assets/fx/ribbon.gdshader")

const FADE_IN := 0.04 ## s from 0 to full once above the threshold

## Bat speed (m/s) above which the ribbon shows. T003 drives are 3-8 m/s of bat speed, blocks
## stay under tuning.block_speed (0.6 m/s); 2.2 keeps slow positioning moves ribbon-free.
@export var speed_threshold := 2.2
## Seconds of fade-out after the bat slows below the threshold.
@export var fade_out := 0.15
## Seconds of history the ribbon spans (its length follows the swing speed). T012: 0.14 ->
## 0.26 s so a swing leaves a comet tail over the table instead of a short smear.
@export var trail_time := 0.26
## T010: longest path the ribbon spans (m of world arc length). The swing's wind-up comes from
## low and near the camera, where perspective made the old time-only trail a long streak down
## the screen; capped, it stays a comet tail hugging the blade's path over the table.
@export var max_length := 0.6
## T010: the trail's offsets from the blade along `squash_axis` (main sets the hitting
## surface's up direction) are scaled by this, so a stroke, which is mostly an upward sweep,
## leaves a flatter arc sweeping sideways over the table instead of a streak down the screen.
## 1 = the sampled path.
@export var rise_squash := 0.4
var squash_axis := Vector3.ZERO
## Full width at the head (m, world). The blade is 0.15 m across at 1x (drawn at 2x).
## T012: 0.09 -> 0.13.
@export var width := 0.15
## Depth push (m) of the strip behind the bat (ribbon.gdshader depth_push): the blade hides
## the ribbon where they overlap on screen, so it trails *behind* the bat.
@export var depth_push := 0.18:
	set(v):
		depth_push = v
		if _mat:
			_mat.set_shader_parameter("depth_push", v)
@export var subdiv := 4
## Local offset on the tracked node (e.g. the blade's top edge).
@export var edge_offset := Vector3.ZERO
@export var autoplay := true
@export var fx_enabled := true:
	set(v):
		fx_enabled = v
		if not v:
			_strip.clear()
			level = 0.0
			mesh.clear_surfaces()
			visible = false

## Current fade level 0..1 (alpha multiplier).
var level := 0.0
var color := UiPalette.PLAYER
## Last speed used (m/s) and whether it came from set_speed().
var speed := 0.0
var vertex_count := 0

var _strip := RibbonStrip.new(48)
var _target: Node3D
var _ext_speed := -1.0
var _clock := 0.0
var _last_pos := Vector3.ZERO
var _has_last := false
var _mat: ShaderMaterial


func _init() -> void:
	mesh = ImmediateMesh.new()
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_mat.set_shader_parameter("intensity", 1.35)
	_mat.set_shader_parameter("core", 0.45)
	_mat.set_shader_parameter("cover", 0.75)
	_mat.set_shader_parameter("depth_push", depth_push)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	top_level = true
	visible = false
	name = "BatRibbon"


func _ready() -> void:
	global_transform = Transform3D.IDENTITY


func track(node: Node3D) -> void:
	_target = node
	_has_last = false
	_strip.clear()


func set_color(c: Color) -> void:
	color = c


func set_speed(v: float) -> void:
	_ext_speed = v


func _process(delta: float) -> void:
	if autoplay:
		tick(delta)


## Pure state update (no rendering): sample the tracked point, measure speed, fade. Exposed so
## tests can drive it headless.
func advance(dt: float, p: Vector3) -> void:
	_clock += dt
	var measured := 0.0
	if _has_last and dt > 0.0:
		measured = p.distance_to(_last_pos) / dt
	_last_pos = p
	_has_last = true
	speed = _ext_speed if _ext_speed >= 0.0 else measured
	_ext_speed = -1.0
	if speed >= speed_threshold:
		level = minf(1.0, level + dt / FADE_IN)
	else:
		level = maxf(0.0, level - dt / fade_out)
	if level > 0.0:
		_strip.push(p, _clock)
	else:
		_strip.clear()
	# The trail spans more time while fading so the tail visibly shrinks rather than pops.
	_strip.prune(_clock, trail_time)
	_strip.prune_length(max_length)


func tick(dt: float) -> void:
	if not fx_enabled or _target == null or not is_instance_valid(_target):
		return
	advance(dt, _target.global_transform * edge_offset)
	_rebuild()


func _rebuild() -> void:
	if level <= 0.0 or _strip.count < 2:
		visible = false
		vertex_count = 0
		mesh.clear_surfaces()
		return
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var eye := cam.global_position if cam != null else Vector3(0, 2, 4)
	var n := _strip.build_spine(subdiv)
	if squash_axis != Vector3.ZERO and rise_squash < 1.0:
		_strip.squash(n, squash_axis, rise_squash)
	var c := Color(color.r, color.g, color.b, level)
	vertex_count = _strip.write_mesh(mesh, _mat, n, eye, width, 0.5, c, 0.9)
	visible = vertex_count > 0


## For tests: the sample buffer.
func strip():
	return _strip
