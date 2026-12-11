extends RefCounted
## T006: merges many simple shapes (boxes, quads, cylinders) into ONE ArrayMesh surface with
## vertex colours, so a whole set of venue pieces sharing a material costs one draw call.
## UVs are metric per face (u along the face's horizontal axis, v up), so tiled textures and
## procedural shaders (windows, wood) line up in metres. quad() can instead take an atlas rect.
##   var b := MeshBatch.new()
##   b.box(Vector3(0, 0.4, -7), Vector3(9.6, 0.8, 0.1), Color.RED)
##   add_child(b.commit("Barriers", material))

var _st := SurfaceTool.new()
var _count := 0
var _has_tangent_uv := true


func _init() -> void:
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)


func is_empty() -> bool:
	return _count == 0


func _vert(p: Vector3, n: Vector3, uv: Vector2, c: Color) -> void:
	_st.set_color(c)
	_st.set_normal(n)
	_st.set_uv(uv)
	_st.add_vertex(p)


## Quad from its four corners (counter-clockwise seen from the front), with UVs per corner.
func quad4(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color,
		uva := Vector2(0, 1), uvb := Vector2(1, 1), uvc := Vector2(1, 0), uvd := Vector2(0, 0)) -> void:
	var n := (b - a).cross(d - a).normalized()
	# Godot front faces are clockwise; emit a, c, b / a, d, c for CCW input seen from the front.
	_vert(a, n, uva, col); _vert(c, n, uvc, col); _vert(b, n, uvb, col)
	_vert(a, n, uva, col); _vert(d, n, uvd, col); _vert(c, n, uvc, col)
	_count += 1


## Flat quad centred at `center`, spanning +-right and +-up (half extents as vectors). The
## front is right x up. uv_rect is in texture space (atlas); by default UVs are metric.
func quad(center: Vector3, right: Vector3, up: Vector3, col: Color, uv_rect := Rect2()) -> void:
	var a := center - right - up
	var b := center + right - up
	var c := center + right + up
	var d := center - right + up
	if uv_rect.size == Vector2.ZERO:
		var w := right.length() * 2.0
		var h := up.length() * 2.0
		quad4(a, b, c, d, col, Vector2(0, h), Vector2(w, h), Vector2(w, 0), Vector2(0, 0))
	else:
		var p := uv_rect.position
		var s := uv_rect.size
		quad4(a, b, c, d, col, Vector2(p.x, p.y + s.y), p + s, Vector2(p.x + s.x, p.y), p)


## Box centred at `center` with `size`, rotated by `basis`. faces bit mask:
## 1 +X, 2 -X, 4 +Y, 8 -Y, 16 +Z, 32 -Z.
func box(center: Vector3, size: Vector3, col: Color, basis := Basis(), faces := 63) -> void:
	var h := size * 0.5
	var ax := basis.x * h.x
	var ay := basis.y * h.y
	var az := basis.z * h.z
	if faces & 16: quad(center + az, ax, ay, col)
	if faces & 32: quad(center - az, -ax, ay, col)
	if faces & 1: quad(center + ax, -az, ay, col)
	if faces & 2: quad(center - ax, az, ay, col)
	if faces & 4: quad(center + ay, ax, -az, col)
	if faces & 8: quad(center - ay, ax, az, col)


## Cylinder (or cone/frustum) between points a and b. caps: 1 bottom, 2 top.
func cylinder(a: Vector3, b: Vector3, r_a: float, r_b: float, sides: int, col: Color, caps := 3) -> void:
	var axis := b - a
	var len := axis.length()
	var t := axis / len
	var ref := Vector3.UP if absf(t.y) < 0.95 else Vector3.RIGHT
	var u := t.cross(ref).normalized()
	var v := t.cross(u).normalized()
	var circ := TAU * maxf(r_a, r_b)
	for i in sides:
		var a0 := TAU * i / sides
		var a1 := TAU * (i + 1) / sides
		var d0 := u * cos(a0) + v * sin(a0)
		var d1 := u * cos(a1) + v * sin(a1)
		var p0 := a + d0 * r_a
		var p1 := a + d1 * r_a
		var p2 := b + d1 * r_b
		var p3 := b + d0 * r_b
		var u0 := circ * i / sides
		var u1 := circ * (i + 1) / sides
		# outward normals per vertex (smooth sides)
		var slope := (r_a - r_b) / len
		var n0 := (d0 + t * slope).normalized()
		var n1 := (d1 + t * slope).normalized()
		_vert(p0, n0, Vector2(u0, len), col); _vert(p2, n1, Vector2(u1, 0), col); _vert(p1, n1, Vector2(u1, len), col)
		_vert(p0, n0, Vector2(u0, len), col); _vert(p3, n0, Vector2(u0, 0), col); _vert(p2, n1, Vector2(u1, 0), col)
		if caps & 1 and r_a > 0.0:
			_vert(a, -t, Vector2.ZERO, col); _vert(p0, -t, Vector2.ZERO, col); _vert(p1, -t, Vector2.ZERO, col)
		if caps & 2 and r_b > 0.0:
			_vert(b, t, Vector2.ZERO, col); _vert(p2, t, Vector2.ZERO, col); _vert(p3, t, Vector2.ZERO, col)
	_count += 1


## Builds the mesh. Returns a MeshInstance3D (not added to the tree) or null if empty.
func commit(name: String, material: Material, shadows := false) -> MeshInstance3D:
	if _count == 0:
		return null
	_st.generate_tangents()
	var mesh := _st.commit()
	mesh.surface_set_material(0, material)
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi
