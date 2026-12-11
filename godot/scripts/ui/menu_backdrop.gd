extends Node3D
## Menu backdrop (T009): the current venue (res://scenes/venues/<id>.tscn) with a slow camera
## orbit round the table while the menus are open. set_venue(id) swaps the venue (the Quick
## Match venue picker and the tour ladder show the venue being chosen).
## Preload it: const MenuBackdrop := preload("res://scripts/ui/menu_backdrop.gd")

const VENUE_PATH := "res://scenes/venues/%s.tscn"
## Orbit: radius (m), eye height (m), look-at point, seconds per turn, lens.
const RADIUS := 6.2
const HEIGHT := 2.6
const LOOK_AT := Vector3(0.0, 0.7, 0.0)
const PERIOD := 70.0
const FOV := 50.0

var venue_id := ""
var venue: Node3D
var camera: Camera3D
var angle := 0.6
var orbit := true


func _ready() -> void:
	name = "MenuBackdrop"
	camera = Camera3D.new()
	camera.name = "OrbitCamera"
	camera.fov = FOV
	camera.near = 0.05
	camera.far = 200.0
	add_child(camera)
	camera.current = true
	_pose()


func set_venue(id: String) -> void:
	if id == venue_id and venue != null:
		return
	venue_id = id
	if venue:
		remove_child(venue)
		venue.queue_free()
		venue = null
	var path := VENUE_PATH % id
	if not ResourceLoader.exists(path):
		push_warning("menu_backdrop: no venue " + id)
		return
	venue = (load(path) as PackedScene).instantiate()
	add_child(venue)


func _process(delta: float) -> void:
	if orbit:
		angle += TAU * delta / PERIOD
		_pose()


func _pose() -> void:
	var eye := Vector3(sin(angle) * RADIUS, HEIGHT, cos(angle) * RADIUS)
	camera.look_at_from_position(eye, LOOK_AT, Vector3.UP)
