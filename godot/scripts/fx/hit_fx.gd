extends MultiMeshInstance3D
## Hit effects (T008): contact flash ring + spark burst scaled by impact speed, "big shot"
## variant (smash >= BIG_SPEED or a "Perfect" centred hit) with a shockwave ring and a screen
## shake request, table-bounce puff, net-hit puff + wobble hook.
##
## Pooled, fixed-size particle system: every spark, ring and puff is one instance of a unit quad
## in ONE MultiMesh (assets/fx/fx_quads.gdshader), simulated on the CPU like CPUParticles3D but
## shared by all hits, so all hit FX together cost one draw call however many hits overlap.
## Each kind has a fixed-capacity pool; when a pool is full the oldest particle is reused
## (`stolen` counts that). Spawning writes into preallocated packed arrays: no allocation per
## hit. (A CPUParticles3D/GPUParticles3D node per effect would add one draw call per overlapping
## effect; at the brief's 20 hits/s that alone would exceed the 8-draw-call budget.)
##
## Readability (ART_BIBLE 7.3): the flash ring has an open centre wider than the ball, and
## sparks are steered away from the ball's outgoing direction, so nothing covers its path.
##
## API
##   hit(pos, speed, out_dir = ZERO, side = 0, perfect = false)
##   bounce(pos, speed)                 table-bounce puff (pos = ball centre at contact)
##   net_hit(pos, speed)                small puff + net_wobble signal
##   signal shake_requested(strength 0..1, duration s)   the camera applies it (T012)
##   signal net_wobble(pos, strength 0..1)               the net mesh wobbles (T012)
##   fx_enabled = false                 nothing spawns, everything is cleared
##   time_scale                         FX clock multiplier (e.g. follow the slow-mo factor)
##   tick(dt)                           advance (from _process unless `autoplay` is false)
##
## Preload it: const HitFx := preload("res://scripts/fx/hit_fx.gd")

signal shake_requested(strength: float, duration: float)
signal net_wobble(pos: Vector3, strength: float)

const UiPalette := preload("res://scripts/ui/ui_palette.gd")
const TS := preload("res://scripts/sim/table_spec.gd")
const SHADER := preload("res://assets/fx/fx_quads.gdshader")

## Impact speed (m/s) at or above which a hit is a "big shot" (brief: smash > ~16 m/s).
const BIG_SPEED := 16.0
const SPARK_CAP := 160
const RING_CAP := 32
const PUFF_CAP := 64
const STRIDE := 20 ## floats per instance: 12 transform + 4 colour + 4 custom

enum Orient { CAMERA, FLAT, STREAK }
enum Kind { SPARK = 0, RING = 1, DISC = 2 }

@export var fx_enabled := true:
	set(v):
		fx_enabled = v
		if not v:
			clear()
@export var autoplay := true
var time_scale := 1.0
## T012 quality setting: multiplier on spark counts (Low 0.5, Medium 1.0, High 1.0).
var density := 1.0
var rng := RandomNumberGenerator.new()

var sparks: Pool
var rings: Pool
var puffs: Pool
var visible_instances := 0
var hits_total := 0
var big_total := 0

var _buf := PackedFloat32Array()
var _mm: MultiMesh


class Pool:
	var cap := 0
	var kind := 0
	var pos := PackedVector3Array()
	var vel := PackedVector3Array()
	var age := PackedFloat32Array()
	var life := PackedFloat32Array()
	var size0 := PackedFloat32Array()
	var size1 := PackedFloat32Array()
	var thick := PackedFloat32Array()
	var grav := PackedFloat32Array()
	var drag := PackedFloat32Array()
	var core := PackedFloat32Array()
	var orient := PackedByteArray()
	var color := PackedColorArray()
	var cursor := 0
	var spawned := 0
	var stolen := 0

	func _init(p_cap: int, p_kind: int) -> void:
		cap = p_cap
		kind = p_kind
		# (Packed arrays are values: resize each member directly, not through a loop copy.)
		pos.resize(cap)
		vel.resize(cap)
		age.resize(cap)
		life.resize(cap)
		size0.resize(cap)
		size1.resize(cap)
		thick.resize(cap)
		grav.resize(cap)
		drag.resize(cap)
		core.resize(cap)
		orient.resize(cap)
		color.resize(cap)
		for i in cap:
			age[i] = 1.0
			life[i] = 0.0 # dead: age >= life

	func alive(i: int) -> bool:
		return age[i] < life[i]

	func alive_count() -> int:
		var n := 0
		for i in cap:
			if age[i] < life[i]:
				n += 1
		return n

	## Reuses the next slot round-robin (all particles of a pool live about as long, so the
	## next slot is the oldest). Returns the slot.
	func spawn(p: Vector3, v: Vector3, p_life: float, s0: float, s1: float, c: Color,
			p_orient: int, p_thick := 0.3, p_grav := 0.0, p_drag := 0.0, p_core := 0.5) -> int:
		var i := cursor
		cursor = (cursor + 1) % cap
		if age[i] < life[i]:
			stolen += 1
		spawned += 1
		pos[i] = p
		vel[i] = v
		age[i] = 0.0
		life[i] = p_life
		size0[i] = s0
		size1[i] = s1
		color[i] = c
		orient[i] = p_orient
		thick[i] = p_thick
		grav[i] = p_grav
		drag[i] = p_drag
		core[i] = p_core
		return i

	func step(dt: float) -> void:
		for i in cap:
			if age[i] >= life[i]:
				continue
			age[i] += dt
			if grav[i] != 0.0 or drag[i] != 0.0:
				var v := vel[i]
				v.y += grav[i] * dt
				v *= maxf(0.0, 1.0 - drag[i] * dt)
				vel[i] = v
			pos[i] += vel[i] * dt

	func kill_all() -> void:
		for i in cap:
			age[i] = 1.0
			life[i] = 0.0


func _init() -> void:
	name = "HitFx"
	rng.seed = 8008
	sparks = Pool.new(SPARK_CAP, Kind.SPARK)
	rings = Pool.new(RING_CAP, Kind.RING)
	puffs = Pool.new(PUFF_CAP, Kind.DISC)
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_colors = true
	_mm.use_custom_data = true
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	q.material = mat
	_mm.mesh = q
	_mm.instance_count = SPARK_CAP + RING_CAP + PUFF_CAP
	_mm.visible_instance_count = 0
	_buf.resize(_mm.instance_count * STRIDE)
	multimesh = _mm
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	top_level = true
	custom_aabb = AABB(Vector3(-5, -1, -6), Vector3(10, 5, 12))


func _ready() -> void:
	global_transform = Transform3D.IDENTITY


func _process(delta: float) -> void:
	if autoplay:
		tick(delta)


func clear() -> void:
	for p in [sparks, rings, puffs]:
		p.kill_all()
	visible_instances = 0
	if _mm:
		_mm.visible_instance_count = 0


## Capacity of all pools together (the MultiMesh never grows past it).
func capacity() -> int:
	return _mm.instance_count


func alive_total() -> int:
	return sparks.alive_count() + rings.alive_count() + puffs.alive_count()


# ---------------------------------------------------------------- spawning

## Bat-ball contact. speed = ball speed after the hit (m/s); out_dir = its direction; side 0 =
## player (coral), 1 = opponent (cyan); perfect = centred "Perfect" hit (gold).
func hit(pos: Vector3, speed: float, out_dir: Vector3 = Vector3.ZERO, side: int = 0,
		perfect: bool = false) -> void:
	if not fx_enabled:
		return
	hits_total += 1
	var k := clampf((speed - 3.0) / 15.0, 0.0, 1.0)
	var big := perfect or speed >= BIG_SPEED
	var tint: Color = UiPalette.GOLD if perfect else UiPalette.side_color(side)
	var d := out_dir.normalized() if out_dir.length_squared() > 1e-6 else Vector3.ZERO
	# Contact flash: open ring, starts just wider than the ball.
	rings.spawn(pos, Vector3.ZERO, lerpf(0.12, 0.16, k), 0.035, lerpf(0.1, 0.15, k),
			Color(tint.r, tint.g, tint.b, 1.0), Orient.CAMERA, 0.4, 0.0, 0.0, 0.35)
	# Spark burst.
	var n := int(round((lerpf(5.0, 10.0, k) + (6.0 if big else 0.0)) * density))
	for i in n:
		var u := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.6, 1), rng.randf_range(-1, 1))
		if u.length_squared() < 1e-4:
			u = Vector3.UP
		u = u.normalized()
		if d != Vector3.ZERO:
			var along := u.dot(d)
			if along > -0.15:
				u = (u - d * (along + 0.35)).normalized() # steer away from the ball's path
		var sp := rng.randf_range(1.4, 2.4 + 3.0 * k) * (1.3 if big else 1.0)
		var c := tint.lightened(rng.randf_range(0.0, 0.3))
		sparks.spawn(pos + u * 0.03, u * sp, rng.randf_range(0.16, 0.28 + 0.1 * k),
				lerpf(0.010, 0.014, k), 0.006, Color(c.r, c.g, c.b, 1.0), Orient.STREAK,
				0.0, -7.0, 3.5, 0.45)
	if big:
		big_total += 1
		# Shockwave: one thin ring in the hitter's colour, plus a faint white echo inside it.
		rings.spawn(pos, Vector3.ZERO, 0.18, 0.06, 0.24,
				Color(tint.r, tint.g, tint.b, 0.85), Orient.CAMERA, 0.12, 0.0, 0.0, 0.2)
		rings.spawn(pos, Vector3.ZERO, 0.14, 0.05, 0.16,
				Color(1, 1, 1, 0.35), Orient.CAMERA, 0.08, 0.0, 0.0, 0.6)
		shake_requested.emit(clampf(0.5 + (speed - BIG_SPEED) / 12.0, 0.4, 1.0)
				if not perfect else 0.6, 0.18)


## Ball bounced on the table. pos = ball centre at contact, speed = its speed (m/s).
func bounce(pos: Vector3, speed: float) -> void:
	if not fx_enabled:
		return
	var k := clampf((speed - 2.0) / 14.0, 0.0, 1.0)
	var ground := Vector3(pos.x, pos.y - TS.BALL_R + 0.003, pos.z)
	rings.spawn(ground, Vector3.ZERO, lerpf(0.2, 0.3, k), 0.025, lerpf(0.08, 0.15, k),
			Color(1, 1, 1, lerpf(0.55, 0.85, k)), Orient.FLAT, 0.35, 0.0, 0.0, 0.6)
	var n := int(round(lerpf(3.0, 6.0, k)))
	for i in n:
		var a := rng.randf() * TAU
		var r := rng.randf_range(0.01, 0.03)
		var off := Vector3(cos(a) * r, 0.006, sin(a) * r)
		var v := Vector3(cos(a), 0.0, sin(a)) * rng.randf_range(0.15, 0.35 + 0.4 * k) + Vector3.UP * rng.randf_range(0.1, 0.25)
		puffs.spawn(ground + off, v, rng.randf_range(0.25, 0.38), 0.012, lerpf(0.035, 0.055, k),
				Color(1, 1, 1, lerpf(0.22, 0.35, k)), Orient.CAMERA, 0.0, 0.0, 2.5, 0.2)


## Ball touched the net. Emits net_wobble so the net mesh (T012) can shake.
func net_hit(pos: Vector3, speed: float) -> void:
	if not fx_enabled:
		return
	var k := clampf(speed / 12.0, 0.0, 1.0)
	rings.spawn(pos, Vector3.ZERO, 0.18, 0.03, lerpf(0.08, 0.13, k),
			Color(1, 1, 1, 0.6), Orient.CAMERA, 0.3, 0.0, 0.0, 0.5)
	for i in 4:
		var v := Vector3(rng.randf_range(-0.4, 0.4), rng.randf_range(0.0, 0.3), rng.randf_range(-0.2, 0.2))
		puffs.spawn(pos, v, rng.randf_range(0.2, 0.3), 0.012, 0.04,
				Color(1, 1, 1, 0.25), Orient.CAMERA, 0.0, 0.0, 3.0, 0.2)
	net_wobble.emit(pos, maxf(0.2, k))


# ---------------------------------------------------------------- simulation + render

func tick(dt: float) -> void:
	var h := dt * time_scale
	sparks.step(h)
	rings.step(h)
	puffs.step(h)
	_write()


func _write() -> void:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var eye := cam.global_position if cam != null else Vector3(0, 2.1, 4.0)
	var cam_x := cam.global_transform.basis.x if cam != null else Vector3.RIGHT
	var cam_y := cam.global_transform.basis.y if cam != null else Vector3.UP
	var cam_z := cam.global_transform.basis.z if cam != null else Vector3.BACK
	var k := 0
	for p: Pool in [sparks, rings, puffs]:
		for i in p.cap:
			if p.age[i] >= p.life[i]:
				continue
			var t := p.age[i] / p.life[i]
			var e := 1.0 - (1.0 - t) * (1.0 - t) # ease-out growth
			var s := lerpf(p.size0[i], p.size1[i], e)
			var fade := (1.0 - t) * (1.0 - t) if p.kind != Kind.RING else (1.0 - t)
			var bx: Vector3
			var by: Vector3
			var bz: Vector3
			var o := p.pos[i]
			match p.orient[i]:
				Orient.STREAK:
					var v := p.vel[i]
					var sp := v.length()
					var dir := v / sp if sp > 1e-4 else Vector3.UP
					var to_eye := (eye - o).normalized()
					var side := dir.cross(to_eye)
					side = side.normalized() if side.length_squared() > 1e-8 else cam_y
					var length := clampf(sp * 0.035, s * 2.0, 0.09)
					bx = dir * length
					by = side * s
					bz = to_eye
					o = o - dir * length * 0.5
				Orient.FLAT:
					bx = Vector3(2.0 * s, 0, 0)
					by = Vector3(0, 0, 2.0 * s)
					bz = Vector3.UP
				_:
					bx = cam_x * (2.0 * s)
					by = cam_y * (2.0 * s)
					bz = cam_z
			var c := p.color[i]
			var j := k * STRIDE
			_buf[j + 0] = bx.x
			_buf[j + 1] = by.x
			_buf[j + 2] = bz.x
			_buf[j + 3] = o.x
			_buf[j + 4] = bx.y
			_buf[j + 5] = by.y
			_buf[j + 6] = bz.y
			_buf[j + 7] = o.y
			_buf[j + 8] = bx.z
			_buf[j + 9] = by.z
			_buf[j + 10] = bz.z
			_buf[j + 11] = o.z
			_buf[j + 12] = c.r
			_buf[j + 13] = c.g
			_buf[j + 14] = c.b
			_buf[j + 15] = c.a * fade
			_buf[j + 16] = float(p.kind)
			_buf[j + 17] = p.thick[i]
			_buf[j + 18] = p.core[i]
			_buf[j + 19] = 0.0
			k += 1
	visible_instances = k
	if k > 0:
		_mm.buffer = _buf
	_mm.visible_instance_count = k
	visible = k > 0
