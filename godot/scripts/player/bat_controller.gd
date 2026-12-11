extends Node3D
## The player's bat (T003). The cursor is ray-cast from the play camera onto the hitting
## surface (HitSurface, stepped in by the session's shift) and the bat centre is put exactly
## there, every frame, with no positional smoothing: the bat stays under the cursor and the
## visual lag is the frame the event arrives in. The cursor position is taken from the latest
## mouse event in _input (so injected test events work in a minimized window).
##
## Pose (visual only; the stroke model works from the swipe), T013: one face always toward the
## camera (black; red toward the net), no forehand/backhand flip. The blade rolls about the
## camera's view axis continuously with the bat's x: upright at the body centre (x = 0), leaning
## outward toward the sides (roll = max * tanh(x / softness), critically damped spring), so the
## handle always points back and in toward a virtual elbow below the camera (framing references
## references/fury_ref_*.png). On top: the face closes on upward swipes (topspin) and opens on
## downward ones (backspin), turns a little toward a sideways swipe, and turns cross-court in
## proportion to the roll. Arm-like motion, drawn only (the contact point stays the cursor-mapped
## point on the hitting plane, so hitting precision is unchanged): an arc (out at the sides the
## drawn bat comes back toward the camera along the cursor ray, so it stays under the cursor), a
## lunge forward along a fast swipe, and a follow-through after contact (on_contact()).
## All of it is applied to the "Pivot" child; the node itself stays at contact_pos.
##
## T014: height modes (Tuning.height_mode). "auto" (default): the cursor ray is ray-cast at
## the bat's automatic height (auto_height.gd: rests at a neutral height, follows the incoming
## ball's path, follows the serve toss), so the cursor's screen x / y move the bat side to side
## and forward / back and the bat stays under the cursor; set_ball() tells it what the ball is
## doing each frame. "manual": the T003 hitting surface. In both modes swipe_pos is the point
## the session's swipe tracker records: the cursor ray on the T003 plane (HitSurface.brush_point)
## in auto mode, the bat centre in manual mode, so strokes read the same in both. Also T014:
## the blade is pitched so the handle points toward the camera (Tuning.bat_handle_tilt_deg,
## foreshortened like the Fury references); the lunge is held while a ball is on its way to the
## bat (it starts the frame after contact), and as the ball arrives the drawn bat recesses back
## along the view ray behind it (Tuning.bat_contact_recess; same spot on screen), so the 2x
## blade does not cover the ball at the contact frame.
##
## T014a (visual only): the cross-court turn is about the blade's own long axis (so the roll
## reads on screen at nearly full strength), the roll dials are larger (Tuning), the handle is
## drawn shorter and the camera-facing rubber gets a material override (prepare_model()).
##
## The model is res://assets/models/bat.glb (T002), loaded from the .glb file at runtime so a
## newer export is picked up without a reimport; falls back to the imported resource, then to
## a placeholder.

const TS := preload("res://scripts/sim/table_spec.gd")
const Tuning := preload("res://scripts/sim/tuning.gd")
const HitSurface := preload("res://scripts/player/hit_surface.gd")
const BlobShadow := preload("res://scripts/player/blob_shadow.gd")
const AutoHeight := preload("res://scripts/player/auto_height.gd")

const BAT_GLB := "res://assets/models/bat.glb"
## Face closing angle with no swipe (deg): the hitting face points toward the net and a little
## down, so the camera sees the back face nearly face-on.
const BASE_CLOSE_DEG := 22.0
## Face turned cross-court (deg) at full roll, toward the table centre line, so the blade
## reads as an oval with its edge showing at the sides; 0 at the centre (continuous).
const CROSS_YAW_DEG := 32.0
## Face tilt per m/s of swipe up/down the surface (deg), and limits.
const TILT_PER_MS := 7.0
const TILT_MIN_DEG := -45.0 ## open (backspin)
const TILT_MAX_DEG := 25.0 ## closed (topspin)
## Smoothing time constant (s) for the face tilt / swipe yaw.
const TILT_TAU := 0.035
## Lunge: attack and release time constants (s); release 0.065 s returns in ~0.2 s.
const LUNGE_ATTACK := 0.03
const LUNGE_RELEASE := 0.065
## Share of the lunge direction that points at the net (the rest follows the swipe).
const LUNGE_NET := 0.6
## Follow-through: time to the furthest point and total duration (s), extra roll (deg).
const FOLLOW_PEAK := 0.08
const FOLLOW_END := 0.36
const FOLLOW_ROLL_DEG := 14.0
## Contact recess (T014): starts this long (s) before the ball reaches the bat's depth; attack
## and release time constants (s).
const RECESS_T := 0.12
const RECESS_ATTACK := 0.025
const RECESS_RELEASE := 0.03
## Camera eye used for the view axis when no camera is set (play_camera.gd default).
const DEFAULT_EYE := Vector3(0.0, 1.8, 4.0)

var camera: Camera3D
var tuning: Tuning
## Cursor in viewport coordinates (latest mouse event); x < 0 until the first event.
var cursor := Vector2(-1, -1)
## Bat centre on the hitting surface (world).
var contact_pos := Vector3.ZERO
## Body centre the roll is measured from (fixed: the camera's x).
var body_x := 0.0
## Current roll (deg, + = blade leaning right on screen), its goal and spring velocity.
var roll_deg := 0.0
var roll_goal_deg := 0.0
var roll_vel := 0.0
## Drawn offset of the bat from contact_pos (world): arc + lunge + follow-through.
var visual_offset := Vector3.ZERO
## Process frame of the last contact_pos change (latency measurement).
var moved_frame := -1
var model_source := ""
## T014: the point the swipe tracker records this frame (see top), the auto height state, and
## the ball the auto height follows (set_ball(): the sim and an AutoHeight context).
var swipe_pos := Vector3.ZERO
var auto: AutoHeight
var ball_sim: BallSim
var ball_ctx := 0
## T014: hold the lunge while a ball is on its way (false = the T013 behaviour, for tests).
var hold_lunge_incoming := true

var _tilt := 0.0 ## rad, + = closed
var _yaw := 0.0
var _lunge := Vector3.ZERO
var _swipe_vel := Vector3.ZERO
var _follow_t := -1.0
var _follow_dir := Vector3.ZERO
var _follow_roll := 0.0
## Contact recess share 0..1 (see Tuning.bat_contact_recess).
var recess := 0.0
var _pivot: Node3D
var _shadow: MeshInstance3D


func setup(p_camera: Camera3D, p_tuning: Tuning) -> void:
	camera = p_camera
	tuning = p_tuning
	name = "PlayerBat"
	_pivot = Node3D.new()
	_pivot.name = "Pivot"
	add_child(_pivot)
	var model := _load_model()
	prepare_model(model, tuning, false)
	_pivot.add_child(model)
	_pivot.scale = Vector3.ONE * tuning.bat_visual_scale
	_shadow = BlobShadow.make("BatShadow")
	_shadow.top_level = true
	add_child(_shadow)
	auto = AutoHeight.new(tuning)
	contact_pos = HitSurface.point_at(0.25, TS.TOP_Y + 0.2)
	swipe_pos = contact_pos
	global_position = contact_pos
	roll_goal_deg = roll_for_x(contact_pos.x - body_x, tuning)
	roll_deg = roll_goal_deg
	_apply_basis()


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion or event is InputEventMouseButton:
		cursor = event.position


## Cursor (viewport px) scaled about the screen centre by the sensitivity setting.
func effective_cursor() -> Vector2:
	var vs := get_viewport().get_visible_rect().size
	var c := cursor
	if c.x < 0.0:
		c = vs * Vector2(0.6, 0.78)
	var mid := vs * 0.5
	return mid + (c - mid) * tuning.cursor_sensitivity


## True in the T014 auto height mode.
func is_auto() -> bool:
	return tuning.height_mode != "manual"


## The ball the auto height follows this frame: the sim and AutoHeight.context(session).
func set_ball(sim: BallSim, ctx: int) -> void:
	ball_sim = sim
	ball_ctx = ctx


## Cursor ray (origin, unit direction) from the play camera.
func cursor_ray() -> Array:
	var sp := effective_cursor()
	return [camera.project_ray_origin(sp), camera.project_ray_normal(sp)]


## Where the bat centre goes for the cursor now (no state change): manual mode, the cursor ray
## on the hitting surface (stepped in by shift), clamped to reach; auto mode, the cursor ray at
## the current auto height.
func cursor_to_surface(shift: float) -> Vector3:
	var r := cursor_ray()
	if is_auto():
		return auto.point(r[0], r[1])
	return HitSurface.from_ray(r[0], r[1], shift)


## Per frame: put the bat under the cursor and update the pose. swipe = session.current_swipe().
func update_pose(shift: float, swipe: Dictionary, dt: float) -> void:
	var r := cursor_ray()
	var p: Vector3
	if is_auto():
		p = auto.step(dt, r[0], r[1], ball_sim, ball_ctx)
		swipe_pos = HitSurface.brush_point(r[0], r[1])
	else:
		p = HitSurface.from_ray(r[0], r[1], shift)
		swipe_pos = p
	_pose_at(p, swipe, dt)


## As update_pose(), with the bat centre given (T012: headless matches drive the bat directly;
## the swipe then follows the bat centre).
func update_pose_at(p: Vector3, swipe: Dictionary, dt: float) -> void:
	swipe_pos = p
	_pose_at(p, swipe, dt)


func _pose_at(p: Vector3, swipe: Dictionary, dt: float) -> void:
	if not p.is_equal_approx(contact_pos):
		moved_frame = Engine.get_process_frames()
	contact_pos = p
	global_position = p
	var vel: Vector3 = swipe.get("vel", Vector3.ZERO)
	_swipe_vel = vel
	var sv := HitSurface.to_plane(vel)
	# Face tilt with the swipe (topspin closes, backspin opens) and a small yaw toward it.
	var tilt_goal := deg_to_rad(clampf(sv.y * TILT_PER_MS, TILT_MIN_DEG, TILT_MAX_DEG))
	var yaw_goal := -clampf(sv.x * 0.05, -0.3, 0.3)
	var k := 1.0 - exp(-dt / TILT_TAU) if dt > 0.0 else 1.0
	_tilt = lerpf(_tilt, tilt_goal, k)
	_yaw = lerpf(_yaw, yaw_goal, k)
	# Lunge: forward along a fast swipe and toward the net, back over ~0.2 s.
	var spd := vel.length()
	var lunge_goal := Vector3.ZERO
	var s := clampf((spd - tuning.block_speed) / maxf(0.01, tuning.swipe_full_speed - tuning.block_speed), 0.0, 1.0)
	if s > 0.0 and spd > 1e-3:
		var dir := (vel / spd * (1.0 - LUNGE_NET) + Vector3.FORWARD * LUNGE_NET).normalized()
		lunge_goal = dir * tuning.bat_lunge * s
	# T014: held while a ball is on its way to the bat (or the toss is falling), so the drawn
	# blade does not move over the ball at the contact frame; it starts the frame after contact.
	if hold_lunge_incoming and ball_ctx != AutoHeight.NONE:
		lunge_goal = Vector3.ZERO
	var tl := LUNGE_ATTACK if lunge_goal.length() > _lunge.length() else LUNGE_RELEASE
	_lunge = _lunge.lerp(lunge_goal, 1.0 - exp(-dt / tl)) if dt > 0.0 else lunge_goal
	# Follow-through after contact.
	var follow := Vector3.ZERO
	var follow_roll := 0.0
	if _follow_t >= 0.0:
		_follow_t += dt
		var e := follow_envelope(_follow_t)
		if _follow_t >= FOLLOW_END:
			_follow_t = -1.0
		follow = _follow_dir * tuning.bat_follow * e
		follow_roll = _follow_roll * e
	# Roll: continuous with x, critically damped spring.
	roll_goal_deg = roll_for_x(p.x - body_x, tuning) + follow_roll
	if dt > 0.0:
		var st := spring_step(roll_deg, roll_vel, roll_goal_deg, tuning.bat_roll_tau, dt)
		roll_deg = st.x
		roll_vel = st.y
	else:
		roll_deg = roll_goal_deg
		roll_vel = 0.0
	# Contact recess: the drawn bat goes back along the view ray behind the arriving ball.
	var rg := recess_goal(p)
	var rt := RECESS_ATTACK if rg > recess else RECESS_RELEASE
	recess = lerpf(recess, rg, 1.0 - exp(-dt / rt)) if dt > 0.0 else rg
	var view_dir := (p - eye()).normalized()
	visual_offset = arc_offset(p) * (1.0 - recess) + view_dir * tuning.bat_contact_recess * recess + _lunge + follow
	_apply_basis()
	BlobShadow.place(_shadow, p, 0.2 * tuning.bat_visual_scale, 0.45)


## 1 while a ball is about to reach the bat (within RECESS_T of its depth, or a falling toss
## within 0.35 m), else 0.
func recess_goal(p: Vector3) -> float:
	if ball_sim == null or ball_ctx == AutoHeight.NONE or tuning.bat_contact_recess <= 0.0:
		return 0.0
	var b := ball_sim.pos
	if ball_ctx == AutoHeight.TOSS:
		return 1.0 if ball_sim.vel.y < 0.0 and b.distance_to(p) < 0.35 else 0.0
	var gap := p.z - b.z
	var vz := maxf(ball_sim.vel.z, 0.5)
	return 1.0 if gap > -0.05 and gap < vz * RECESS_T else 0.0


## Contact (the session's "hit" for this bat): starts the follow-through along the swipe.
func on_contact(vel: Vector3 = Vector3.INF) -> void:
	if vel == Vector3.INF:
		vel = _swipe_vel
	var l := vel.length()
	if l < tuning.block_speed:
		return
	var s := clampf(l / tuning.swipe_full_speed, 0.3, 1.0)
	_follow_dir = (vel / l * (1.0 - LUNGE_NET) + Vector3.FORWARD * LUNGE_NET).normalized() * s
	var sx := HitSurface.to_plane(vel).x
	_follow_roll = FOLLOW_ROLL_DEG * clampf(sx / 3.0, -1.0, 1.0)
	_follow_t = 0.0


## Session events of this frame (main.gd): a player "hit" starts the follow-through.
func on_events(evs: Array) -> void:
	for e in evs:
		if e.get("type", "") == "hit" and int(e.get("id", 0)) == 0:
			on_contact()


## Snap the pose (no smoothing), e.g. after the cursor is recaptured.
func snap(shift: float) -> void:
	if is_auto():
		var r := cursor_ray()
		contact_pos = auto.step(0.0, r[0], r[1], ball_sim, ball_ctx)
		swipe_pos = HitSurface.brush_point(r[0], r[1])
	else:
		contact_pos = cursor_to_surface(shift)
		swipe_pos = contact_pos
	global_position = contact_pos
	roll_goal_deg = roll_for_x(contact_pos.x - body_x, tuning)
	roll_deg = roll_goal_deg
	roll_vel = 0.0
	_lunge = Vector3.ZERO
	_follow_t = -1.0
	recess = 0.0
	visual_offset = arc_offset(contact_pos)
	_apply_basis()


## Roll (deg) for a lateral offset x (m) from the body centre: 0 at 0, odd, monotonic, eased.
static func roll_for_x(x: float, t: Tuning) -> float:
	return t.bat_max_roll_deg * tanh(x / maxf(0.01, t.bat_roll_softness))


## One exact step of a critically damped spring toward `goal` that reaches 90 % of a step in
## `t90` seconds (omega = 3.89 / t90). Returns Vector2(value, velocity). Never overshoots a
## step from rest.
static func spring_step(x: float, v: float, goal: float, t90: float, dt: float) -> Vector2:
	var w := 3.8897 / maxf(1e-3, t90)
	var x0 := x - goal
	var c := v + w * x0
	var ex := exp(-w * dt)
	return Vector2(goal + (x0 + c * dt) * ex, (v - w * c * dt) * ex)


## Follow-through envelope 0..1..0 over FOLLOW_END seconds (eased out to the peak, back in).
static func follow_envelope(t: float) -> float:
	if t < 0.0 or t >= FOLLOW_END:
		return 0.0
	var up := sin(minf(t / FOLLOW_PEAK, 1.0) * PI * 0.5)
	var back := clampf((t - FOLLOW_PEAK) / (FOLLOW_END - FOLLOW_PEAK), 0.0, 1.0)
	return up * (1.0 - back * back * (3.0 - 2.0 * back))


## Camera eye position (the view axis and the arc follow the cursor ray from it).
func eye() -> Vector3:
	if camera and camera.is_inside_tree():
		return camera.global_position
	return DEFAULT_EYE


## Arc: out at the sides the drawn bat comes back toward the camera along the ray through the
## contact point (stays under the cursor), depth = arc_depth * R (1 - cos(x / R)).
func arc_offset(p: Vector3) -> Vector3:
	var r := maxf(0.2, tuning.bat_arc_radius)
	var a := clampf((p.x - body_x) / r, -PI * 0.5, PI * 0.5)
	var depth := tuning.bat_arc_depth * r * (1.0 - cos(a))
	return (eye() - p).normalized() * depth


## Red (hitting) face normal in world space, after the pose (tests: the camera sees the other
## face as long as dot(red_normal(), eye - bat) < 0).
func red_normal() -> Vector3:
	return (_pivot.global_transform.basis.z).normalized()


func _apply_basis() -> void:
	var close := deg_to_rad(BASE_CLOSE_DEG) + _tilt
	var lean := roll_deg / maxf(1.0, tuning.bat_max_roll_deg)
	# Hitting-face normal: toward the net, pitched down by `close`.
	var nf := Vector3(0.0, -sin(close), -cos(close))
	# Upright blade: tip up, the handle down and back toward the player.
	var y := (Vector3.UP - nf * Vector3.UP.dot(nf)).normalized()
	var z := nf
	# T014 handle tilt: pitch about the blade's width axis, tip away from the camera (toward
	# the net), handle toward it.
	var ht := deg_to_rad(tuning.bat_handle_tilt_deg)
	var y2 := y * cos(ht) + z * sin(ht)
	z = z * cos(ht) - y * sin(ht)
	y = y2
	var x := y.cross(z).normalized()
	var b := Basis(x, y, z)
	# Swipe yaw and the cross-court turn (in proportion to the roll, toward the centre line).
	# T014a: turned about the blade's own long axis, not world up: with the tip pitched toward
	# the net a turn about world up swung the tip sideways against the roll, so the on-screen
	# lean collapsed (51 deg of roll drew as 22 deg). About its own axis only the face turns.
	# While the contact recess is on (a ball arriving) the cross-court turn eases out, so the
	# blade's near rim does not come in front of the ball at the contact frame (T014 gate
	# contact_ball_visible: with the larger T014a roll the turned rim covered a wide ball).
	b = Basis(b.y.normalized(), _yaw + deg_to_rad(CROSS_YAW_DEG) * lean * (1.0 - recess)) * b
	# Roll about the view axis (camera -> drawn bat): the face keeps its angle to the camera, so
	# the visible face never changes; + leans the tip to the right on screen.
	var drawn := global_position + visual_offset
	var view := (drawn - eye()).normalized()
	b = Basis(view, deg_to_rad(roll_deg)) * b
	_pivot.position = visual_offset
	_pivot.basis = b.scaled(Vector3.ONE * tuning.bat_visual_scale)


## T014a visual-only model tweaks, applied at runtime to the loaded bat.glb (the file is not
## edited): the handle is shortened to Tuning.bat_handle_length of its length below the blade
## (Fury's handle is about half the blade on screen), and the rubber that faces the camera gets
## a material override: the player's black rubber (opponent = false) darker, matte and low in
## specular with a faint rim, so it reads black/charcoal under every venue's key light and its
## edge still shows on dark floors; the opponent's red rubber (opponent = true) a little
## brighter with a slight red emission, so it reads red from the far end in every venue.
static func prepare_model(model: Node, t: Tuning, opponent: bool) -> void:
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var m: Mesh = (mi as MeshInstance3D).mesh
		if not (m is ArrayMesh):
			continue
		if t.bat_handle_length < 0.999:
			m = shorten_handle(m as ArrayMesh, t.bat_handle_length)
			(mi as MeshInstance3D).mesh = m
		for i in m.get_surface_count():
			var mat := m.surface_get_material(i) as StandardMaterial3D
			if mat == null:
				continue
			if not opponent and mat.resource_name == "BatRubberBlack":
				(mi as MeshInstance3D).set_surface_override_material(i, black_rubber(mat, t))
			elif opponent and mat.resource_name == "BatRubberRed":
				(mi as MeshInstance3D).set_surface_override_material(i, red_rubber(mat, t))


## Roughness of the player's black rubber override (no roughness texture: the bat.glb one has
## glossy spots that caught the overhead key light and read grey, T014).
const BLACK_ROUGHNESS := 0.9
## Below this model-space y (m) the mesh is the handle (the blade's lowest point is -0.0695).
const HANDLE_TOP_Y := -0.0695


## A copy of the mesh with every vertex below HANDLE_TOP_Y pulled up toward it by factor k
## (normals corrected for the squash), so the handle is k times as long; the blade is untouched.
static func shorten_handle(src: ArrayMesh, k: float) -> ArrayMesh:
	var out := ArrayMesh.new()
	for i in src.get_surface_count():
		var arr := src.surface_get_arrays(i)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var nrm = arr[Mesh.ARRAY_NORMAL]
		var has_n: bool = nrm is PackedVector3Array and nrm.size() == v.size()
		for j in v.size():
			var p := v[j]
			if p.y < HANDLE_TOP_Y:
				v[j] = Vector3(p.x, HANDLE_TOP_Y + (p.y - HANDLE_TOP_Y) * k, p.z)
				if has_n:
					var n: Vector3 = nrm[j]
					nrm[j] = Vector3(n.x, n.y / k, n.z).normalized()
		arr[Mesh.ARRAY_VERTEX] = v
		if has_n:
			arr[Mesh.ARRAY_NORMAL] = nrm
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		out.surface_set_material(i, src.surface_get_material(i))
		out.surface_set_name(i, src.surface_get_name(i))
	return out


## Player's black rubber override (see prepare_model): tinted down, matte, low specular, rim.
static func black_rubber(src: StandardMaterial3D, t: Tuning) -> StandardMaterial3D:
	var m := src.duplicate() as StandardMaterial3D
	m.resource_name = "BatRubberBlackPlayer"
	m.albedo_color = Color(t.bat_black_tint, t.bat_black_tint, t.bat_black_tint * 1.08)
	m.roughness = BLACK_ROUGHNESS
	m.roughness_texture = null
	m.metallic_specular = t.bat_black_specular
	m.rim_enabled = t.bat_black_rim > 0.0
	m.rim = t.bat_black_rim
	m.rim_tint = 0.3
	return m


## Opponent's red rubber override (see prepare_model): slightly brighter, slight red emission.
static func red_rubber(src: StandardMaterial3D, t: Tuning) -> StandardMaterial3D:
	var m := src.duplicate() as StandardMaterial3D
	m.resource_name = "BatRubberRedOpponent"
	m.emission_enabled = t.bat_red_emission > 0.0
	m.emission = Color("e0263a")
	m.emission_energy_multiplier = t.bat_red_emission
	m.metallic_specular = 0.3
	return m


func _load_model() -> Node3D:
	var abs_path := ProjectSettings.globalize_path(BAT_GLB)
	if FileAccess.file_exists(BAT_GLB) or FileAccess.file_exists(abs_path):
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		if doc.append_from_file(abs_path, st) == OK:
			var n := doc.generate_scene(st)
			if n is Node3D:
				model_source = "glb file (runtime GLTFDocument)"
				return n
	if ResourceLoader.exists(BAT_GLB):
		var ps = load(BAT_GLB)
		if ps is PackedScene:
			model_source = "imported resource"
			return ps.instantiate()
	model_source = "placeholder"
	return _placeholder()


## Red/black disc on a wood handle, same proportions as the T002 bat (blade 15 cm).
static func _placeholder() -> Node3D:
	var root := Node3D.new()
	root.name = "BatPlaceholder"
	for face in [[0.003, Color("e0263a")], [-0.003, Color("15161c")]]:
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.075
		cm.bottom_radius = 0.075
		cm.height = 0.005
		mi.mesh = cm
		var m := StandardMaterial3D.new()
		m.albedo_color = face[1]
		m.roughness = 0.6
		mi.material_override = m
		mi.rotation = Vector3(deg_to_rad(90.0), 0, 0)
		mi.position = Vector3(0, 0.005, face[0])
		root.add_child(mi)
	var h := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.028, 0.1, 0.022)
	h.mesh = bm
	var hm := StandardMaterial3D.new()
	hm.albedo_color = Color("c08a52")
	h.material_override = hm
	h.position = Vector3(0, -0.12, 0)
	root.add_child(h)
	return root
