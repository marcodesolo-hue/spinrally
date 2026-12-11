extends RefCounted
## Ball launcher at the far (opponent, -Z) end firing toward the player (+Z).
## Each preset has a speed, a spin and a target landing point on the player's half; the
## launch angles (elevation, yaw) are solved once with BallSim.predict() and cached, so the
## same preset always fires the identical ball.
## Preload it: const Launcher := preload("res://scripts/sim/launcher.gd")

const TableSpec := preload("res://scripts/sim/table_spec.gd")

## Launch point: 0.25 m above table height, 0.3 m behind the far end line.
const ORIGIN := Vector3(0.0, TableSpec.TOP_Y + 0.25, -TableSpec.HALF_L - 0.3)

## speed m/s; spin rad/s (x > 0 topspin for a +Z ball, y > 0 curves to +X);
## target = landing (x, z) on the player's half; pitch = elevation search range in degrees.
const PRESETS := {
	"flat": {"speed": 11.0, "spin": Vector3(0, 0, 0), "target": Vector2(0.20, 0.85), "pitch": Vector2(-6, 25)},
	"topspin": {"speed": 13.0, "spin": Vector3(180, 0, 0), "target": Vector2(-0.35, 0.95), "pitch": Vector2(-6, 30)},
	"backspin": {"speed": 8.5, "spin": Vector3(-120, 0, 0), "target": Vector2(0.30, 0.75), "pitch": Vector2(-6, 25)},
	"sidespin": {"speed": 10.0, "spin": Vector3(40, 130, 0), "target": Vector2(0.40, 0.90), "pitch": Vector2(-6, 25)},
	"lob": {"speed": 7.5, "spin": Vector3(60, 0, 0), "target": Vector2(0.0, 1.05), "pitch": Vector2(40, 78)},
}
const ORDER := ["flat", "topspin", "backspin", "sidespin", "lob"]

var tuning = null
var _cache := {}


func _init(p_tuning = null) -> void:
	tuning = p_tuning


## Puts the preset's ball into sim (resets the sim's time). Returns the solved shot.
func fire(sim: BallSim, preset: String) -> Dictionary:
	var shot := solve(preset)
	sim.launch(shot.pos, shot.vel, shot.spin)
	return shot


## {pos, vel, spin, pitch_deg, yaw_deg, landing: Vector2, ok: bool} for a preset (cached).
func solve(preset: String) -> Dictionary:
	if _cache.has(preset):
		return _cache[preset]
	var p: Dictionary = PRESETS[preset]
	var target: Vector2 = p.target
	var yaw := atan2(target.x - ORIGIN.x, target.y - ORIGIN.z)
	var best := {}
	for it in 5:
		var res := _solve_pitch(p.speed, p.spin, yaw, target.y, p.pitch)
		best = res
		best["yaw"] = yaw
		if not res.ok:
			break
		var miss: float = target.x - res.landing.x
		if absf(miss) < 0.005:
			break
		yaw += miss / maxf(0.5, target.y - ORIGIN.z)
	var shot := {
		"pos": ORIGIN, "vel": _dir(best.pitch, best.yaw) * float(p.speed), "spin": p.spin,
		"pitch_deg": rad_to_deg(best.pitch), "yaw_deg": rad_to_deg(best.yaw),
		"landing": best.landing, "ok": best.ok,
	}
	_cache[preset] = shot
	return shot


static func _dir(pitch: float, yaw: float) -> Vector3:
	return Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))


## Bisects the elevation so the first bounce lands at z = tz on the player's half.
func _solve_pitch(speed: float, spin: Vector3, yaw: float, tz: float, range_deg: Vector2) -> Dictionary:
	var lo := deg_to_rad(range_deg.x)
	var hi := deg_to_rad(range_deg.y)
	var f_lo := _landing(speed, spin, lo, yaw)
	var f_hi := _landing(speed, spin, hi, yaw)
	var rising: bool = f_hi.z > f_lo.z
	var mid := 0.5 * (lo + hi)
	var r := f_lo
	for i in 22:
		mid = 0.5 * (lo + hi)
		r = _landing(speed, spin, mid, yaw)
		if (r.z < tz) == rising:
			lo = mid
		else:
			hi = mid
	var ok: bool = r.side == TableSpec.SIDE_PLAYER and absf(r.z - tz) < 0.01
	return {"pitch": mid, "landing": Vector2(r.x, r.z), "ok": ok}


## First event of a launch: z of a player-half bounce, -10 for net/own-half, +10 for long.
func _landing(speed: float, spin: Vector3, pitch: float, yaw: float) -> Dictionary:
	var sim := BallSim.new(tuning)
	sim.launch(ORIGIN, _dir(pitch, yaw) * speed, spin)
	var pr := sim.predict(3.0, "any")
	if pr.events.is_empty():
		return {"z": 10.0, "x": 0.0, "side": -1}
	var ev: Dictionary = pr.events[0]
	if ev.type == "table" and ev.side == TableSpec.SIDE_PLAYER:
		return {"z": ev.pos.z, "x": ev.pos.x, "side": ev.side}
	if ev.type == "floor" and ev.pos.z > 0.0:
		return {"z": 10.0, "x": ev.pos.x, "side": -1}
	return {"z": -10.0, "x": ev.pos.x, "side": -1}
