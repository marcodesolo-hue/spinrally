extends RefCounted
## Practice ball machine (T003) at the far (-Z) end, feeding the player's half. Each feed is
## drawn from a drill (mixed, topspin, backspin, fast, wide) with a seeded RNG, so a drill
## replays identically for the same seed. The launch is solved with ShotSolver (predict) to
## land on the drawn target. make_visual() builds the placeholder box + tube.
## Preload it: const BallMachine := preload("res://scripts/practice/ball_machine.gd")

const TS := preload("res://scripts/sim/table_spec.gd")
const ShotSolver := preload("res://scripts/player/shot_solver.gd")

## Tube mouth: 0.28 m above table height, 0.35 m behind the far end line.
const ORIGIN := Vector3(0.0, TS.TOP_Y + 0.28, -TS.HALF_L - 0.35)
const DRILLS := ["mixed", "topspin", "backspin", "fast", "wide"]
## Feed kinds: horizontal speed range (m/s), topspin range (rad/s, - = backspin), sidespin
## range, target x range (|x| for "wide", mirrored at random), target z range (player half).
const KINDS := {
	"flat": {"vh": Vector2(9.0, 11.0), "top": Vector2(-10, 30), "side": Vector2(0, 0), "x": Vector2(-0.45, 0.45), "z": Vector2(0.7, 1.05)},
	"topspin": {"vh": Vector2(11.0, 13.0), "top": Vector2(120, 200), "side": Vector2(0, 0), "x": Vector2(-0.5, 0.5), "z": Vector2(0.75, 1.1)},
	"backspin": {"vh": Vector2(7.0, 9.0), "top": Vector2(-150, -80), "side": Vector2(0, 0), "x": Vector2(-0.45, 0.45), "z": Vector2(0.6, 0.95)},
	"fast": {"vh": Vector2(13.5, 15.5), "top": Vector2(100, 160), "side": Vector2(0, 0), "x": Vector2(-0.4, 0.4), "z": Vector2(0.95, 1.15)},
	"wide": {"vh": Vector2(9.5, 11.5), "top": Vector2(40, 120), "side": Vector2(-60, 60), "x": Vector2(0.5, 0.64), "z": Vector2(0.7, 1.0), "mirror": true},
}
const MIXED := ["flat", "topspin", "backspin", "fast", "wide"]

const Tuning := preload("res://scripts/sim/tuning.gd")

var tuning: Tuning
var drill := "mixed"
var rng := RandomNumberGenerator.new()
var feeds := 0


func _init(p_tuning: Tuning = null, p_drill: String = "mixed", seed_value: int = 1) -> void:
	tuning = p_tuning
	drill = p_drill
	rng.seed = seed_value


## Draws and solves the next feed. Returns {kind, pos, vel, spin, target: Vector2, landing,
## ok}. Feeds whose solve fails are redrawn (at most 5 times).
func next_feed() -> Dictionary:
	var shot := {}
	for attempt in 5:
		var kind: String = drill
		if drill == "mixed":
			kind = MIXED[rng.randi() % MIXED.size()]
		var k: Dictionary = KINDS[kind]
		var vh := rng.randf_range(k.vh.x, k.vh.y)
		var top := rng.randf_range(k.top.x, k.top.y)
		var side := rng.randf_range(k.side.x, k.side.y)
		var x := rng.randf_range(k.x.x, k.x.y)
		if k.get("mirror", false) and rng.randf() < 0.5:
			x = -x
		var target := Vector2(x, rng.randf_range(k.z.x, k.z.y))
		# For a ball heading +Z, topspin is spin.x > 0; spin.y > 0 curves it toward +X.
		var spin := Vector3(top, side, 0.0)
		var s := ShotSolver.solve(tuning, ORIGIN, target, vh, spin, -3.0, 4.0)
		shot = {"kind": kind, "pos": ORIGIN, "vel": s.vel, "spin": spin, "target": target,
				"landing": s.landing, "ok": s.ok}
		if s.ok:
			break
	feeds += 1
	return shot


## Fires the next feed into sim. Returns the feed.
func feed(sim: BallSim) -> Dictionary:
	var f := next_feed()
	sim.launch(f.pos, f.vel, f.spin)
	return f


## Placeholder visual: a dark box on a stand with a gold stripe and a tube aimed at the player.
static func make_visual() -> Node3D:
	var root := Node3D.new()
	root.name = "BallMachine"
	var body_m := StandardMaterial3D.new()
	body_m.albedo_color = Color("2b2f45")
	body_m.roughness = 0.4
	body_m.metallic = 0.3
	var stripe_m := StandardMaterial3D.new()
	stripe_m.albedo_color = Color("ffcf3f")
	stripe_m.roughness = 0.5
	var tube_m := StandardMaterial3D.new()
	tube_m.albedo_color = Color("d8dbe8")
	tube_m.roughness = 0.25
	tube_m.metallic = 0.6
	var mouth := ORIGIN
	var body := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.36, 0.3, 0.34)
	body.mesh = bm
	body.material_override = body_m
	body.position = mouth + Vector3(0, -0.02, -0.3)
	root.add_child(body)
	var stripe := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(0.37, 0.04, 0.35)
	stripe.mesh = sm
	stripe.material_override = stripe_m
	stripe.position = body.position + Vector3(0, 0.08, 0)
	root.add_child(stripe)
	var hopper := MeshInstance3D.new()
	var hm := CylinderMesh.new()
	hm.top_radius = 0.17
	hm.bottom_radius = 0.1
	hm.height = 0.18
	hopper.mesh = hm
	hopper.material_override = body_m
	hopper.position = body.position + Vector3(0, 0.24, 0)
	root.add_child(hopper)
	var tube := MeshInstance3D.new()
	var tm := CylinderMesh.new()
	tm.top_radius = 0.028
	tm.bottom_radius = 0.034
	tm.height = 0.3
	tube.mesh = tm
	tube.material_override = tube_m
	tube.rotation = Vector3(deg_to_rad(90.0), 0, 0) # cylinder axis along +Z (toward the player)
	tube.position = mouth + Vector3(0, 0, -0.13)
	root.add_child(tube)
	var stand := MeshInstance3D.new()
	var stm := CylinderMesh.new()
	stm.top_radius = 0.03
	stm.bottom_radius = 0.05
	stm.height = mouth.y - 0.17
	stand.mesh = stm
	stand.material_override = body_m
	stand.position = Vector3(mouth.x, stm.height * 0.5, mouth.z - 0.3)
	root.add_child(stand)
	var foot := MeshInstance3D.new()
	var fm := CylinderMesh.new()
	fm.top_radius = 0.22
	fm.bottom_radius = 0.25
	fm.height = 0.04
	foot.mesh = fm
	foot.material_override = body_m
	foot.position = Vector3(mouth.x, 0.02, mouth.z - 0.3)
	root.add_child(foot)
	return root
