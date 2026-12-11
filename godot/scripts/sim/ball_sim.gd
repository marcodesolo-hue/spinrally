class_name BallSim
extends RefCounted
## Deterministic table-tennis ball simulation (PLAN.md section 4). Pure GDScript, no Godot
## physics bodies. Fixed substep 1/240 s independent of the caller's frame time.
##
## State: pos, vel (m, m/s) and spin (angular velocity, rad/s, right-handed about each axis).
## For a ball travelling +Z (toward the player), topspin is spin.x > 0, backspin spin.x < 0;
## spin.y > 0 curves a +Z ball toward +X (Magnus a = k w x v).
##
## step(dt) returns the events of the substeps it ran, as dictionaries:
##   {type: "table", side: 0|1, pos: Vector3, vel: Vector3, t: float}
##       (edge: true when the ball clipped the rounded top edge: part of the playing surface)
##   {type: "table_side", face: "side"|"end"|"under", pos, vel, t}   (T004: the slab's side
##       faces, end faces and underside; not the playing surface, so a hit there is out)
##   {type: "net", part: "body"|"tape", pos, vel, t}
##   {type: "floor", pos, vel, t}
##   {type: "paddle", pos, vel, t}                       (from apply_paddle_hit)
## pos is the ball centre at contact, vel the velocity just after it, t the sim time.

const TableSpec := preload("res://scripts/sim/table_spec.gd")
const Tuning := preload("res://scripts/sim/tuning.gd")

const SUBSTEP := 1.0 / 240.0
const G := 9.81
const R := TableSpec.BALL_R
const I_FACTOR := 1.5 ## m R^2 / I for a thin spherical shell (I = 2/3 m R^2)
const EPS := 1e-9
## Contact tolerance: Vector3 is single precision, so a ball placed exactly on the table can
## read a few 1e-8 m below the contact height. Crossings are tested against top - CONTACT_EPS.
const CONTACT_EPS := 1e-4

const DEFAULT_RUBBER := {
	"restitution": 0.85, ## normal restitution against the blade
	"friction": 0.9, ## tacky rubber grip
	"tangential_restitution": 0.45, ## rubber flicks the slip back (spin generation)
}

var pos := Vector3.ZERO
var vel := Vector3.ZERO
var spin := Vector3.ZERO
var tuning: Tuning
## Substeps run since the last launch(); sim time = ticks * SUBSTEP.
var ticks := 0
## "", "table" or "floor": the surface the ball rests/rolls on.
var resting_on := ""

var _prev_pos := Vector3.ZERO
var _accum := 0.0

## ---- Swept bat contact (T003) ----
## While paddle_armed, every substep tests the ball's swept path against the bat's swept path:
## the contact region is a disc on the hitting surface (unit paddle_normal) of radius
## paddle_radius (ball centre to blade centre, in plane) and half-thickness paddle_half_depth
## (along the normal). The bat moves from its previous pose to the pose given with
## paddle_target() linearly across the substeps of the next step() call, so a fast swipe cannot
## tunnel through the ball. On contact the ball is put at the contact point and
## on_paddle_contact.call(self, contact) decides the outgoing ball (it sets vel/spin and
## usually disarms); contact = {pos, vel, spin, bat_pos, offset, frame_frac, t}. A "paddle"
## event is reported. predict() copies are never armed.
var paddle_armed := false
var paddle_radius := 0.16
var paddle_half_depth := 0.05
var paddle_normal := Vector3(0.0, 0.0, 1.0)
var on_paddle_contact: Callable
var _pad_pos := Vector3(0.0, -10.0, 0.0) ## bat centre at the current sim time
var _pad_goal := Vector3(0.0, -10.0, 0.0)
var _pad_a := Vector3(0.0, -10.0, 0.0) ## bat centre at the start / end of the running substep
var _pad_b := Vector3(0.0, -10.0, 0.0)
var _frame_frac := 0.0
var _pad_frac_span := 1.0


func _init(p_tuning: Tuning = null) -> void:
	tuning = p_tuning if p_tuning != null else Tuning.new()


## Puts the ball in a new state and resets time, interpolation and contact.
func launch(p: Vector3, v: Vector3, w: Vector3 = Vector3.ZERO) -> void:
	pos = p
	vel = v
	spin = w
	_prev_pos = p
	_accum = 0.0
	ticks = 0
	resting_on = ""


func get_time() -> float:
	return ticks * SUBSTEP


## Advances by a frame of dt real seconds (scaled by tuning.speed_scale) in fixed substeps.
func step(dt: float) -> Array:
	var events: Array = []
	_accum += dt * tuning.speed_scale
	# Substeps this call will run, so the bat can be spread evenly across them.
	var n := 0
	var a := _accum
	while a >= SUBSTEP - EPS:
		a -= SUBSTEP
		n += 1
	var pad_from := _pad_pos
	var i := 0
	while _accum >= SUBSTEP - EPS:
		_accum -= SUBSTEP
		_prev_pos = pos
		i += 1
		_pad_a = pad_from.lerp(_pad_goal, float(i - 1) / n)
		_pad_b = pad_from.lerp(_pad_goal, float(i) / n)
		_frame_frac = float(i - 1) / n
		_pad_frac_span = 1.0 / n
		_substep(events)
	if n > 0:
		_pad_pos = _pad_goal
	if _accum < 0.0:
		_accum = 0.0
	return events


## Where the bat centre will be at the end of the next step() call (see paddle_armed).
func paddle_target(p: Vector3) -> void:
	_pad_goal = p


## Puts the bat at p now, without a swept path from its previous pose.
func paddle_teleport(p: Vector3) -> void:
	_pad_pos = p
	_pad_goal = p


## Ball position for rendering, interpolated between the last two substeps.
func get_render_position() -> Vector3:
	return _prev_pos.lerp(pos, clampf(_accum / SUBSTEP, 0.0, 1.0))


## Copy of this sim (state, tuning reference, time), for prediction.
func duplicate_sim() -> BallSim:
	var c := BallSim.new(tuning)
	c.pos = pos
	c.vel = vel
	c.spin = spin
	c.ticks = ticks
	c.resting_on = resting_on
	c._prev_pos = _prev_pos
	return c


## Simulates up to max_t seconds ahead without touching this sim. Returns
## {points: PackedVector3Array (ball centre after each substep), times: PackedFloat64Array
##  (sim time of each point), events: Array (as step()), end_pos, end_vel, end_spin}.
## stop_on: optional event type ("table", "net", "floor", or "any"); prediction ends at the
## first such event.
func predict(max_t: float, stop_on: String = "") -> Dictionary:
	var c := duplicate_sim()
	var points := PackedVector3Array()
	var times := PackedFloat64Array()
	var events: Array = []
	var n := int(ceil(max_t / SUBSTEP - EPS))
	var stopped := false
	for i in n:
		var before := events.size()
		c._substep(events)
		points.push_back(c.pos)
		times.push_back(c.get_time())
		if stop_on != "":
			for k in range(before, events.size()):
				if stop_on == "any" or events[k].type == stop_on:
					stopped = true
		if stopped:
			break
	return {
		"points": points, "times": times, "events": events,
		"end_pos": c.pos, "end_vel": c.vel, "end_spin": c.spin,
	}


## Placeholder paddle contact (T003 replaces the stroke model). The blade is a plane through
## paddle_pos with unit normal paddle_normal moving at paddle_vel. Outgoing ball: relative
## velocity reflected along the normal with the rubber's restitution, tangential slip reduced
## by rubber friction, which also changes the spin. Returns the events (one "paddle" event) or
## an empty array if the ball is already separating from the blade.
func apply_paddle_hit(paddle_pos: Vector3, paddle_normal: Vector3, paddle_vel: Vector3,
		rubber_params: Dictionary = DEFAULT_RUBBER) -> Array:
	var n := paddle_normal.normalized()
	if (vel - paddle_vel).dot(n) >= 0.0:
		return []
	var e: float = rubber_params.get("restitution", DEFAULT_RUBBER.restitution)
	var mu: float = rubber_params.get("friction", DEFAULT_RUBBER.friction)
	var et: float = rubber_params.get("tangential_restitution", DEFAULT_RUBBER.tangential_restitution)
	# Put the ball just on the blade's front face so it cannot be hit again from inside.
	var d := (pos - paddle_pos).dot(n)
	pos += n * (R + 0.002 - d)
	_prev_pos = pos
	_impact(n, paddle_vel, e, mu, et, 0.0)
	resting_on = ""
	return [_event("paddle", pos)]


# ---------------------------------------------------------------- internals

func _event(type: String, at: Vector3) -> Dictionary:
	return {"type": type, "pos": at, "vel": vel, "t": get_time()}


func _substep(events: Array) -> void:
	ticks += 1
	var h := SUBSTEP
	var p0 := pos
	if resting_on != "":
		_roll(h, p0, events)
		return
	var s := vel.length()
	var acc := Vector3(0.0, -G * tuning.gravity_scale, 0.0) - vel * (tuning.drag * s) \
			+ spin.cross(vel) * tuning.magnus
	vel += acc * h
	spin *= 1.0 - tuning.spin_decay * h
	pos += vel * h
	if paddle_armed and _paddle(p0, events):
		return
	if _net(p0, events):
		return
	if _table(p0, events):
		return
	if _table_body(p0, events):
		return
	_floor(events)


## Resting contact: no gravity, no bounce; rolling deceleration; falls off the table edge.
func _roll(h: float, p0: Vector3, events: Array) -> void:
	vel.y = 0.0
	var hv := Vector2(vel.x, vel.z)
	var sp := hv.length()
	if sp > 0.0:
		var ns := maxf(0.0, sp - tuning.rolling_decel * h)
		hv *= ns / sp
		vel = Vector3(hv.x, 0.0, hv.y)
	spin *= 1.0 - tuning.spin_decay * h
	pos += vel * h
	if resting_on == "table":
		pos.y = TableSpec.TOP_Y + R
		if not TableSpec.on_table(pos.x, pos.z):
			resting_on = ""
		else:
			_net(p0, events)
	else:
		pos.y = R


## Table top bounce on the flat playing surface (the slab's edges and faces: _table_body).
func _table(p0: Vector3, events: Array) -> bool:
	var top := TableSpec.TOP_Y + R
	if not (p0.y >= top - CONTACT_EPS and pos.y < top and vel.y < 0.0):
		return false
	var f := clampf((p0.y - top) / (p0.y - pos.y), 0.0, 1.0)
	var c := p0.lerp(pos, f)
	if not TableSpec.on_table(c.x, c.z, R * 0.5):
		return false
	pos = Vector3(c.x, top, c.z)
	if -vel.y < tuning.rest_speed:
		vel.y = 0.0
		resting_on = "table"
		return true
	_impact(Vector3.UP, Vector3.ZERO, tuning.restitution, tuning.table_friction, 0.0,
			tuning.table_spin_kick)
	var ev := _event("table", pos)
	ev["side"] = TableSpec.side_of_z(c.z)
	events.append(ev)
	return true


## Distance from p to the table slab (a box: the playing surface on top, TOP_THICKNESS deep)
## and the closest point of the slab. Returns [closest: Vector3, distance: float].
static func _slab_closest(p: Vector3) -> Array:
	var q := Vector3(clampf(p.x, -TableSpec.HALF_W, TableSpec.HALF_W),
			clampf(p.y, TableSpec.TOP_Y - TableSpec.TOP_THICKNESS, TableSpec.TOP_Y),
			clampf(p.z, -TableSpec.HALF_L, TableSpec.HALF_L))
	return [q, p.distance_to(q)]


## T004: the rest of the table slab (T001 left it non-collidable, so a ball below table height
## passed through): its rounded top edges, side faces, end faces and underside, as a box with a
## sphere swept along the substep (sub-sampled every 4 mm, then bisected). A contact whose
## centre is at or above the playing surface is the top edge: a "table" event with edge = true
## (counts as in). Below it the ball hit a face: a "table_side" event (out). Normal speeds under
## rest_speed slide along the slab without an event (a ball rolling off the edge).
func _table_body(p0: Vector3, events: Array) -> bool:
	var lo := Vector3(-TableSpec.HALF_W, TableSpec.TOP_Y - TableSpec.TOP_THICKNESS, -TableSpec.HALF_L) - Vector3.ONE * R
	var hi := Vector3(TableSpec.HALF_W, TableSpec.TOP_Y, TableSpec.HALF_L) + Vector3.ONE * R
	var smin := Vector3(minf(p0.x, pos.x), minf(p0.y, pos.y), minf(p0.z, pos.z))
	var smax := Vector3(maxf(p0.x, pos.x), maxf(p0.y, pos.y), maxf(p0.z, pos.z))
	if smin.x > hi.x or smax.x < lo.x or smin.y > hi.y or smax.y < lo.y \
			or smin.z > hi.z or smax.z < lo.z:
		return false
	if _slab_closest(p0)[1] < R - 1e-6:
		return false # started inside (spawned there): leave it to the other surfaces
	var seg := pos - p0
	var k := maxi(1, int(ceil(seg.length() / 0.004)))
	var f_out := 0.0
	var f_in := -1.0
	for i in range(1, k + 1):
		var f := float(i) / k
		if _slab_closest(p0 + seg * f)[1] < R:
			f_in = f
			break
		f_out = f
	if f_in < 0.0:
		return false
	for it in 12:
		var fm := 0.5 * (f_out + f_in)
		if _slab_closest(p0 + seg * fm)[1] < R:
			f_in = fm
		else:
			f_out = fm
	var c := p0 + seg * f_out
	var cq: Array = _slab_closest(c)
	var q: Vector3 = cq[0]
	var n := c - q
	if n.length() < 1e-9:
		return false
	n = n.normalized()
	if vel.dot(n) >= 0.0:
		return false # leaving the slab
	pos = c
	if -vel.dot(n) < tuning.rest_speed:
		vel -= n * vel.dot(n)
		return true
	_impact(n, Vector3.ZERO, tuning.restitution, tuning.table_friction, 0.0, 0.0)
	resting_on = ""
	if c.y >= TableSpec.TOP_Y - 1e-4:
		var ev := _event("table", c)
		ev["side"] = TableSpec.side_of_z(c.z)
		ev["edge"] = true
		events.append(ev)
	else:
		var face := "under"
		if q.y > TableSpec.TOP_Y - TableSpec.TOP_THICKNESS + 1e-5:
			face = "side" if absf(q.x) >= TableSpec.HALF_W - 1e-5 and absf(n.x) >= absf(n.z) else "end"
		var ev := _event("table_side", c)
		ev["face"] = face
		events.append(ev)
	return true


func _floor(events: Array) -> void:
	if not (pos.y < R and vel.y < 0.0):
		return
	pos.y = R
	if -vel.y < tuning.rest_speed:
		vel.y = 0.0
		resting_on = "floor"
		return
	_impact(Vector3.UP, Vector3.ZERO, tuning.floor_restitution, tuning.floor_friction, 0.0, 0.0)
	events.append(_event("floor", pos))


## Swept ball vs swept bat disc over the running substep (see paddle_armed). Returns true on
## contact (the handler has then set the outgoing ball).
func _paddle(p0: Vector3, events: Array) -> bool:
	var n := paddle_normal
	var r0 := p0 - _pad_a
	var d := (pos - _pad_b) - r0
	# Along the normal: |n.r0 + t n.d| <= h.
	var h := paddle_half_depth
	var f0 := n.dot(r0)
	var fd := n.dot(d)
	var t_lo := 0.0
	var t_hi := 1.0
	if absf(fd) < 1e-12:
		if absf(f0) > h:
			return false
	else:
		var ta := (-h - f0) / fd
		var tb := (h - f0) / fd
		t_lo = maxf(t_lo, minf(ta, tb))
		t_hi = minf(t_hi, maxf(ta, tb))
		if t_lo > t_hi:
			return false
	# In plane: |q0 + t qd| <= R.
	var q0 := r0 - n * f0
	var qd := d - n * fd
	var rr := paddle_radius
	var qa := qd.dot(qd)
	var qb := 2.0 * q0.dot(qd)
	var qc := q0.dot(q0) - rr * rr
	if qa < 1e-14:
		if qc > 0.0:
			return false
	else:
		var disc := qb * qb - 4.0 * qa * qc
		if disc < 0.0:
			return false
		var sq := sqrt(disc)
		t_lo = maxf(t_lo, (-qb - sq) / (2.0 * qa))
		t_hi = minf(t_hi, (-qb + sq) / (2.0 * qa))
		if t_lo > t_hi:
			return false
	var t := t_lo
	pos = p0.lerp(pos, t)
	var bat := _pad_a.lerp(_pad_b, t)
	var rel := pos - bat
	var contact := {
		"pos": pos, "vel": vel, "spin": spin, "bat_pos": bat,
		"offset": (rel - n * n.dot(rel)).length(),
		"frame_frac": _frame_frac + t * _pad_frac_span, "t": get_time() - SUBSTEP * (1.0 - t),
	}
	paddle_armed = false
	if on_paddle_contact.is_valid():
		on_paddle_contact.call(self, contact)
	resting_on = ""
	events.append(_event("paddle", pos))
	return true


## Net: a tape cord along X at (y = NET_TOP_Y, z = 0) and a thin body below it.
func _net(p0: Vector3, events: Array) -> bool:
	var cy := TableSpec.NET_TOP_Y
	var d := pos - p0
	# Swept sphere against the tape line (distance in the YZ plane).
	var oy := p0.y - cy
	var oz := p0.z
	var a := d.y * d.y + d.z * d.z
	if a > 1e-14:
		var b := 2.0 * (oy * d.y + oz * d.z)
		var c := oy * oy + oz * oz - R * R
		var disc := b * b - 4.0 * a * c
		if c > 0.0 and disc >= 0.0:
			var t := (-b - sqrt(disc)) / (2.0 * a)
			if t >= 0.0 and t <= 1.0:
				var cp := p0.lerp(pos, t)
				if absf(cp.x) < TableSpec.NET_HALF_W:
					var n := Vector3(0.0, cp.y - cy, cp.z).normalized()
					pos = cp
					_impact(n, Vector3.ZERO, tuning.tape_restitution, tuning.tape_friction, 0.0, 0.0)
					var ev := _event("net", pos)
					ev["part"] = "tape"
					events.append(ev)
					return true
	# Net body: the ball surface reaching the plane z = 0 below the tape.
	var dir := signf(d.z)
	if dir == 0.0:
		return false
	var plane := -dir * R # the ball centre's contact plane on the approach side
	if (p0.z - plane) * dir < 0.0 and (pos.z - plane) * dir >= 0.0:
		var f := (plane - p0.z) / d.z
		var hit := p0 + d * f
		if hit.y < cy and hit.y > TableSpec.TOP_Y and absf(hit.x) < TableSpec.NET_HALF_W:
			pos = Vector3(hit.x, hit.y, plane - dir * 0.002)
			vel = Vector3(vel.x * tuning.net_keep_tangent, vel.y * tuning.net_keep_tangent,
					-vel.z * tuning.net_keep_normal)
			spin *= tuning.net_keep_spin
			resting_on = ""
			var ev := _event("net", pos)
			ev["part"] = "body"
			events.append(ev)
			return true
	return false


## Impulse against a surface with outward normal n moving at vs. Restitution e on the normal
## part; Coulomb friction mu on the contact-point slip (with tangential restitution et), which
## couples spin and velocity. spin_kick adds the arcade table kick (see Tuning).
func _impact(n: Vector3, vs: Vector3, e: float, mu: float, et: float, spin_kick: float) -> void:
	var vr := vel - vs
	var vn := vr.dot(n)
	if vn >= 0.0:
		return
	var rc := -n * R
	var spin_slip := spin.cross(rc)
	var u := (vr - n * vn) + spin_slip
	var jn := -(1.0 + e) * vn
	var dv := n * jn
	var jt_vec := Vector3.ZERO
	var us := u.length()
	if us > 1e-9:
		var jt := minf((1.0 + et) * us / (1.0 + I_FACTOR), mu * jn)
		jt_vec = -u / us * jt
	if spin_kick > 0.0:
		var ss := spin_slip - n * spin_slip.dot(n)
		jt_vec -= ss * spin_kick
	dv += jt_vec
	spin += rc.cross(jt_vec) * (I_FACTOR / (R * R))
	vel += dv
