extends RefCounted
## T006 acceptance 1: the five venue defs load, every venue scene instantiates and builds
## headless, the table top sits at y 0.76 (TableSpec.TOP_Y), and the venue palette lands on
## the TableTop / TableApron materials, also through apply_to_table() on a fresh table.
## Negative checks: an unknown venue id has no def, and a fresh table.glb keeps its own
## colours until apply_to_table() is called.

const TS := preload("res://scripts/sim/table_spec.gd")
const IDS := ["neon_rooftop", "sunset_boardwalk", "snow_lodge", "grand_dome", "arcade_hall"]
const TABLE_GLB := "res://assets/models/table.glb"


static func _surface_colors(table: Node) -> Dictionary:
	var out := {}
	for mi in table.find_children("*", "MeshInstance3D", true, false):
		var m3 := mi as MeshInstance3D
		for i in m3.mesh.get_surface_count():
			var m := m3.get_active_material(i)
			if m is BaseMaterial3D and m.resource_name in ["TableTop", "TableApron"]:
				out[m.resource_name] = (m as BaseMaterial3D).albedo_color
	return out


## Highest vertex of the TableTop surface, in world space.
static func _top_y(table: Node3D) -> float:
	var top := -INF
	for mi in table.find_children("*", "MeshInstance3D", true, false):
		var m3 := mi as MeshInstance3D
		for i in m3.mesh.get_surface_count():
			var m := m3.mesh.surface_get_material(i)
			if m == null or m.resource_name != "TableTop":
				continue
			var verts: PackedVector3Array = m3.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
			var xf := m3.global_transform
			for v in verts:
				top = maxf(top, (xf * v).y)
	return top


func test_defs_load(r) -> void:
	for id in IDS:
		var d = load("res://venues/%s.tres" % id)
		var ok: bool = d != null and d.id == id and d.display_name != "" and d.banner_texture != null
		r.check("venue def %s loads" % id, ok,
				"display_name '%s', theme '%s'" % [d.display_name, d.theme] if d else "null")
	r.check("negative: unknown venue id has no def", not ResourceLoader.exists("res://venues/no_such_venue.tres"))


func test_scenes_build(r) -> void:
	for id in IDS:
		var ps := load("res://scenes/venues/%s.tscn" % id) as PackedScene
		if ps == null:
			r.check("venue scene %s" % id, false, "could not load")
			continue
		var v = ps.instantiate()
		r.root.add_child(v)   # _ready builds it
		var ok: bool = v.has_method("apply_to_table") and v.has_method("set_excitement") \
				and v.table != null and v.net != null and v.key_light != null and v.crowd != null
		r.check("venue scene %s instantiates and builds" % id, ok,
				"%d children, crowd %d, key light shadows %s" % [v.get_child_count(), v.info().crowd,
				v.key_light.shadow_enabled if v.key_light else false])
		var top := _top_y(v.table)
		r.check("venue %s table top at y %.2f" % [id, TS.TOP_Y], absf(top - TS.TOP_Y) < 0.005, "top %.4f" % top)
		var cols := _surface_colors(v.table)
		var d = v.def
		var pal_ok: bool = cols.has("TableTop") and cols.has("TableApron") \
				and (cols.TableTop as Color).is_equal_approx(d.table_top_color) \
				and (cols.TableApron as Color).is_equal_approx(d.apron_color)
		r.check("venue %s palette on TableTop/TableApron" % id, pal_ok,
				"top %s (def %s), apron %s (def %s)" % [cols.get("TableTop"), d.table_top_color.to_html(false),
				cols.get("TableApron"), d.apron_color.to_html(false)])
		v.set_excitement(0.9)
		r.check("venue %s set_excitement" % id, is_equal_approx(v.excitement, 0.9))
		# apply_to_table on a separate, fresh table (how the main scene would use it)
		var fresh: Node3D = (load(TABLE_GLB) as PackedScene).instantiate()
		r.root.add_child(fresh)
		var before := _surface_colors(fresh)
		var unchanged: bool = before.has("TableTop") and not (before.TableTop as Color).is_equal_approx(d.table_top_color)
		v.apply_to_table(fresh)
		var after := _surface_colors(fresh)
		r.check("venue %s apply_to_table recolours a fresh table" % id,
				unchanged and (after.TableTop as Color).is_equal_approx(d.table_top_color)
				and (after.TableApron as Color).is_equal_approx(d.apron_color),
				"before %s, after %s" % [before.get("TableTop"), after.get("TableTop")])
		fresh.queue_free()
		v.queue_free()
