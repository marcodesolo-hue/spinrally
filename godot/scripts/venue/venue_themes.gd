extends RefCounted
## T006: per-venue set dressing (ART_BIBLE section 2). Each build_<theme>(b) receives the
## venue_builder.gd instance `b` and adds pieces through its helper API: b.batch() for merged
## static geometry, b.props() for MultiMesh props, b.crowd_row() for spectators, b.spot() /
## b.omni() / b.light_cone() for lighting. Everything here is decoration: the court, table,
## barriers, floor and key light are already built.
##
## Composition note (play camera, eye y 2.05 looking down ~23 deg): the top ~25 % of the frame
## shows the far barrier and whatever stands up to ~2 m behind it, the sides show the floor and
## the far half of the side barriers. Items taller than ~2 m only show in other cameras and in
## the floor reflections, so each theme puts its most characteristic low items (crowd heads,
## cabinets, parapet lights, fireplace, railing) right behind the far barrier.

const MeshBatch := preload("res://scripts/venue/mesh_batch.gd")
const SH_SKYLINE := preload("res://assets/venues/shaders/skyline.gdshader")
const SH_WATER := preload("res://assets/venues/shaders/water.gdshader")

const BX := 4.8
const BZ := 7.2
## Banner atlas rows, same table as venue_builder.gd / tools/blender/venue_banners.py.
const ROW_NAME := Rect2(0.0, 0.0, 1.0, 0.25)
const ROW_BRAND := Rect2(0.0, 0.25, 1.0, 0.25)
const ROW_TAG := Rect2(0.0, 0.5, 1.0, 0.25)
const ROW_RIBBON := Rect2(0.0, 0.875, 1.0, 0.125)


# ================================================================== shared pieces

## Tiered stand. `front` = centre of the stand's front edge on the floor, `out` = unit vector
## away from the court, `length` along the stand. rows_low standing rows on shallow steps,
## then rows_high seated rows. Returns the height of the top row.
func stand(b, front: Vector3, out: Vector3, length: float, rows_low: int, rows_high: int,
		riser_col: Color, seat_col: Color, density := 1.0, ribbon := false, wall_h := 1.0,
		back_wall := true) -> float:
	var along := Vector3.UP.cross(out).normalized()
	var basis := Basis(along, Vector3.UP, out)
	var risers = b.batch("StandRisers", b.std_material(0.85))
	var seats = b.batch("StandSeats", b.std_material(0.5))
	var dist := 0.0
	var h := 0.0
	var target := Vector3(0, 1.0, 0)
	for r in rows_low:
		h = 0.18 * r
		var c: Vector3 = front + out * (dist + 0.4)
		if h > 0.0:
			risers.box(c + Vector3(0, h * 0.5, 0), Vector3(length, h, 0.8), riser_col, basis)
		b.crowd_row(c - along * length * 0.5 + Vector3(0, h, 0), c + along * length * 0.5 + Vector3(0, h, 0),
				0.6, density, false, target)
		dist += 0.8
	if rows_high <= 0:
		return h
	# front wall of the raised section, with the LED ribbon facing the court
	var wc: Vector3 = front + out * (dist + 0.1)
	risers.box(wc + Vector3(0, wall_h * 0.5, 0), Vector3(length, wall_h, 0.2), riser_col, basis)
	if ribbon:
		var faces = b.batch("StandRibbons", b.banner_material)
		var rh := minf(0.26, wall_h * 0.5)
		var ribbon_len := rh * 16.0
		var n := maxi(1, int(round(length / ribbon_len)))
		var seg := length / n
		for i in n:
			var cc: Vector3 = wc - out * 0.102 + along * (-length * 0.5 + seg * (i + 0.5)) + Vector3(0, wall_h - rh * 0.5 - 0.06, 0)
			faces.quad(cc, -along * seg * 0.5, Vector3.UP * rh * 0.5, Color.WHITE, ROW_RIBBON)
	dist += 0.2
	for r in rows_high:
		h = wall_h + 0.46 * r
		var c: Vector3 = front + out * (dist + 0.425)
		risers.box(c + Vector3(0, h * 0.5, 0), Vector3(length, h, 0.85), riser_col, basis)
		# seat strip (venue colour) behind the spectators
		seats.box(c + out * 0.28 + Vector3(0, h + 0.22, 0), Vector3(length, 0.44, 0.08), seat_col, basis)
		b.crowd_row(c - along * length * 0.5 + Vector3(0, h, 0), c + along * length * 0.5 + Vector3(0, h, 0),
				0.58, density, true, target)
		dist += 0.85
	# back wall
	var top := wall_h + 0.46 * rows_high
	if not back_wall:
		# open bleacher: just a rail at the back
		seats.box(front + out * (dist + 0.05) + Vector3(0, top + 0.9, 0), Vector3(length, 0.06, 0.06), seat_col, basis)
		return top
	risers.box(front + out * (dist + 0.15) + Vector3(0, (top + 2.0) * 0.5, 0), Vector3(length, top + 2.0, 0.3), riser_col, basis)
	return top


## Catenary string of bulbs from a to b, sagging by `sag`, bulbs every `step` m.
func bulb_string(b, a: Vector3, c: Vector3, sag: float, step: float, cols: Array, xfs: Array, customs: Array) -> void:
	var n := maxi(2, int(a.distance_to(c) / step))
	var wire = b.batch("Wires", b.std_material(0.6, 0.3))
	var prev := a
	for i in range(1, n + 1):
		var t := float(i) / n
		var p := a.lerp(c, t) - Vector3(0, sag * 4.0 * t * (1.0 - t), 0)
		wire.cylinder(prev, p, 0.008, 0.008, 3, Color("15151c"), 0)
		prev = p
		if i < n:
			xfs.append(Transform3D(Basis(), p - Vector3(0, 0.05, 0)))
			var col: Color = cols[i % cols.size()]
			customs.append(Color(col.r, col.g, col.b, 0.5))


## Bulbs as one MultiMesh (sphere, emissive, per-instance colour through prop_parts part 0).
func bulbs_commit(b, xfs: Array, customs: Array, energy := 3.0, radius := 0.045) -> void:
	if xfs.is_empty():
		return
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = 8
	sm.rings = 4
	# SphereMesh UVs run 0..1 in U, so part index 0 everywhere: tint part 0 and make it glow.
	var mat = b.prop_material([Color.WHITE, Color.WHITE], [energy, energy], [0.4, 0.4], [0.0, 0.0], 0, 1)
	b.props("Bulbs", sm, xfs, mat, customs)


## Conifer (stacked cones) with snow caps, into the given batches.
func pine(green, snow, base: Vector3, h: float, rng: RandomNumberGenerator) -> void:
	var trunk := Color("3a2618")
	green.cylinder(base, base + Vector3(0, h * 0.2, 0), h * 0.05, h * 0.04, 5, trunk, 0)
	var tiers := 3
	for i in tiers:
		var y0 := h * (0.15 + 0.26 * i)
		var r := h * (0.32 - 0.08 * i)
		var top := y0 + h * 0.42
		var g := Color("1d3b2c").darkened(rng.randf_range(0.0, 0.25))
		green.cylinder(base + Vector3(0, y0, 0), base + Vector3(0, top, 0), r, 0.0, 7, g, 1)
		snow.cylinder(base + Vector3(0, y0 + (top - y0) * 0.45, 0), base + Vector3(0, top + 0.02, 0), r * 0.58, 0.0, 7,
				Color("eef4ff"), 1)


# ================================================================== Neon Rooftop

func build_rooftop(b) -> void:
	var rng: RandomNumberGenerator = b.rng
	var A: Color = b.d.color_a
	var B: Color = b.d.color_b
	var RX := 10.0
	var RZ0 := -12.5
	var RZ1 := 10.0
	# roof slab edge (so the roof reads as a slab from other cameras)
	var concrete = b.batch("Parapet", b.std_material(0.8, 0.0, 0.0, "concrete_tiles_02", 2.0, 0.6))
	var pc := Color("6d6a78")
	concrete.box(Vector3(0, -0.5, (RZ0 + RZ1) * 0.5), Vector3(2 * RX, 1.0, RZ1 - RZ0), pc.darkened(0.4), Basis(), 63 - 4)
	# parapet wall, 1.05 m, with a cyan LED strip on top and magenta underglow
	var glow = b.batch("NeonTubes", b.glow_material(3.0))
	var ph := 1.05
	for seg in [[Vector3(0, 0, RZ0 + 0.15), Vector3(2 * RX, ph, 0.3)],
			[Vector3(-RX + 0.15, 0, (RZ0 + RZ1) * 0.5), Vector3(0.3, ph, RZ1 - RZ0)],
			[Vector3(RX - 0.15, 0, (RZ0 + RZ1) * 0.5), Vector3(0.3, ph, RZ1 - RZ0)]]:
		var c: Vector3 = seg[0]
		var s: Vector3 = seg[1]
		concrete.box(c + Vector3(0, ph * 0.5, 0), s, pc)
		var strip := Vector3(maxf(s.x - 0.02, 0.04), 0.035, maxf(s.z - 0.02, 0.04))
		glow.box(c + Vector3(0, ph + 0.018, 0), strip, B)
		glow.box(c + Vector3(0, 0.03, 0), Vector3(strip.x + 0.02, 0.03, strip.z + 0.02), A)
	# low bulb string along the far parapet (visible just above the far barrier)
	var bx: Array = []
	var bc: Array = []
	var warm := Color("ffd890")
	bulb_string(b, Vector3(-RX + 0.4, 1.75, RZ0 + 0.35), Vector3(RX - 0.4, 1.75, RZ0 + 0.35), 0.35, 0.45,
			[warm, warm, A, warm, warm, B], bx, bc)
	# overhead strings from poles (cross the court high, show in reflections + other cameras)
	var metal = b.batch("RoofMetal", b.std_material(0.45, 0.6, 0.0, "corrugated_iron", 1.5, 0.8))
	var poles := [Vector3(-6.2, 0, -9.5), Vector3(6.2, 0, -9.5), Vector3(-6.2, 0, -1.5), Vector3(6.2, 0, -1.5),
			Vector3(-6.2, 0, 6.0), Vector3(6.2, 0, 6.0)]
	for p in poles:
		metal.cylinder(p, p + Vector3(0, 4.6, 0), 0.06, 0.05, 6, Color("2a2833"))
	var tops := poles.map(func(p): return p + Vector3(0, 4.5, 0))
	for pair in [[0, 3], [1, 2], [2, 5], [3, 4], [0, 1], [2, 3], [4, 5], [0, 2], [1, 3], [2, 4], [3, 5]]:
		bulb_string(b, tops[pair[0]], tops[pair[1]], 0.8, 0.5, [warm, warm, A, warm, B], bx, bc)
	bulbs_commit(b, bx, bc, 4.0)
	# AC units and vents (corrugated metal)
	var ac := Color("8f93a3")
	for u in [[Vector3(-7.6, 0, -6.0), Vector3(1.4, 1.1, 2.2)], [Vector3(7.4, 0, -4.5), Vector3(1.6, 1.0, 1.4)],
			[Vector3(7.6, 0, 2.5), Vector3(1.4, 1.2, 2.0)], [Vector3(-7.8, 0, 3.0), Vector3(1.2, 0.9, 1.6)]]:
		var c: Vector3 = u[0]
		var s: Vector3 = u[1]
		metal.box(c + Vector3(0, s.y * 0.5, 0), s, ac)
		metal.cylinder(c + Vector3(0, s.y, 0), c + Vector3(0, s.y + 0.08, 0), 0.4, 0.4, 10, Color("30323d"))
	for v in [Vector3(4.5, 0, -10.8), Vector3(-2.8, 0, -11.3), Vector3(8.8, 0, -8.0)]:
		metal.cylinder(v, v + Vector3(0, 1.3, 0), 0.18, 0.18, 8, Color("7c7f8c"))
		metal.cylinder(v + Vector3(0, 1.3, 0), v + Vector3(0, 1.5, 0), 0.32, 0.05, 8, Color("5a5d6a"))
	# water tower on the far-left corner
	var wt_mat = b.prop_material([Color("6b4a35"), Color("2c2f38"), Color("3d3f4a")], [], [0.8, 0.4, 0.6],
			[0.0, 0.6, 0.3])
	b.props("WaterTower", b.prop_mesh("water_tower"), [Transform3D(Basis().rotated(Vector3.UP, 0.4), Vector3(-7.4, 0, -10.2))],
			wt_mat, [])
	# neon venue sign on a scaffold behind the far barrier (name on a board, not the floor)
	var sign_c := Vector3(0, 1.95, RZ0 + 0.7)
	var faces = b.batch("SignBoards", b.banner_material)
	faces.quad(sign_c, Vector3(3.0, 0, 0), Vector3(0, 0.375, 0), Color.WHITE, ROW_NAME)
	metal.box(sign_c - Vector3(0, 0, 0.06), Vector3(6.2, 0.9, 0.1), Color("1b1b24"))
	for sx in [-2.6, 2.6]:
		metal.cylinder(Vector3(sx, 0, RZ0 + 0.6), Vector3(sx, 1.5, RZ0 + 0.6), 0.05, 0.05, 6, Color("2a2833"))
	glow.box(sign_c + Vector3(0, 0.47, 0.02), Vector3(6.2, 0.04, 0.04), A)
	glow.box(sign_c + Vector3(0, -0.47, 0.02), Vector3(6.2, 0.04, 0.04), A)
	# crowd: two standing rows behind the far barrier (second on a low platform), sides
	var plat = b.batch("StandRisers", b.std_material(0.85))
	plat.box(Vector3(0, 0.15, -9.35), Vector3(9.0, 0.3, 0.9), Color("1c1a26"))
	b.crowd_row(Vector3(-4.3, 0, -8.35), Vector3(4.3, 0, -8.35), 0.62, 0.75)
	b.crowd_row(Vector3(-4.3, 0.3, -9.3), Vector3(4.3, 0.3, -9.3), 0.62, 0.65)
	for sx in [-1.0, 1.0]:
		b.crowd_row(Vector3(sx * 5.7, 0, -6.5), Vector3(sx * 5.7, 0, 1.0), 0.65, 0.55)
		b.crowd_row(Vector3(sx * 6.4, 0, -6.0), Vector3(sx * 6.4, 0, 0.5), 0.7, 0.35)
	# skyline: a ring of towers below and around the roof, windows lit
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = SH_SKYLINE
	sky_mat.set_shader_parameter("window_accent", A)
	var city = b.batch("Skyline", sky_mat)
	var beacons = b.batch("Beacons", b.glow_material(6.0))
	for i in 130:
		var ang := rng.randf_range(-PI, PI)
		# denser in front of the camera (-Z)
		if cos(ang) < -0.2 and rng.randf() < 0.6:
			ang = rng.randf_range(-PI * 0.45, PI * 0.45)
		var dist := rng.randf_range(45.0, 260.0)
		var pos := Vector3(sin(ang) * dist, 0, -cos(ang) * dist)
		# near blocks sit below the roof (open view), towers rise with distance
		var top := -30.0 + dist * rng.randf_range(0.12, 0.42)
		if rng.randf() < 0.12:
			top += rng.randf_range(20.0, 45.0)
		var w := rng.randf_range(10.0, 26.0)
		var dpt := rng.randf_range(10.0, 26.0)
		var bottom := -90.0
		var fc := Color("12142a").lerp(Color("241634"), rng.randf())
		fc.a = rng.randf()
		city.box(Vector3(pos.x, (top + bottom) * 0.5, pos.z), Vector3(w, top - bottom, dpt), fc,
				Basis().rotated(Vector3.UP, rng.randf_range(-0.3, 0.3)))
		if top > 25.0 and rng.randf() < 0.6:
			beacons.box(Vector3(pos.x, top + 1.2, pos.z), Vector3(0.6, 0.6, 0.6), Color("ff2a3a"))
	# lights: neon spill from the parapet, warm pool under the strings
	b.omni("NeonSpillA", Vector3(-6.5, 1.2, -10.5), A, 2.5, 7.0)
	b.omni("NeonSpillB", Vector3(6.5, 1.2, -10.5), B, 2.5, 7.0)
	b.omni("StringWarm", Vector3(0, 3.8, -5.0), Color("ffcf8a"), 1.2, 9.0)
	b.omni("SignGlow", sign_c + Vector3(0, 0, 0.8), A, 1.5, 4.0)


# ================================================================== Sunset Boardwalk

func build_boardwalk(b) -> void:
	var rng: RandomNumberGenerator = b.rng
	var A: Color = b.d.color_a
	var B: Color = b.d.color_b
	var DX := 11.5
	var DZ0 := -14.0
	var DZ1 := 10.0
	# deck fascia and pier piles
	var wood = b.batch("DeckWood", b.std_material(0.7, 0.0, 0.0, "plank_flooring_04", 2.0, 0.8))
	var deck_c := Color("9a6a48")
	wood.box(Vector3(0, -0.25, (DZ0 + DZ1) * 0.5), Vector3(2 * DX, 0.5, DZ1 - DZ0), deck_c.darkened(0.3), Basis(), 63 - 4)
	var piles = b.batch("Piles", b.std_material(0.9))
	for i in 13:
		var x := -DX + i * (2 * DX / 12.0)
		piles.cylinder(Vector3(x, -4.0, DZ0 + 0.3), Vector3(x, -0.4, DZ0 + 0.3), 0.18, 0.18, 7, Color("3b2a20"))
	for j in 6:
		var z := DZ0 + j * 4.0
		for sx in [-1.0, 1.0]:
			piles.cylinder(Vector3(sx * (DX - 0.3), -4.0, z), Vector3(sx * (DX - 0.3), -0.4, z), 0.18, 0.18, 7, Color("3b2a20"))
	# sea
	var sea := MeshInstance3D.new()
	sea.name = "Sea"
	var pm := PlaneMesh.new()
	pm.size = Vector2(900, 900)
	sea.mesh = pm
	var wm := ShaderMaterial.new()
	wm.shader = SH_WATER
	wm.set_shader_parameter("deep_color", Color("0b3d45"))
	sea.material_override = wm
	sea.position = Vector3(0, -1.4, 0)
	sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	b.root.add_child(sea)
	# railing along the three sea edges: white posts, two rails, coral cap
	var rail = b.batch("Railing", b.std_material(0.45))
	var white := Color("f3efe6")
	var edges := [[Vector3(-DX + 0.2, 0, DZ0 + 0.2), Vector3(DX - 0.2, 0, DZ0 + 0.2)],
			[Vector3(-DX + 0.2, 0, DZ0 + 0.2), Vector3(-DX + 0.2, 0, DZ1)],
			[Vector3(DX - 0.2, 0, DZ0 + 0.2), Vector3(DX - 0.2, 0, DZ1)]]
	for e in edges:
		var a: Vector3 = e[0]
		var c: Vector3 = e[1]
		var n := int(a.distance_to(c) / 1.6)
		for i in n + 1:
			var p := a.lerp(c, float(i) / n)
			rail.box(p + Vector3(0, 0.55, 0), Vector3(0.1, 1.1, 0.1), white)
		var mid := (a + c) * 0.5
		var len := a.distance_to(c)
		var basis := Basis.looking_at((c - a).normalized(), Vector3.UP)
		rail.box(mid + Vector3(0, 1.1, 0), Vector3(0.14, 0.07, len), A, basis)
		rail.box(mid + Vector3(0, 0.6, 0), Vector3(0.06, 0.06, len), white, basis)
	# lamp posts along the railing + bulb strings between them
	var lamp_xf: Array = []
	var bx: Array = []
	var bc: Array = []
	var warm := Color("ffd59a")
	var lamp_tops: Array = []
	for i in 5:
		var x := -9.6 + i * 4.8
		var p := Vector3(x, 0, DZ0 + 0.5)
		lamp_xf.append(Transform3D(Basis(), p))
		lamp_tops.append(p + Vector3(0, 3.1, 0))
	for z in [-9.0, -3.0, 3.0]:
		for sx in [-1.0, 1.0]:
			var p := Vector3(sx * (DX - 0.5), 0, z)
			lamp_xf.append(Transform3D(Basis().rotated(Vector3.UP, PI * 0.5), p))
	var lamp_mat = b.prop_material([B.darkened(0.45), Color("fff1d6")], [0.0, 5.0], [0.4, 0.3], [0.5, 0.0])
	b.props("LampPosts", b.prop_mesh("lamp_post"), lamp_xf, lamp_mat)
	for i in lamp_tops.size() - 1:
		bulb_string(b, lamp_tops[i], lamp_tops[i + 1], 0.55, 0.42, [warm, A, warm, B], bx, bc)
	# low festoon along the far barrier back (visible over the boards)
	bulb_string(b, Vector3(-BX, 1.55, -8.6), Vector3(BX, 1.55, -8.6), 0.25, 0.4, [warm, A, warm, B], bx, bc)
	for sx in [-BX, BX]:
		rail.cylinder(Vector3(sx, 0, -8.6), Vector3(sx, 1.6, -8.6), 0.04, 0.04, 6, white)
	bulbs_commit(b, bx, bc, 3.5)
	# palms along the sides and behind the far corners, slight sway
	var palm_xf: Array = []
	var palm_c: Array = []
	for p in [Vector3(-8.0, 0, -11.5), Vector3(8.3, 0, -11.8), Vector3(-9.6, 0, -6.0), Vector3(9.8, 0, -5.0),
			Vector3(-9.4, 0, 1.0), Vector3(9.5, 0, 2.0), Vector3(-10.2, 0, 7.0), Vector3(10.0, 0, 8.0),
			Vector3(-4.0, 0, -12.6), Vector3(5.2, 0, -12.9)]:
		var s := rng.randf_range(0.85, 1.15)
		palm_xf.append(Transform3D(Basis().rotated(Vector3.UP, rng.randf_range(0, TAU)).scaled(Vector3.ONE * s), p))
		palm_c.append(Color(0, 0, 0, rng.randf_range(0.01, 1.0)))
	var palm_mat = b.prop_material([Color("6b4a33"), Color("1f6b4a"), Color("6a4a22")], [0.0, 0.0, 0.0], [0.9, 0.55, 0.6])
	palm_mat.set_shader_parameter("sway", 0.25)
	b.props("Palms", b.prop_mesh("palm"), palm_xf, palm_mat, palm_c)
	# planters for the palms (round wooden tubs)
	for xf in palm_xf:
		var p: Vector3 = xf.origin
		wood.cylinder(p, p + Vector3(0, 0.55, 0), 0.55, 0.62, 10, Color("7a5034"))
	# beach kiosk behind the far right corner: striped awning, counter, menu board
	var kiosk = b.batch("Kiosk", b.std_material(0.5))
	var kc := Vector3(7.6, 0, -10.6)
	kiosk.box(kc + Vector3(0, 1.0, 0), Vector3(3.0, 2.0, 1.8), white)
	kiosk.box(kc + Vector3(0, 1.0, 0.92), Vector3(2.4, 0.9, 0.06), B.darkened(0.2))
	kiosk.box(kc + Vector3(0, 1.0, 1.1), Vector3(3.1, 0.08, 0.5), Color("caa27a"))
	for i in 8:
		var col := A if i % 2 == 0 else white
		var x := -1.6 + 0.4 * (i + 0.5)
		kiosk.box(kc + Vector3(x, 2.25, 1.0), Vector3(0.4, 0.05, 1.3), col, Basis().rotated(Vector3.RIGHT, 0.35))
	kiosk.box(kc + Vector3(0, 2.65, 0), Vector3(3.0, 0.3, 1.8), B)
	# bleachers: low wooden risers behind the far barrier and on the sides
	var risers_col := Color("6e4a33")
	var seat_col := B.darkened(0.15)
	stand(b, Vector3(-0.8, 0, -8.0), Vector3(0, 0, -1), 8.0, 1, 3, risers_col, seat_col, 0.75, false, 0.45, false)
	for sx in [-1.0, 1.0]:
		stand(b, Vector3(sx * 5.6, 0, -2.5), Vector3(sx, 0, 0), 8.5, 1, 2, risers_col, seat_col, 0.6, false, 0.45, false)
	# sun: low, warm, from the far end (no shadows; the key spot casts the table shadow)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = Color("ff9a5a")
	sun.light_energy = 0.9
	sun.light_specular = 0.0
	sun.shadow_enabled = false
	b.root.add_child(sun)
	sun.look_at_from_position(Vector3(0, 3, -40), Vector3(0, 0, 0), Vector3.UP)
	b.omni("KioskGlow", kc + Vector3(0, 1.6, 1.4), Color("ffcf8a"), 1.5, 4.0)
	for i in [0, 2, 4]:
		b.omni("LampGlow%d" % i, lamp_tops[i] - Vector3(0, 0.3, -0.3), warm, 1.2, 6.0)


# ================================================================== Snow Lodge

func build_lodge(b) -> void:
	var rng: RandomNumberGenerator = b.rng
	var A: Color = b.d.color_a
	var B: Color = b.d.color_b
	var WX := 9.5
	var WZ0 := -11.5
	var WZ1 := 9.5
	var H := 6.5
	var timber = b.batch("TimberWalls", b.std_material(0.7, 0.0, 0.0, "dark_planks", 2.4, 1.0))
	var wall_c := Color("b07a52")
	var frame_c := Color("5a3a22")
	var frames = b.batch("WindowFrames", b.std_material(0.55))
	var snow = b.batch("Snow", b.std_material(0.85))
	var snow_c := Color("eef4ff")
	# far wall: windows either side of a stone fireplace
	var win_w := 2.2
	var sill := 0.95
	var head := 3.4
	var far_windows := [-6.6, -3.3, 3.3, 6.6]
	_wall_with_windows(timber, frames, snow, Vector3(0, 0, WZ0), Vector3.RIGHT, 2 * WX, H, far_windows, win_w, sill,
			head, wall_c, frame_c, snow_c, [-1.7, 1.7])
	for sx in [-1.0, 1.0]:
		var along := Vector3(0, 0, -sx)
		_wall_with_windows(timber, frames, snow, Vector3(sx * WX, 0, (WZ0 + WZ1) * 0.5), along, WZ1 - WZ0, H,
				[-6.5, -2.5, 1.5, 5.5], win_w, sill, head, wall_c, frame_c, snow_c, [])
	timber.box(Vector3(0, H * 0.5, WZ1), Vector3(2 * WX, H, 0.3), wall_c)
	# ceiling + log beams
	timber.box(Vector3(0, H + 0.1, (WZ0 + WZ1) * 0.5), Vector3(2 * WX, 0.2, WZ1 - WZ0), wall_c.darkened(0.35))
	var logs = b.batch("Logs", b.std_material(0.75))
	var log_c := Color("7a5236")
	for z in [-9.0, -4.5, 0.0, 4.5, 8.5]:
		logs.cylinder(Vector3(-WX, H - 0.6, z), Vector3(WX, H - 0.6, z), 0.2, 0.2, 8, log_c)
	for sx in [-1.0, 1.0]:
		for z in [-11.2, -4.5, 0.0, 4.5, 9.2]:
			logs.cylinder(Vector3(sx * (WX - 0.25), 0, z), Vector3(sx * (WX - 0.25), H, z), 0.22, 0.22, 8, log_c)
	# fireplace: stone chimney breast, glowing firebox
	var stone = b.batch("Stone", b.std_material(0.9, 0.0, 0.0, "concrete_tiles_02", 0.9, 1.2))
	var fp := Vector3(0, 0, WZ0 + 0.45)
	stone.box(fp + Vector3(0, H * 0.5, 0), Vector3(3.4, H, 0.9), Color("8a8580"))
	stone.box(fp + Vector3(0, 1.35, 0.5), Vector3(3.8, 0.18, 0.3), Color("6e5a48"))
	var fire = b.batch("Fire", b.glow_material(4.0))
	fire.box(fp + Vector3(0, 0.55, 0.42), Vector3(1.6, 0.9, 0.06), Color("1a0c06"))
	for i in 7:
		var x := -0.6 + 0.2 * i
		var h := rng.randf_range(0.25, 0.6)
		fire.box(fp + Vector3(x, 0.15 + h * 0.5, 0.455), Vector3(0.16, h, 0.02), Color("ff8a2a").lerp(Color("ffd25a"), rng.randf()))
	logs.cylinder(fp + Vector3(-0.6, 0.18, 0.5), fp + Vector3(0.6, 0.18, 0.5), 0.08, 0.08, 6, Color("2a1a10"))
	# outside: snow ground, snow banks against the walls, snowy pines in front of the HDRI forest
	var ground := MeshInstance3D.new()
	ground.name = "SnowGround"
	var pm := PlaneMesh.new()
	pm.size = Vector2(300, 300)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color("dfe9f7")
	gm.roughness = 0.9
	ground.material_override = gm
	ground.position = Vector3(0, -0.05, 0)
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	b.root.add_child(ground)
	for i in 14:
		var x := -WX + i * (2 * WX / 13.0)
		snow.box(Vector3(x, 0.35, WZ0 - 0.9), Vector3(2.2, rng.randf_range(0.6, 1.05), 1.6), snow_c)
	var green = b.batch("Pines", b.std_material(0.85))
	var pine_snow = b.batch("PineSnow", b.std_material(0.8))
	for i in 46:
		var ang := rng.randf_range(-PI, PI)
		var dist := rng.randf_range(15.0, 55.0)
		var p := Vector3(sin(ang) * dist, 0, -cos(ang) * dist)
		if absf(p.x) < WX + 2.0 and p.z > WZ0 - 3.0:
			continue
		pine(green, pine_snow, p, rng.randf_range(6.0, 13.0), rng)
	# falling snow outside the far windows
	var flakes := GPUParticles3D.new()
	flakes.name = "Snowfall"
	flakes.amount = 900
	flakes.lifetime = 8.0
	flakes.preprocess = 8.0
	flakes.visibility_aabb = AABB(Vector3(-14, -1, -8), Vector3(28, 10, 7))
	var ppm := ParticleProcessMaterial.new()
	ppm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	ppm.emission_box_extents = Vector3(13, 0.5, 3)
	ppm.direction = Vector3(0.2, -1, 0)
	ppm.spread = 15.0
	ppm.initial_velocity_min = 0.6
	ppm.initial_velocity_max = 1.1
	ppm.gravity = Vector3(0, -0.15, 0)
	ppm.turbulence_enabled = false
	flakes.process_material = ppm
	var qm := QuadMesh.new()
	qm.size = Vector2(0.05, 0.05)
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	fm.albedo_color = Color(0.9, 0.95, 1.0)
	qm.material = fm
	flakes.draw_pass_1 = qm
	flakes.position = Vector3(0, 7.0, WZ0 - 4.0)
	flakes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	b.root.add_child(flakes)
	# pendant lamps over the stands
	var lamp_xf: Array = []
	for z in [-8.0, -4.0, 0.0, 4.0]:
		for sx in [-1.0, 1.0]:
			lamp_xf.append(Transform3D(Basis(), Vector3(sx * 6.8, 3.6, z)))
	for x in [-6.0, 6.0]:
		lamp_xf.append(Transform3D(Basis(), Vector3(x, 3.4, -9.6)))
	var lamp_mat = b.prop_material([B.darkened(0.35), Color("ffd68a"), Color("1a1a1a")], [0.0, 4.0, 0.0], [0.35, 0.4, 0.8],
			[0.6, 0.0, 0.0])
	b.props("PendantLamps", b.prop_mesh("pendant_lamp"), lamp_xf, lamp_mat)
	# stands: wooden benches on the sides; far end only at the corners so fire + windows show
	var risers_col := Color("5c3d27")
	var seat_col := Color("8a5a36")
	for sx in [-1.0, 1.0]:
		stand(b, Vector3(sx * 5.7, 0, -2.0), Vector3(sx, 0, 0), 11.5, 1, 3, risers_col, seat_col, 0.85, true, 0.5)
		stand(b, Vector3(sx * 3.9, 0, -8.1), Vector3(0, 0, -1), 2.2, 2, 0, risers_col, seat_col, 0.9, false)
	# a rug in front of the fireplace (warm, ice-blue border) between barrier and hearth
	var rug = b.batch("Rug", b.std_material(0.95))
	rug.box(Vector3(0, 0.006, -9.6), Vector3(3.6, 0.012, 2.2), A.darkened(0.25))
	rug.box(Vector3(0, 0.008, -9.6), Vector3(3.2, 0.012, 1.8), Color("8c2f2a"))
	# lights: fire, lamps, cool window light
	b.omni("FireLight", fp + Vector3(0, 0.8, 1.4), Color("ff9a40"), 3.0, 7.0)
	for x in [-6.0, 6.0]:
		b.omni("LampWarm", Vector3(x, 3.0, -9.0), Color("ffc078"), 1.6, 6.0)
	for sx in [-1.0, 1.0]:
		b.omni("SideLamps", Vector3(sx * 6.8, 3.0, -2.0), Color("ffc078"), 1.4, 7.0)
		b.spot("WindowLight", Vector3(sx * 4.95, 3.4, WZ0 - 1.5), Vector3(sx * 3.0, 0.0, -5.0), A, 2.0, 30.0, 12.0)


## Wall along `along` centred at `c` (floor level) with window openings at offsets `wins`
## (centres along the wall), plus solid stretches at `solid` offsets that get no window.
func _wall_with_windows(timber, frames, snow, c: Vector3, along: Vector3, length: float, h: float,
		wins: Array, win_w: float, sill: float, head: float, wall_c: Color, frame_c: Color, snow_c: Color,
		_solid: Array) -> void:
	var n := along.cross(Vector3.UP).normalized()
	var basis := Basis(along, Vector3.UP, n)
	var t := 0.3
	# lower and upper bands
	timber.box(c + Vector3(0, sill * 0.5, 0), Vector3(length, sill, t), wall_c, basis)
	timber.box(c + Vector3(0, (head + h) * 0.5, 0), Vector3(length, h - head, t), wall_c, basis)
	# piers between windows
	var edges: Array = [-length * 0.5]
	for w in wins:
		edges.append(float(w) - win_w * 0.5)
		edges.append(float(w) + win_w * 0.5)
	edges.append(length * 0.5)
	for i in range(0, edges.size(), 2):
		var a: float = edges[i]
		var e: float = edges[i + 1]
		if e - a > 0.01:
			timber.box(c + along * ((a + e) * 0.5) + Vector3(0, (sill + head) * 0.5, 0), Vector3(e - a, head - sill, t),
					wall_c, basis)
	# frames, mullions and snow on the sills
	for w in wins:
		var wc: Vector3 = c + along * float(w)
		var ft := 0.12
		frames.box(wc + Vector3(0, sill, 0), Vector3(win_w + 0.24, ft, t + 0.12), frame_c, basis)
		frames.box(wc + Vector3(0, head, 0), Vector3(win_w + 0.24, ft, t + 0.12), frame_c, basis)
		frames.box(wc + along * (win_w * 0.5) + Vector3(0, (sill + head) * 0.5, 0), Vector3(ft, head - sill, t + 0.12), frame_c, basis)
		frames.box(wc - along * (win_w * 0.5) + Vector3(0, (sill + head) * 0.5, 0), Vector3(ft, head - sill, t + 0.12), frame_c, basis)
		frames.box(wc + Vector3(0, (sill + head) * 0.5, 0), Vector3(0.06, head - sill, 0.08), frame_c, basis)
		frames.box(wc + Vector3(0, sill + (head - sill) * 0.55, 0), Vector3(win_w, 0.06, 0.08), frame_c, basis)
		# snow ledge on both sides of the sill (outside a little thicker)
		snow.box(wc + Vector3(0, sill + 0.09, 0), Vector3(win_w - 0.05, 0.07, t + 0.05), snow_c, basis)


# ================================================================== Grand Dome

func build_dome(b) -> void:
	var A: Color = b.d.color_a
	var B: Color = b.d.color_b
	var riser_col := Color("14102a")
	var seat_col := A.darkened(0.35)
	var top_far := stand(b, Vector3(0, 0, -BZ - 1.1), Vector3(0, 0, -1), 2 * BX + 8.0, 2, 10, riser_col, seat_col, 0.95, true, 1.0)
	for sx in [-1.0, 1.0]:
		stand(b, Vector3(sx * (BX + 1.1), 0, -0.5), Vector3(sx, 0, 0), 2 * BZ + 1.0, 2, 10, riser_col, seat_col, 0.9, true, 1.0)
	stand(b, Vector3(0, 0, BZ + 1.1), Vector3(0, 0, 1), 2 * BX + 8.0, 1, 10, riser_col, seat_col, 0.6, true, 1.0)
	# corner stands at 45 degrees close the bowl
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var o := Vector3(sx, 0, sz).normalized()
			stand(b, Vector3(sx * (BX + 2.6), 0, sz * (BZ + 2.6)), o, 6.5, 1, 10, riser_col, seat_col, 0.85, true, 1.0)
	# truss ring with stage fixtures aimed at the court, fake beams
	var truss = b.batch("Truss", b.std_material(0.4, 0.7))
	var tc := Color("2a2a33")
	var TY := 8.5
	var TX := 6.5
	var TZ := 8.5
	for sz in [-1.0, 1.0]:
		truss.box(Vector3(0, TY, sz * TZ), Vector3(2 * TX, 0.35, 0.35), tc)
	for sx in [-1.0, 1.0]:
		truss.box(Vector3(sx * TX, TY, 0), Vector3(0.35, 0.35, 2 * TZ), tc)
	var fx_xf: Array = []
	var aims := [[Vector3(-4.5, TY - 0.3, -TZ), Vector3(-0.6, 0.76, -0.8)], [Vector3(4.5, TY - 0.3, -TZ), Vector3(0.6, 0.76, -0.8)],
			[Vector3(-1.5, TY - 0.3, -TZ), Vector3(-0.2, 0.76, -0.3)], [Vector3(1.5, TY - 0.3, -TZ), Vector3(0.2, 0.76, -0.3)],
			[Vector3(-TX, TY - 0.3, -3.0), Vector3(-0.8, 0.76, 0.0)], [Vector3(TX, TY - 0.3, -3.0), Vector3(0.8, 0.76, 0.0)],
			[Vector3(-TX, TY - 0.3, 3.0), Vector3(-0.8, 0.76, 0.5)], [Vector3(TX, TY - 0.3, 3.0), Vector3(0.8, 0.76, 0.5)]]
	for a in aims:
		var from: Vector3 = a[0]
		var to: Vector3 = a[1]
		var dir := (to - from).normalized()
		# fixture model aims along its local -Y (Blender -Z)
		var up := -dir
		var ref := Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT
		var x := up.cross(ref).normalized()
		var z := x.cross(up).normalized()
		fx_xf.append(Transform3D(Basis(x, up, z), from))
		b.light_cone(from - up * 0.45, from.lerp(to, 0.85), 0.2, 1.4, Color("fff1d8"), 0.05)
	var fx_mat = b.prop_material([Color("1a1a20"), Color("fff6e0")], [0.0, 3.0], [0.5, 0.2], [0.6, 0.0])
	b.props("Fixtures", b.prop_mesh("stage_fixture"), fx_xf, fx_mat)
	# centre-hung scoreboard cube with the venue boards (other cameras + floor reflections)
	var board = b.batch("ScoreCube", b.banner_material)
	var cube_c := Vector3(0, 11.0, 0)
	for k in 4:
		var ang := k * PI * 0.5
		var nrm := Vector3(sin(ang), 0, cos(ang))
		var right := Vector3(cos(ang), 0, -sin(ang))
		board.quad(cube_c + nrm * 2.0, right * 2.0, Vector3(0, 0.5, 0), Color.WHITE, ROW_NAME if k % 2 == 0 else ROW_BRAND)
	truss.box(cube_c, Vector3(3.95, 1.3, 3.95), Color("101018"))
	# broadcast lighting: four corner spots wash the court, coloured haze on the stands
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var bl = b.spot("Broadcast", Vector3(sx * 6.0, 9.0, sz * 7.5), Vector3(sx * 0.8, 0.0, sz * 1.0), Color("fff4ea"), 2.0,
					28.0, 16.0)
			bl.light_specular = 0.1
	b.omni("StandsA", Vector3(-9.0, 4.0, -10.0), A, 3.0, 9.0)
	b.omni("StandsB", Vector3(9.0, 4.0, -10.0), B, 2.0, 9.0)
	b.omni("StandsC", Vector3(0, 4.5, -12.0), A, 2.5, 8.0)


# ================================================================== Arcade Hall

func build_arcade(b) -> void:
	var rng: RandomNumberGenerator = b.rng
	var A: Color = b.d.color_a
	var B: Color = b.d.color_b
	var WX := 10.0
	var WZ0 := -12.0
	var WZ1 := 9.0
	var H := 5.0
	var walls = b.batch("HallWalls", b.std_material(0.6, 0.0, 0.0, "dark_planks", 2.0, 0.5))
	var wall_c := Color("221a33")
	walls.box(Vector3(0, H * 0.5, WZ0), Vector3(2 * WX, H, 0.3), wall_c)
	walls.box(Vector3(0, H * 0.5, WZ1), Vector3(2 * WX, H, 0.3), wall_c)
	walls.box(Vector3(-WX, H * 0.5, (WZ0 + WZ1) * 0.5), Vector3(0.3, H, WZ1 - WZ0), wall_c)
	walls.box(Vector3(WX, H * 0.5, (WZ0 + WZ1) * 0.5), Vector3(0.3, H, WZ1 - WZ0), wall_c)
	walls.box(Vector3(0, H, (WZ0 + WZ1) * 0.5), Vector3(2 * WX, 0.2, WZ1 - WZ0), Color("120d1c"))
	# cabinets: a row behind the far barrier and rows along the side walls, all facing the court
	var cab_xf: Array = []
	var cab_c: Array = []
	var tints := [A, B, Color("ff2e88"), Color("2ee6ff"), Color("ff9a2e"), Color("ffe14a")]
	var row_z := -9.6
	var x := -7.2
	while x <= 7.3:
		if absf(x) > 1.3:   # leave a gap in the middle for the prize counter
			cab_xf.append(b.facing(Vector3(x, 0, row_z), Vector3(x, 0, 0)))
			var t: Color = tints[rng.randi() % tints.size()]
			cab_c.append(Color(t.r, t.g, t.b, rng.randf_range(0.01, 1.0)))
		x += 0.82
	for sx in [-1.0, 1.0]:
		var z := -8.2
		while z <= 5.0:
			cab_xf.append(b.facing(Vector3(sx * 8.4, 0, z), Vector3(0, 0, z)))
			var t: Color = tints[rng.randi() % tints.size()]
			cab_c.append(Color(t.r, t.g, t.b, rng.randf_range(0.01, 1.0)))
			z += 0.85
	# parts: 0 side panels (tint), 1 black body, 2 screen, 3 marquee (glow, tint), 4 panel, 5 buttons, 6 T-molding
	var cab_mat = b.prop_material([A, Color("101016"), Color.BLACK, Color.WHITE, Color("2a2a36"), Color("ff3355"), A],
			[0.0, 0.0, 0.0, 1.8, 0.0, 2.5, 1.2], [0.35, 0.5, 0.1, 0.3, 0.4, 0.3, 0.3], [0.0, 0.0, 0.0, 0.0, 0.2, 0.0, 0.0],
			0, 3, 2)
	b.props("Cabinets", b.prop_mesh("arcade_cabinet"), cab_xf, cab_mat, cab_c)
	# prize counter in the gap: glowing glass case + sign board
	var counter = b.batch("Counter", b.std_material(0.3, 0.1))
	counter.box(Vector3(0, 0.5, row_z + 0.2), Vector3(2.2, 1.0, 0.7), Color("1a1426"))
	var glow = b.batch("NeonTubes", b.glow_material(3.2))
	glow.box(Vector3(0, 1.0, row_z + 0.56), Vector3(2.2, 0.05, 0.04), A)
	glow.box(Vector3(0, 0.05, row_z + 0.56), Vector3(2.2, 0.04, 0.04), B)
	var faces = b.batch("SignBoards", b.banner_material)
	faces.quad(Vector3(0, 2.55, WZ0 + 0.17), Vector3(3.2, 0, 0), Vector3(0, 0.4, 0), Color.WHITE, ROW_NAME)
	faces.quad(Vector3(-6.0, 2.5, WZ0 + 0.17), Vector3(1.6, 0, 0), Vector3(0, 0.2, 0), Color.WHITE, ROW_TAG)
	faces.quad(Vector3(6.0, 2.5, WZ0 + 0.17), Vector3(1.6, 0, 0), Vector3(0, 0.2, 0), Color.WHITE, ROW_BRAND)
	# neon wall art on the far wall: zigzags and a star burst, above the cabinets
	for k in 2:
		var sx := -1.0 if k == 0 else 1.0
		var base := Vector3(sx * 6.0, 3.2, WZ0 + 0.2)
		var prev := base + Vector3(-1.6, 0, 0)
		for i in 8:
			var p := base + Vector3(-1.6 + 0.4 * (i + 1), 0.22 if i % 2 == 0 else -0.22, 0)
			_tube(glow, prev, p, 0.035, A if k == 0 else B)
			prev = p
	for i in 12:
		var ang := TAU * i / 12.0
		var c := Vector3(0, 3.55, WZ0 + 0.2)
		_tube(glow, c + Vector3(cos(ang), sin(ang), 0) * 0.15, c + Vector3(cos(ang), sin(ang), 0) * (0.45 if i % 2 == 0 else 0.3), 0.03,
				A if i % 2 == 0 else Color("ff2e88"))
	# ceiling neon strips and a neon skirting line along the walls
	for i in 5:
		var z := -10.0 + i * 4.5
		glow.box(Vector3(0, H - 0.15, z), Vector3(2 * WX - 1.0, 0.05, 0.08), A if i % 2 == 0 else B)
	glow.box(Vector3(0, 0.08, WZ0 + 0.17), Vector3(2 * WX, 0.05, 0.03), B)
	glow.box(Vector3(-WX + 0.17, 0.08, (WZ0 + WZ1) * 0.5), Vector3(0.03, 0.05, WZ1 - WZ0), B)
	glow.box(Vector3(WX - 0.17, 0.08, (WZ0 + WZ1) * 0.5), Vector3(0.03, 0.05, WZ1 - WZ0), B)
	# crowd: players and watchers standing between the barrier and the cabinets, and the sides
	b.crowd_row(Vector3(-4.4, 0, -8.15), Vector3(4.4, 0, -8.15), 0.6, 0.7)
	b.crowd_row(Vector3(-6.5, 0, -8.9), Vector3(6.5, 0, -8.9), 0.7, 0.3)
	for sx in [-1.0, 1.0]:
		b.crowd_row(Vector3(sx * 5.6, 0, -6.8), Vector3(sx * 5.6, 0, 2.0), 0.62, 0.6)
		b.crowd_row(Vector3(sx * 6.5, 0, -6.0), Vector3(sx * 6.5, 0, 1.5), 0.7, 0.4)
	# lights: lime and purple washes, cabinet spill
	b.omni("WashA", Vector3(-6.0, 2.2, -9.0), A, 2.6, 8.0)
	b.omni("WashB", Vector3(6.0, 2.2, -9.0), B, 3.2, 8.0)
	b.omni("SideA", Vector3(-8.0, 1.5, -2.0), B, 2.0, 6.0)
	b.omni("SideB", Vector3(8.0, 1.5, -2.0), A, 2.0, 6.0)
	b.omni("SignGlow", Vector3(0, 2.6, WZ0 + 1.2), A, 1.2, 4.0)


func _tube(batch, a: Vector3, c: Vector3, r: float, col: Color) -> void:
	batch.cylinder(a, c, r, r, 6, col, 3)
