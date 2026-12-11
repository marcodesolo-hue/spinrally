extends RefCounted
## Swipe sampling (T003): a ring buffer of bat world positions with timestamps (seconds, the
## caller's clock), filled at the ball sim's substep rate (240 Hz). fit() turns the last
## window of samples into a swipe: least-squares velocity (slope of a line fit, robust to the
## staircase of 60-120 Hz trackpad events) and the turn of the path (heading change over the
## window from a quadratic fit, signed about the hitting-surface normal: > 0 = counter-clockwise
## as seen from the camera).
## Preload it: const SwipeTracker := preload("res://scripts/player/swipe_tracker.gd")

const CAPACITY := 64 ## >= 150 ms at 240 Hz

var _t := PackedFloat64Array()
var _p := PackedVector3Array()
var _head := 0 ## index of the next write
var _count := 0


func _init() -> void:
	_t.resize(CAPACITY)
	_p.resize(CAPACITY)


func clear() -> void:
	_head = 0
	_count = 0


func size() -> int:
	return _count


func add(t: float, p: Vector3) -> void:
	_t[_head] = t
	_p[_head] = p
	_head = (_head + 1) % CAPACITY
	_count = mini(_count + 1, CAPACITY)


## Adds n samples evenly spaced on the straight segment (t0, p0) -> (t1, p1), excluding the
## start (it was the previous segment's end).
func add_segment(t0: float, p0: Vector3, t1: float, p1: Vector3, n: int) -> void:
	n = maxi(1, n)
	for i in range(1, n + 1):
		var f := float(i) / n
		add(lerpf(t0, t1, f), p0.lerp(p1, f))


## Most recent sample time (or -INF when empty).
func last_time() -> float:
	if _count == 0:
		return -INF
	return _t[(_head - 1 + CAPACITY) % CAPACITY]


## Swipe over the samples with t in [t_end - window, t_end].
## Returns {vel: Vector3 (m/s), speed, turn (rad), accel: Vector3, samples: int, duration}.
## plane_n orients the turn sign. Fewer than 3 samples gives a zero swipe.
func fit(t_end: float, window: float, plane_n: Vector3) -> Dictionary:
	var ts := PackedFloat64Array()
	var ps := PackedVector3Array()
	for k in _count:
		var i := (_head - _count + k + CAPACITY) % CAPACITY
		if _t[i] >= t_end - window - 1e-6 and _t[i] <= t_end + 1e-6:
			ts.push_back(_t[i])
			ps.push_back(_p[i])
	var n := ts.size()
	var out := {"vel": Vector3.ZERO, "speed": 0.0, "turn": 0.0, "accel": Vector3.ZERO,
			"samples": n, "duration": 0.0}
	if n < 3:
		return out
	var tm := 0.0
	var pm := Vector3.ZERO
	for i in n:
		tm += ts[i]
		pm += ps[i]
	tm /= n
	pm /= n
	# Centred moments (sum tau = 0).
	var s2 := 0.0
	var s3 := 0.0
	var s4 := 0.0
	var b1 := Vector3.ZERO # sum tau (p - pm)
	var b2 := Vector3.ZERO # sum tau^2 (p - pm)
	for i in n:
		var tau := ts[i] - tm
		var t2 := tau * tau
		var dp := ps[i] - pm
		s2 += t2
		s3 += t2 * tau
		s4 += t2 * t2
		b1 += dp * tau
		b2 += dp * t2
	if s2 < 1e-12:
		return out
	var vel := b1 / s2 # least-squares slope
	# Quadratic fit p = c0 + c1 tau + c2 tau^2 on centred data (c0 eliminated with sum p - pm = 0):
	# [s2 s3; s3 s4 - s2^2/n] [c1; c2] = [b1; b2]
	var a11 := s2
	var a12 := s3
	var a22 := s4 - s2 * s2 / n
	var det := a11 * a22 - a12 * a12
	var acc := Vector3.ZERO
	if absf(det) > 1e-18:
		var c2 := (b2 * a11 - b1 * a12) / det
		acc = c2 * 2.0
	var dur := ts[n - 1] - ts[0]
	var sp := vel.length()
	var turn := 0.0
	if sp > 0.3:
		turn = plane_n.dot(vel.cross(acc)) / (sp * sp) * dur
	out.vel = vel
	out.speed = sp
	out.turn = clampf(turn, -1.5, 1.5)
	out.accel = acc
	out.duration = dur
	return out
