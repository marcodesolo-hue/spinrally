extends RefCounted
## Placeholder opponent for T004 (the real AI is T005): a "wall" that returns every ball that
## bounces on its half to a random spot on the player's half, and serves with some variety.
## Pure logic (seeded RNG, deterministic). It plays from a hitting surface mirrored from the
## player's (HitSurface, leaning toward the net behind the far end line); the match session
## arms the sim's swept bat at the predicted crossing, so the return goes through the same
## contact path and referee as the player's strokes. The bat drawn for it is a floating bat
## only (AGENTS.md rule 11), see opponent_bat.gd.
## Preload it: const WallBot := preload("res://scripts/match/wall_bot.gd")

const TS := preload("res://scripts/sim/table_spec.gd")
const HitSurface := preload("res://scripts/player/hit_surface.gd")
const ShotSolver := preload("res://scripts/player/shot_solver.gd")
const Tuning := preload("res://scripts/sim/tuning.gd")

## Serve kinds: horizontal speed is solved inside the kind's "vh" bracket (m/s; the second
## bounce is not monotonic in speed over the full range: slow serves arc over the net, medium
## ones with a first bounce near the net hit it; from an 18 cm contact a short serve needs its
## first bounce near its own end line and a moderate speed);
## topspin range (rad/s, - = backspin), sidespin range, first-bounce depth on its own half (m
## from the net), target x and z on the player's half.
const SERVES := {
	"short_back": {"vh": Vector2(4.0, 8.0), "top": Vector2(-90, -50), "side": Vector2(-20, 20), "first": Vector2(1.0, 1.2), "x": Vector2(-0.35, 0.35), "z": Vector2(0.4, 0.6)},
	"long_top": {"vh": Vector2(4.0, 9.5), "top": Vector2(60, 110), "side": Vector2(-20, 20), "first": Vector2(0.85, 1.05), "x": Vector2(-0.5, 0.5), "z": Vector2(0.95, 1.2)},
	"side": {"vh": Vector2(4.0, 8.5), "top": Vector2(0, 40), "side": Vector2(60, 100), "first": Vector2(0.95, 1.15), "x": Vector2(-0.55, 0.55), "z": Vector2(0.7, 1.0), "mirror_side": true},
	"fast_wide": {"vh": Vector2(4.5, 9.5), "top": Vector2(40, 90), "side": Vector2(-30, 30), "first": Vector2(0.9, 1.05), "x": Vector2(0.45, 0.6), "z": Vector2(0.9, 1.15), "mirror_x": true},
}
const SERVE_ORDER := ["short_back", "long_top", "side", "fast_wide"]
## Serve contact: 0.18 m above the table, 0.12 m behind the far end line.
const SERVE_Y := TS.TOP_Y + 0.18
const SERVE_Z := -TS.HALF_L - 0.12
## Furthest step-in (m toward the net) for short balls.
const MAX_SHIFT := 1.0

var tuning: Tuning
var rng := RandomNumberGenerator.new()
var returns := 0
var serves := 0
## Next serve position (x varies per serve).
var serve_pos := Vector3(0.25, SERVE_Y, SERVE_Z)


func _init(p_tuning: Tuning = null, seed_value: int = 1) -> void:
	tuning = p_tuning if p_tuning != null else Tuning.new()
	rng.seed = seed_value
	_draw_serve_pos()


## Unit normal of the bot's hitting surface (toward the bot: up and -Z).
static func normal() -> Vector3:
	var n := HitSurface.normal()
	return Vector3(n.x, n.y, -n.z)


static func _mirror(p: Vector3) -> Vector3:
	return Vector3(p.x, p.y, -p.z)


## Where the ball in sim will cross the bot's surface after bouncing on its half (before a
## second bounce or the floor). Like the player, the bot steps in for short balls: the
## surface moves toward the net in 0.1 m steps up to MAX_SHIFT until a crossing at a playable
## height is found. Returns {ok, pos, t (sim time), shift}. The wall reaches any crossing
## within 1 m of the player's reach area (mirrored), so it returns every ball that bounces in.
static func plan_return(sim: BallSim, max_t: float = 2.0) -> Dictionary:
	var pr := sim.predict(max_t)
	var pts := PackedVector3Array()
	for p in pr.points:
		pts.push_back(_mirror(p))
	var evs: Array = []
	for e in pr.events:
		var m: Dictionary = e.duplicate()
		if m.has("side"):
			m.side = 1 - int(m.side)
		evs.append(m)
	var k := 0.0
	while k <= MAX_SHIFT + 1e-6:
		var c := HitSurface.find_crossing(pts, pr.times, evs, 1.0, true, k)
		if c.get("ok", false) and c.pos.y >= TS.TOP_Y + 0.04:
			return {"ok": true, "pos": _mirror(c.pos), "t": c.t, "shift": k}
		k += 0.1
	return {"ok": false}


## The outgoing ball for a contact: a random spot on the player's half at a random pace and
## spin, solved through the sim. Returns {vel, spin, target, landing, ok}.
func return_shot(contact: Dictionary) -> Dictionary:
	var p: Vector3 = contact.pos
	var best := {}
	for attempt in 4:
		var target := Vector2(rng.randf_range(-0.6, 0.6), rng.randf_range(0.45, 1.15))
		var vh := rng.randf_range(tuning.bot_speed_min, tuning.bot_speed_max)
		var top := rng.randf_range(-40.0, 150.0)
		var side := rng.randf_range(-40.0, 40.0)
		var d := Vector2(target.x - p.x, target.y - p.z).normalized()
		var spin := Vector3.UP.cross(Vector3(d.x, 0.0, d.y)) * top + Vector3(0.0, side, 0.0)
		var s := ShotSolver.solve(tuning, p, target, vh, spin)
		best = {"vel": s.vel, "spin": spin, "target": target, "landing": s.landing,
				"ok": s.type == "table" and ShotSolver.lands_in(s.landing, TS.SIDE_PLAYER)}
		if best.ok:
			break
	returns += 1
	return best


## Draws and solves the next serve (kind in rotation with random details). Returns
## {kind, pos, vel, spin, first, landing, ok}. Up to 4 redraws if the solve fails.
func next_serve() -> Dictionary:
	var out := {}
	var kind: String = SERVE_ORDER[serves % SERVE_ORDER.size()]
	if rng.randf() < 0.35:
		kind = SERVE_ORDER[rng.randi() % SERVE_ORDER.size()]
	for attempt in 4:
		var k: Dictionary = SERVES[kind]
		var p := serve_pos
		var x := rng.randf_range(k.x.x, k.x.y)
		if k.get("mirror_x", false) and rng.randf() < 0.5:
			x = -x
		var target := Vector2(x, rng.randf_range(k.z.x, k.z.y))
		var top := rng.randf_range(k.top.x, k.top.y)
		var side := rng.randf_range(k.side.x, k.side.y)
		if k.get("mirror_side", false) and rng.randf() < 0.5:
			side = -side
		var d := Vector2(target.x - p.x, target.y - p.z).normalized()
		var spin := Vector3.UP.cross(Vector3(d.x, 0.0, d.y)) * top + Vector3(0.0, side, 0.0)
		var first_z := -rng.randf_range(k.first.x, k.first.y)
		var s := ShotSolver.solve_serve(tuning, p, first_z, target, spin, k.vh.x, k.vh.y)
		out = {"kind": kind, "pos": p, "vel": s.vel, "spin": spin, "first": s.first,
				"landing": s.landing, "ok": s.ok, "target": target}
		if s.ok:
			break
		kind = SERVE_ORDER[rng.randi() % SERVE_ORDER.size()]
	serves += 1
	return out


## Picks where the next serve is struck from (called after each serve).
func _draw_serve_pos() -> void:
	serve_pos = Vector3(rng.randf_range(-0.45, 0.45), SERVE_Y, SERVE_Z)


func advance_serve_pos() -> void:
	_draw_serve_pos()
