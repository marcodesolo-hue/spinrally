extends Node3D
## T006: venue preview for screenshots and manual inspection.
##   Godot --path godot res://scenes/venue_preview.tscn -- --venue=neon_rooftop [--high] [--excitement=0.8]
## Loads res://scenes/venues/<id>.tscn, frames it with the play camera
## (res://scripts/view/play_camera.gd, so camera retunes from T003 apply here too) and places
## a static ball above the player's half of the table. Tests drive it through load_venue().

const BALL_GLB := "res://assets/models/ball.glb"
const DEFAULT_BALL_POS := Vector3(-0.22, 0.98, 0.42)

@export var venue_id := "grand_dome"
## Load the venue from the command line in _ready (tests set this false and call load_venue).
@export var auto_load := true

var venue: Node3D
var ball: Node3D

@onready var camera: Camera3D = $PlayCamera


func _ready() -> void:
	if not auto_load:
		return
	var high := false
	var ex := -1.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--venue="):
			venue_id = a.trim_prefix("--venue=")
		elif a == "--high":
			high = true
		elif a.begins_with("--excitement="):
			ex = float(a.trim_prefix("--excitement="))
	load_venue(venue_id, high)
	if ex >= 0.0:
		venue.set_excitement(ex)


func load_venue(id: String, high := false) -> Node3D:
	if venue:
		venue.free()
	if ball:
		ball.free()
	venue_id = id
	var path := "res://scenes/venues/%s.tscn" % id
	var ps: PackedScene = load(path)
	assert(ps != null, "venue_preview: no venue scene %s" % path)
	venue = ps.instantiate()
	venue.quality_high = high
	add_child(venue)
	ball = (load(BALL_GLB) as PackedScene).instantiate()
	ball.name = "Ball"
	add_child(ball)
	ball.position = DEFAULT_BALL_POS
	# Same look as the gameplay ball in main.tscn: white, slight emission (ART_BIBLE section 4).
	for mi in ball.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var src = mi.mesh.surface_get_material(i)
			var m: StandardMaterial3D = src.duplicate() if src is StandardMaterial3D else StandardMaterial3D.new()
			m.emission_enabled = true
			m.emission = Color(1, 1, 1)
			m.emission_energy_multiplier = 0.35
			mi.set_surface_override_material(i, m)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	camera.make_current()
	return venue
