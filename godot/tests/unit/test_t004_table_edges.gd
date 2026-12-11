extends RefCounted
## T004 item 7: the table slab's top edges, side faces, end faces and underside are collidable
## (T001 left them open, so a ball below table height passed through the table).

const TS := preload("res://scripts/sim/table_spec.gd")


## Steps a launched ball for up to t seconds; returns {events, min_z, max_y, min_x, end}.
func _run(p: Vector3, v: Vector3, t: float, w := Vector3.ZERO) -> Dictionary:
	var sim := BallSim.new()
	sim.launch(p, v, w)
	var evs: Array = []
	var min_z := INF
	var max_y := -INF
	var min_x := INF
	var n := int(t / BallSim.SUBSTEP)
	for i in n:
		evs.append_array(sim.step(BallSim.SUBSTEP))
		min_z = minf(min_z, sim.pos.z)
		max_y = maxf(max_y, sim.pos.y)
		min_x = minf(min_x, sim.pos.x)
	return {"events": evs, "min_z": min_z, "max_y": max_y, "min_x": min_x, "sim": sim}


static func _first(evs: Array, type: String) -> Dictionary:
	for e in evs:
		if e.type == type:
			return e
	return {}


static func _types(evs: Array) -> String:
	var a := []
	for e in evs:
		var s: String = e.type
		if e.has("face"):
			s += ":" + e.face
		if e.get("edge", false):
			s += ":edge"
		a.append(s)
	return ",".join(a)


func test_a_end_face(r) -> void:
	# The T001 gap: a ball 1.2 cm below the playing surface flying at the near end of the table
	# (launched 13 cm away so gravity keeps it level with the 3 cm slab when it arrives).
	var res := _run(Vector3(0.2, TS.TOP_Y - 0.012, 1.5), Vector3(0, 0, -6.0), 0.4)
	var e := _first(res.events, "table_side")
	var ok: bool = not e.is_empty() and e.face == "end" and e.vel.z > 0.0 \
			and absf(e.pos.z - (TS.HALF_L + TS.BALL_R)) < 0.002 and res.min_z > TS.HALF_L
	r.check("t004_edge_end_face", ok, "events [%s]; contact z %.4f (end face %.4f + r), vel after %s; deepest z %.4f (> %.3f = never inside the table)" % [
			_types(res.events), e.get("pos", Vector3.ZERO).z, TS.HALF_L, e.get("vel", Vector3.ZERO), res.min_z, TS.HALF_L])


func test_b_side_face(r) -> void:
	var res := _run(Vector3(0.85, TS.TOP_Y - 0.015, 0.3), Vector3(-4.0, 0, 0), 0.4)
	var e := _first(res.events, "table_side")
	var ok: bool = not e.is_empty() and e.face == "side" and e.vel.x > 0.0 and res.min_x > TS.HALF_W
	r.check("t004_edge_side_face", ok, "events [%s]; contact x %.4f, vel after %s; smallest x %.4f (> half width %.4f)" % [
			_types(res.events), e.get("pos", Vector3.ZERO).x, e.get("vel", Vector3.ZERO), res.min_x, TS.HALF_W])


func test_c_underside(r) -> void:
	var under := TS.TOP_Y - TS.TOP_THICKNESS
	var res := _run(Vector3(0.2, 0.45, 0.5), Vector3(0, 3.5, 0), 0.5)
	var e := _first(res.events, "table_side")
	var ok: bool = not e.is_empty() and e.face == "under" and e.vel.y < 0.0 \
			and res.max_y <= under - TS.BALL_R + 0.001
	r.check("t004_edge_underside", ok, "events [%s]; highest centre %.4f (underside %.3f - r = %.3f), vel after %s" % [
			_types(res.events), res.max_y, under, under - TS.BALL_R, e.get("vel", Vector3.ZERO)])


func test_d_top_edge_counts_in(r) -> void:
	# Centre 1.2 cm outside the side line: misses the flat top (1 cm margin) but clips the
	# rounded top edge -> a "table" event flagged edge (part of the playing surface: in).
	var x0 := TS.HALF_W + 0.012
	var res := _run(Vector3(x0, TS.TOP_Y + 0.3, -0.8), Vector3(0, -1.0, 0), 0.4)
	var e := _first(res.events, "table")
	var ok: bool = not e.is_empty() and e.get("edge", false) and e.side == TS.SIDE_OPPONENT \
			and e.vel.x > 0.0 and e.vel.y > 0.0
	r.check("t004_edge_top_edge_in", ok, "events [%s]; contact %s side %s, vel after %s (kicked outward and up)" % [
			_types(res.events), e.get("pos", Vector3.ZERO), e.get("side", -1), e.get("vel", Vector3.ZERO)])
	# Same drop on the flat surface: an ordinary bounce, no edge flag (regression).
	var flat := _run(Vector3(0.5, TS.TOP_Y + 0.3, -0.8), Vector3(0, -1.0, 0), 0.3)
	var f := _first(flat.events, "table")
	r.check("t004_edge_flat_unchanged", not f.is_empty() and not f.get("edge", false) and absf(f.vel.x) < 1e-6,
			"flat drop events [%s], vel after %s" % [_types(flat.events), f.get("vel", Vector3.ZERO)])


func test_e_negatives(r) -> void:
	# Below the slab (legs are not modelled) and beside it: no table contact at all.
	var below := _run(Vector3(0.0, 0.45, 2.5), Vector3(0, 0, -7.0), 0.7)
	var beside := _run(Vector3(TS.HALF_W + TS.BALL_R + 0.005, TS.TOP_Y + 0.2, 0.3), Vector3(0, -1.0, 0), 0.6)
	var nb := 0
	for e in below.events + beside.events:
		if e.type in ["table", "table_side"]:
			nb += 1
	r.check("t004_edge_negative_clear_misses", nb == 0,
			"under the slab: [%s]; falling 5 mm clear of the side: [%s]; table contacts %d (want 0)" % [
			_types(below.events), _types(beside.events), nb])
	# A ball rolling off the side line slides round the edge without a bounce event.
	var sim := BallSim.new()
	sim.launch(Vector3(TS.HALF_W - 0.05, TS.TOP_Y + TS.BALL_R, 0.4), Vector3(0.6, 0, 0))
	sim.resting_on = "table"
	var evs: Array = []
	for i in 240:
		evs.append_array(sim.step(BallSim.SUBSTEP))
	var edge_hits := 0
	for e in evs:
		if e.type in ["table", "table_side"]:
			edge_hits += 1
	r.check("t004_edge_roll_off_no_event", edge_hits == 0,
			"rolled off the side at 0.6 m/s: events [%s], ball at %s" % [_types(evs), sim.pos])
