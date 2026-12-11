extends RefCounted
## The player's hitting surface (T003): a plane leaning toward the net, through a point
## CENTRE_UP above the table just behind the player's end line. The bat centre always lies on
## it: the cursor is ray-cast from the play camera onto the plane, so moving the cursor up
## lifts the bat and carries it toward the net. It extends beyond the table sides so wide balls
## are reachable. Pure static math, shared by the bat controller, the session and the tests.
## Preload it: const HitSurface := preload("res://scripts/player/hit_surface.gd")

const TS := preload("res://scripts/sim/table_spec.gd")

## Lean of the plane from vertical, toward the net (degrees).
const LEAN_DEG := 38.0
## Anchor: 0.22 m above the table, 0.24 m behind the player's end line.
const CENTRE := Vector3(0.0, TS.TOP_Y + 0.22, TS.HALF_L + 0.24)
## Reach of the bat centre on the plane.
const X_MIN := -1.35
const X_MAX := 1.35
## Lowest bat centre over the table, and behind the end line (where the bat can drop below
## the table top to swipe up at a low ball).
const Y_MIN := TS.TOP_Y + 0.01
const Y_MIN_BEHIND := TS.TOP_Y - 0.25
const Y_MAX := TS.TOP_Y + 0.95


## Unit normal, pointing toward the player (up and +Z). The net side is the negative side.
static func normal() -> Vector3:
	var l := deg_to_rad(LEAN_DEG)
	return Vector3(0.0, sin(l), cos(l))


## Unit in-plane direction "up the surface": up and toward the net.
static func up_dir() -> Vector3:
	var l := deg_to_rad(LEAN_DEG)
	return Vector3(0.0, cos(l), -sin(l))


## All functions take `shift`: how far (m) the whole surface is moved toward the net. The
## practice session steps the player in for short balls (PLAN 1: the body moves itself).

## The anchor point of the surface for a given shift.
static func centre(shift: float = 0.0) -> Vector3:
	return CENTRE + Vector3(0.0, 0.0, -shift)


## Signed distance of p from the plane (> 0 on the player's side, < 0 on the net side).
static func signed_distance(p: Vector3, shift: float = 0.0) -> float:
	return (p - centre(shift)).dot(normal())


## The point of the plane at lateral x and height y.
static func point_at(x: float, y: float, shift: float = 0.0) -> Vector3:
	return Vector3(x, y, CENTRE.z - shift - (y - CENTRE.y) * tan(deg_to_rad(LEAN_DEG)))


## Clamps a point of the plane into the reachable area (keeps it on the plane).
static func clamp_point(p: Vector3, shift: float = 0.0) -> Vector3:
	return point_at(clampf(p.x, X_MIN, X_MAX), clampf(p.y, y_min(shift), Y_MAX), shift)


## Lowest reachable height: below the table top only while the plane at that height is still
## behind the end line (5 cm clearance), else just above the table.
static func y_min(shift: float = 0.0) -> float:
	var y_edge := CENTRE.y + (CENTRE.z - shift - (TS.HALF_L + 0.05)) / tan(deg_to_rad(LEAN_DEG))
	return Y_MIN_BEHIND if y_edge >= Y_MIN else Y_MIN


## Ray (origin, unit dir) onto the plane, clamped to the reachable area. If the ray points away
## from the plane (cursor above the horizon) the top edge under the ray's x is used.
static func from_ray(origin: Vector3, dir: Vector3, shift: float = 0.0) -> Vector3:
	var n := normal()
	var denom := dir.dot(n)
	if absf(denom) < 1e-6:
		return point_at(clampf(origin.x, X_MIN, X_MAX), Y_MAX, shift)
	var t := (centre(shift) - origin).dot(n) / denom
	if t <= 0.0:
		return point_at(clampf(origin.x + dir.x * 10.0, X_MIN, X_MAX), Y_MAX, shift)
	return clamp_point(origin + dir * t, shift)


## In-plane coordinates of a vector (lateral u = +X, along-plane w = up_dir()).
static func to_plane(v: Vector3) -> Vector2:
	return Vector2(v.x, v.dot(up_dir()))


# ---------------------------------------------------------------- T014 auto height geometry
## In auto height mode (Tuning.height_mode) the bat is not on this plane: its centre is the
## point of the cursor ray at the bat's current height (auto_height.gd decides the height), so
## it stays under the cursor; the cursor's screen x / y become the bat's x / depth z. Reach:

## Depth range of the bat centre: 0.35 m over the table to 0.9 m behind the end line.
const AUTO_Z_NEAR := TS.HALF_L - 0.35
const AUTO_Z_FAR := TS.HALF_L + 0.9
## Height range: table - 0.2 m .. table + 0.9 m; over the table (and up to 5 cm behind the
## end line) never lower than 3 cm above the top, easing to the full range 0.3 m behind it.
const AUTO_Y_MIN := TS.TOP_Y - 0.2
const AUTO_Y_MAX := TS.TOP_Y + 0.9
const AUTO_Y_MIN_OVER := TS.TOP_Y + 0.03


## Lowest bat centre at depth z (auto mode).
static func auto_y_min(z: float) -> float:
	var f := clampf((z - (TS.HALF_L + 0.05)) / 0.25, 0.0, 1.0)
	return lerpf(AUTO_Y_MIN_OVER, AUTO_Y_MIN, f)


## Point of the ray (origin o, unit dir d) at height h. A ray that never reaches h going
## forward (above the horizon, or level) gives its point at the near depth limit.
static func ray_at_height(o: Vector3, d: Vector3, h: float) -> Vector3:
	if d.y < -1e-6:
		var t := (h - o.y) / d.y
		if t > 0.0:
			return o + d * t
	var tz := (AUTO_Z_NEAR - o.z) / d.z if absf(d.z) > 1e-6 else 10.0
	var p := o + d * maxf(tz, 0.0)
	p.y = h
	return p


## Height of the ray at depth z (the ray's vertical slice), for the ray-vs-path search.
static func ray_height_at_z(o: Vector3, d: Vector3, z: float) -> float:
	if absf(d.z) < 1e-6:
		return o.y
	return o.y + d.y * (z - o.z) / d.z


## The bat centre for a cursor ray at height h (auto mode): the ray's point at that height,
## lifted to the floor that applies at its depth (found on the ray, so it stays under the
## cursor), then clamped to the reach (only clamping leaves the cursor ray).
static func auto_point(o: Vector3, d: Vector3, h: float) -> Vector3:
	h = clampf(h, AUTO_Y_MIN, AUTO_Y_MAX)
	var p := ray_at_height(o, d, h)
	if p.y < auto_y_min(p.z):
		# f(y) = y - auto_y_min(z(y)) grows with y along a downward ray: bisect for its root.
		var lo := h
		var hi := AUTO_Y_MAX
		for i in 24:
			var mid := (lo + hi) * 0.5
			var q := ray_at_height(o, d, mid)
			if q.y < auto_y_min(q.z):
				lo = mid
			else:
				hi = mid
		p = ray_at_height(o, d, hi)
	p.x = clampf(p.x, X_MIN, X_MAX)
	p.z = clampf(p.z, AUTO_Z_NEAR, AUTO_Z_FAR)
	p.y = clampf(maxf(p.y, auto_y_min(p.z)), AUTO_Y_MIN, AUTO_Y_MAX)
	return p


## Brush point (auto mode swipes): where the cursor ray meets the T003 hitting plane (no
## step-in, not clamped). The swipe tracker records this point instead of the bat centre, so a
## stroke is read from the cursor's own motion exactly as in manual mode: cursor up through the
## ball = brushing up the plane = topspin, down = backspin, sideways = aim, a curve = sidespin,
## faster = harder. The auto height (and the depth change it causes) never enters the swipe.
static func brush_point(o: Vector3, d: Vector3) -> Vector3:
	var n := normal()
	var denom := d.dot(n)
	if absf(denom) < 1e-6:
		return o + d * 3.0
	var t := (CENTRE - o).dot(n) / denom
	if t <= 0.0:
		return o + d * 3.0
	return o + d * t


## First point where a predicted path (points/times from BallSim.predict) crosses the plane from
## the net side to the player side after bouncing on the player's half (and before a second
## bounce or the floor), within the reachable area (plus margin). require_bounce = false also
## accepts a crossing before any bounce. Returns {ok, pos, t (sim time), index} or {ok: false}.
static func find_crossing(points: PackedVector3Array, times: PackedFloat64Array, events: Array,
		margin: float = 0.1, require_bounce: bool = true, shift: float = 0.0) -> Dictionary:
	var bounce_t := INF if require_bounce else -INF
	var dead_t := INF
	var bounces := 0
	for e in events:
		if e.type == "table" and e.side == TS.SIDE_PLAYER:
			bounces += 1
			if require_bounce and bounces == 1:
				bounce_t = e.t
			else:
				dead_t = minf(dead_t, e.t)
		elif e.type == "floor":
			dead_t = minf(dead_t, e.t)
	for i in range(1, points.size()):
		if times[i] < bounce_t:
			continue
		if times[i] > dead_t:
			break
		var d0 := signed_distance(points[i - 1], shift)
		var d1 := signed_distance(points[i], shift)
		if d0 < 0.0 and d1 >= 0.0:
			var f := d0 / (d0 - d1)
			var p := points[i - 1].lerp(points[i], f)
			var t := lerpf(times[i - 1], times[i], f)
			var ok := p.x >= X_MIN - margin and p.x <= X_MAX + margin \
					and p.y >= y_min(shift) - margin and p.y <= Y_MAX + margin
			return {"ok": ok, "pos": p, "t": t, "index": i}
	return {"ok": false}
