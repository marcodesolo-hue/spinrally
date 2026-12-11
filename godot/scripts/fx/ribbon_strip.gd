extends RefCounted
## Shared geometry for the bat ribbon and the ball trail (T008): a fixed-capacity ring buffer of
## timed samples and a camera-facing, tapered triangle strip through them, smoothed with a
## uniform Catmull-Rom spline. Written into one ImmediateMesh surface (one draw call).
## Preload it: const RibbonStrip := preload("res://scripts/fx/ribbon_strip.gd")

var capacity := 32
var pos := PackedVector3Array()
var time := PackedFloat32Array()
var count := 0
var _head := -1 ## index of the newest sample

## Scratch spine (reused every frame: no per-frame array growth past its first size).
var _spine := PackedVector3Array()
var _spine_u := PackedFloat32Array()


func _init(p_capacity: int = 32) -> void:
	capacity = p_capacity
	pos.resize(capacity)
	time.resize(capacity)


func clear() -> void:
	count = 0
	_head = -1


func push(p: Vector3, t: float) -> void:
	_head = (_head + 1) % capacity
	pos[_head] = p
	time[_head] = t
	count = mini(count + 1, capacity)


## Drops samples older than max_age (seconds before `now`).
func prune(now: float, max_age: float) -> void:
	while count > 0 and now - time[_index(count - 1)] > max_age:
		count -= 1


## T010: keeps at most max_len metres of path (newest first); the cut sample is moved onto the
## path at exactly that length so the tail does not pop as samples drop.
func prune_length(max_len: float) -> void:
	var acc := 0.0
	for i in range(1, count):
		var a := get_pos(i - 1)
		var b := get_pos(i)
		var seg := a.distance_to(b)
		if acc + seg > max_len:
			pos[_index(i)] = a.lerp(b, (max_len - acc) / maxf(seg, 1e-6))
			count = i + 1
			return
		acc += seg


## i = 0 is the newest sample, count - 1 the oldest.
func get_pos(i: int) -> Vector3:
	return pos[_index(i)]


func get_time(i: int) -> float:
	return time[_index(i)]


func _index(i: int) -> int:
	return (_head - i + capacity * 4) % capacity


## Builds the smoothed spine (newest first) into the scratch arrays; returns its length.
## `skip_head` cuts that arc length (m) off the newest end (the ball trail's gap to the ball).
func build_spine(subdiv: int, skip_head: float = 0.0) -> int:
	var n := 0
	var needed := maxi(0, (count - 1) * subdiv + 1)
	if _spine.size() < needed:
		_spine.resize(needed)
		_spine_u.resize(needed)
	if count < 2:
		return 0
	for i in count - 1:
		var p0 := get_pos(maxi(i - 1, 0))
		var p1 := get_pos(i)
		var p2 := get_pos(i + 1)
		var p3 := get_pos(mini(i + 2, count - 1))
		for s in subdiv:
			var t := float(s) / subdiv
			_spine[n] = catmull_rom(p0, p1, p2, p3, t)
			n += 1
	_spine[n] = get_pos(count - 1)
	n += 1
	if skip_head > 0.0:
		n = _cut_head(n, skip_head)
	# u: 1 at the head (newest), 0 at the tail, by arc length.
	var total := 0.0
	for i in range(1, n):
		total += _spine[i].distance_to(_spine[i - 1])
	var acc := 0.0
	_spine_u[0] = 1.0
	for i in range(1, n):
		acc += _spine[i].distance_to(_spine[i - 1])
		_spine_u[i] = 1.0 - (acc / total if total > 1e-6 else 1.0)
	return n


## Removes `length` of arc from the newest end of the spine in place; returns the new length.
func _cut_head(n: int, length: float) -> int:
	var acc := 0.0
	for i in range(1, n):
		var seg := _spine[i].distance_to(_spine[i - 1])
		if acc + seg >= length:
			var k := (length - acc) / maxf(seg, 1e-6)
			var start := _spine[i - 1].lerp(_spine[i], k)
			# shift spine[i..n) down to 1.., put the cut point first
			var m := n - i + 1
			for j in range(m - 1):
				_spine[1 + j] = _spine[i + j]
			_spine[0] = start
			return m
		acc += seg
	return 0


static func catmull_rom(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
			+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)


## T010: compresses the spine's offsets from its head along `axis` (unit) by factor k (1 = as
## sampled), in place, for the first n points.
func squash(n: int, axis: Vector3, k: float) -> void:
	if n < 2:
		return
	var head := _spine[0]
	for i in range(1, n):
		var d := _spine[i] - head
		_spine[i] = head + d - axis * (d.dot(axis) * (1.0 - k))


func spine_point(i: int) -> Vector3:
	return _spine[i]


func spine_u(i: int) -> float:
	return _spine_u[i]


## Writes the strip of a spine of length n into `mesh` (cleared first). Width and alpha follow
## u (1 at the head) as width * u^width_pow and alpha * u^alpha_pow; UV = (u, 0|1) so the
## shader can draw a hot core across the strip. Returns the vertex count written.
func write_mesh(mesh: ImmediateMesh, material: Material, n: int, eye: Vector3, width: float,
		width_pow: float, color: Color, alpha_pow: float) -> int:
	mesh.clear_surfaces()
	if n < 2:
		return 0
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, material)
	var verts := 0
	for i in n:
		var p := _spine[i]
		var tangent: Vector3
		if i == 0:
			tangent = _spine[0] - _spine[1]
		elif i == n - 1:
			tangent = _spine[i - 1] - _spine[i]
		else:
			tangent = _spine[i - 1] - _spine[i + 1]
		var to_eye := eye - p
		var side := tangent.cross(to_eye)
		if side.length_squared() < 1e-12:
			side = Vector3.UP.cross(to_eye)
		side = side.normalized()
		var u := _spine_u[i]
		var w := width * pow(u, width_pow) * 0.5
		var c := Color(color.r, color.g, color.b, color.a * pow(u, alpha_pow))
		mesh.surface_set_color(c)
		mesh.surface_set_uv(Vector2(u, 0.0))
		mesh.surface_add_vertex(p + side * w)
		mesh.surface_set_color(c)
		mesh.surface_set_uv(Vector2(u, 1.0))
		mesh.surface_add_vertex(p - side * w)
		verts += 2
	mesh.surface_end()
	return verts
