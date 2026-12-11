extends RefCounted
## Swing calibration maths (T009). The calibration screen records the cursor while the player
## swings three times, finds each swing's peak speed (px/s over a SWIPE_WINDOW like the game's
## swipe fit), converts it to bat speed in the hitting plane (m/s) through the play camera's
## cursor -> hitting-surface mapping, and sets Tuning.swipe_full_speed so the player's typical
## (median) swing gives MEDIUM_POWER, i.e. a medium drive:
##   power = (speed - block_speed) / (swipe_full_speed - block_speed)        (stroke_model.gd)
##   swipe_full_speed = block_speed + (typical - block_speed) / MEDIUM_POWER
## clamped to [MIN_FULL, MAX_FULL]; monotonic (non-decreasing) in the measured speeds.
## Preload it: const CalibrationMath := preload("res://scripts/ui/calibration_math.gd")

const HitSurface := preload("res://scripts/player/hit_surface.gd")
const PlayCameraScript := preload("res://scripts/view/play_camera.gd")

const MEDIUM_POWER := 0.6
const MIN_FULL := 2.5
const MAX_FULL := 12.0
## Speed window (s) for the peak, as the game's swipe fit (Tuning.swipe_window ~ 0.075 s).
const SWIPE_WINDOW := 0.06
## A swing starts above START_PX px/s and ends after END_HOLD s below END_PX (or no motion);
## swings with a peak under MIN_PEAK_PX are ignored (drift, not a swing).
const START_PX := 500.0
const END_PX := 150.0
const END_HOLD := 0.12
const MIN_PEAK_PX := 700.0


## swipe_full_speed for measured bat speeds (m/s). Empty -> the default 5.0.
static func full_speed_for(speeds: Array, block_speed: float = 0.6, default_full: float = 5.0) -> float:
	if speeds.is_empty():
		return default_full
	var typical := median(speeds)
	var full := block_speed + maxf(0.0, typical - block_speed) / MEDIUM_POWER
	return clampf(full, MIN_FULL, MAX_FULL)


static func median(values: Array) -> float:
	var s := values.duplicate()
	s.sort()
	var n := s.size()
	if n == 0:
		return 0.0
	if n % 2 == 1:
		return float(s[n / 2])
	return 0.5 * (float(s[n / 2 - 1]) + float(s[n / 2]))


## Peak speed (px/s) of a sampled path: the largest distance / time over spans of at least
## SWIPE_WINDOW. samples = [[t (s), Vector2 position], ...] in time order.
static func peak_px_speed(samples: Array) -> float:
	var best := 0.0
	var j := 0
	for i in samples.size():
		var t: float = samples[i][0]
		while j < i and t - float(samples[j + 1][0]) >= SWIPE_WINDOW:
			j += 1
		var dt: float = t - float(samples[j][0])
		if dt >= SWIPE_WINDOW * 0.5:
			best = maxf(best, (samples[i][1] as Vector2).distance_to(samples[j][1]) / dt)
	return best


## Metres of bat travel in the hitting plane per pixel of cursor travel near the bat's usual
## spot (60 % across, 72 % down), for the play camera (play_camera.gd defaults) at viewport
## size vs and the cursor sensitivity (the cursor is scaled about the screen centre).
static func metres_per_px(vs: Vector2, sensitivity: float = 1.0) -> float:
	var cam = PlayCameraScript.new()
	var eye: Vector3 = cam.eye
	var target: Vector3 = cam.target
	var fov: float = cam.fov_deg
	cam.free()
	var basis := Basis.looking_at(target - eye, Vector3.UP)
	var p0 := vs * Vector2(0.6, 0.72)
	var d := 40.0
	var a := _surface(p0, vs, eye, basis, fov, sensitivity)
	var bx := _surface(p0 + Vector2(d, 0), vs, eye, basis, fov, sensitivity)
	var by := _surface(p0 + Vector2(0, -d), vs, eye, basis, fov, sensitivity)
	return 0.5 * (a.distance_to(bx) + a.distance_to(by)) / d


static func _surface(sp: Vector2, vs: Vector2, eye: Vector3, basis: Basis, fov_deg: float, sens: float) -> Vector3:
	var mid := vs * 0.5
	var c := mid + (sp - mid) * sens
	var t := tan(deg_to_rad(fov_deg) * 0.5)
	var ndc := Vector2(2.0 * c.x / vs.x - 1.0, 1.0 - 2.0 * c.y / vs.y)
	var dir := basis * Vector3(ndc.x * t * vs.x / vs.y, ndc.y * t, -1.0)
	return HitSurface.from_ray(eye, dir.normalized(), 0.0)
