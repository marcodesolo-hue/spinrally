extends Node3D
## Practice target-ring mode (T009): three gold rings lying on the opponent's (far) half. A
## returned ball that lands inside a ring scores RING_POINTS (BULL_POINTS inside its inner
## circle); the ring pops. Reads PracticeSession events (main.gd calls on_events() and tick()).
## The landing point is the stroke's solved landing (session.last_shot.landing): strokes are
## solved through the same deterministic sim, so it is where the ball bounces.
## Ring colour: the UI `gold` token (ART_BIBLE 6: gold = records / "Perfect").
## Preload it: const TargetRings := preload("res://scripts/practice/target_rings.gd")

const TS := preload("res://scripts/sim/table_spec.gd")
const UiPalette := preload("res://scripts/ui/ui_palette.gd")

## Ring centres (x, z) on the far half and the ring radius (m).
const CENTRES := [Vector2(-0.42, -0.95), Vector2(0.42, -0.95), Vector2(0.0, -0.55)]
const RADIUS := 0.2
const BULL := 0.07
const RING_POINTS := 100
const BULL_POINTS := 150

var score := 0
var hits := 0
var shots := 0
var last_hit := -1
var rings: Array[MeshInstance3D] = []
var _pop: Array = [0.0, 0.0, 0.0]


func _ready() -> void:
	name = "TargetRings"
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = UiPalette.GOLD
	for i in CENTRES.size():
		var mi := MeshInstance3D.new()
		mi.name = "Ring%d" % i
		var tm := TorusMesh.new()
		tm.inner_radius = RADIUS - 0.018
		tm.outer_radius = RADIUS
		tm.rings = 48
		tm.ring_segments = 6
		mi.mesh = tm
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = Vector3(CENTRES[i].x, TS.TOP_Y + 0.003, CENTRES[i].y)
		mi.scale = Vector3(1.0, 0.15, 1.0)
		add_child(mi)
		rings.append(mi)
		var dot := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = BULL
		cm.bottom_radius = BULL
		cm.height = 0.002
		cm.radial_segments = 32
		dot.mesh = cm
		var dm := mat.duplicate() as StandardMaterial3D
		dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		dm.albedo_color = Color(UiPalette.GOLD, 0.45)
		dot.material_override = dm
		dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		dot.position = Vector3(0.0, 0.0, 0.0)
		dot.scale = Vector3(1.0, 1.0 / 0.15, 1.0)
		mi.add_child(dot)


## Points for a landing (x, z): 0 outside every ring. Sets last_hit (ring index or -1).
func points_for(landing: Vector2) -> int:
	last_hit = -1
	for i in CENTRES.size():
		var d: float = landing.distance_to(CENTRES[i])
		if d <= BULL:
			last_hit = i
			return BULL_POINTS
		if d <= RADIUS:
			last_hit = i
			return RING_POINTS
	return 0


func on_events(events: Array, session) -> void:
	for e in events:
		if e.type == "hit":
			shots += 1
		elif e.type == "result" and e.result == "in":
			var landing: Vector2 = session.last_shot.get("landing", Vector2(99, 99))
			var p := points_for(landing)
			if p > 0:
				score += p
				hits += 1
				_pop[last_hit] = 0.3


func tick(dt: float) -> void:
	for i in rings.size():
		if _pop[i] > 0.0:
			_pop[i] = maxf(0.0, _pop[i] - dt)
			var k := 1.0 + 0.25 * sin(PI * _pop[i] / 0.3)
			rings[i].scale = Vector3(k, 0.15, k)
