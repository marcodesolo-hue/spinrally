extends RefCounted
## Self-contained rally runner for the AI (T005): one BallSim, a player per half (AiPlayer, or
## null for a half with no bat), the swept-contact arming and a compact rules check, so AI
## rallies, games and return tests run headless and the demo scene can play the same logic in
## real time. The live match (T004's MatchSession / RallyReferee) wires the AI in T012; this
## file only exists so T005 can be tested on its own.
##
## Rules checked (subset of the T004 referee, same ITTF meaning):
##   serve: own half first, then the receiver's half; net touch then good = let (counted, play
##   on); a toss the server never strikes = serve_miss.
##   rally: the stroke must land on the other half (net / own_half / long / wide otherwise);
##   after a good bounce the receiver must strike before a second bounce or the floor
##   (unreachable / missed / left otherwise: see receiver_failure()).
## Usage per frame (the demo): begin_point(server); then tick(dt) until it returns a result.
## Headless: play_point(server), play_game(first_server), run_shot(...).
## Preload it: const AiRally := preload("res://scripts/ai/ai_rally.gd")

const TS := preload("res://scripts/sim/table_spec.gd")
const Tuning := preload("res://scripts/sim/tuning.gd")
const AiPlayer := preload("res://scripts/ai/ai_player.gd")

## Longest point (s) before it is called (ball stuck / rolling).
const MAX_POINT_T := 90.0
const QUIET_T := 3.0

var tuning: Tuning
var sim: BallSim
## players[side]: AiPlayer or null.
var players: Array = [null, null]
var clock := 0.0
## Fixed headless frame.
var dt := 1.0 / 120.0

## ---- point state ----
var state := "idle" ## "idle", "toss", "play", "over"
var server := 0
var hitter := -1
var armed := -1
var serve_stroke := false
var own_bounced := false
var good_bounce := false
var net_touch := false
var strokes := 0
var lets := 0
var point_start := 0.0
var last_event_t := 0.0
var result := {}
## Every event of the current point (for the demo / debugging).
var events_log: Array = []


func _init(p_tuning: Tuning = null, p0 = null, p1 = null) -> void:
	tuning = p_tuning if p_tuning != null else Tuning.new()
	sim = BallSim.new(tuning)
	players = [p0, p1]
	sim.paddle_radius = tuning.bat_radius + TS.BALL_R + tuning.bat_assist_radius
	sim.paddle_half_depth = tuning.bat_contact_depth
	sim.on_paddle_contact = _on_contact


func _receiver() -> int:
	return 1 - hitter


func _arm(s: int) -> void:
	var pl = players[s]
	if pl == null:
		armed = -1
		sim.paddle_armed = false
		return
	armed = s
	sim.paddle_normal = pl.normal()
	sim.paddle_teleport(pl.bat_pos)
	sim.paddle_armed = true


func _disarm() -> void:
	armed = -1
	sim.paddle_armed = false
	sim.paddle_teleport(Vector3(0.0, -10.0, 0.0))


## Starts a point with the given server: players reset, toss launched.
func begin_point(p_server: int) -> void:
	server = p_server
	for pl in players:
		if pl != null:
			pl.reset()
			pl.clock = clock
	result = {}
	events_log = []
	strokes = 0
	hitter = server
	serve_stroke = true
	own_bounced = false
	good_bounce = false
	net_touch = false
	point_start = clock
	last_event_t = clock
	_disarm()
	var toss: Dictionary = players[server].begin_serve(clock)
	sim.launch(toss.pos, toss.vel)
	state = "toss"


## Starts a point from a ball already struck by `p_hitter` (who has no further part unless it
## has a player): used to feed the AI scripted shots (e.g. the T003 player bot's strokes).
func begin_from_shot(p_hitter: int, pos: Vector3, vel: Vector3, spin: Vector3) -> void:
	for pl in players:
		if pl != null:
			pl.reset()
			pl.clock = clock
	result = {}
	events_log = []
	strokes = 1
	hitter = p_hitter
	server = p_hitter
	serve_stroke = false
	own_bounced = false
	good_bounce = false
	net_touch = false
	point_start = clock
	last_event_t = clock
	_disarm()
	sim.launch(pos, vel, spin)
	state = "play"
	var rv = players[1 - p_hitter]
	if rv != null:
		rv.on_opponent_hit(clock)


## One frame. Returns the point result once decided ({} while playing):
## {winner, loser, reason, strokes, serve_fault: bool, by: "hitter"|"receiver"}.
func tick(p_dt: float) -> Dictionary:
	if state == "over" or state == "idle":
		return result
	var t_end := clock + p_dt
	var bats := [Vector3.ZERO, Vector3.ZERO]
	for s in 2:
		if players[s] != null:
			bats[s] = players[s].update(t_end, p_dt, sim)
	# The server is armed once the toss falls.
	if state == "toss" and armed < 0 and sim.vel.y < 0.0:
		_arm(server)
	if armed >= 0:
		sim.paddle_target(bats[armed])
	var evs := sim.step(p_dt)
	clock = t_end
	for e in evs:
		events_log.append(e)
		last_event_t = clock
		_on_event(e)
		if state == "over":
			break
	if state != "over":
		if clock - point_start > MAX_POINT_T or (clock - last_event_t > QUIET_T and state == "play"):
			_timeout()
		elif state == "toss" and clock - point_start > 2.0:
			_end(1 - server, "serve_miss", true, "hitter")
	return result


## Plays a whole point headless. Returns the result.
func play_point(p_server: int) -> Dictionary:
	begin_point(p_server)
	while state != "over":
		tick(dt)
	return result


## Plays from a struck ball to the end of the point (see begin_from_shot).
func run_shot(p_hitter: int, pos: Vector3, vel: Vector3, spin: Vector3) -> Dictionary:
	begin_from_shot(p_hitter, pos, vel, spin)
	while state != "over":
		tick(dt)
	return result


## A game to 11, win by 2; serve changes every 2 points, every point from 10-10.
## Returns {score: [a, b], winner, points: [results]}.
func play_game(first_server: int = 0, on_point: Callable = Callable()) -> Dictionary:
	var sc := [0, 0]
	var pts: Array = []
	var srv := first_server
	var n := 0
	while true:
		var r := play_point(srv)
		pts.append(r)
		if on_point.is_valid():
			on_point.call(r)
		sc[int(r.winner)] += 1
		n += 1
		if (sc[0] >= 11 or sc[1] >= 11) and absi(sc[0] - sc[1]) >= 2:
			break
		var every := 1 if (sc[0] >= 10 and sc[1] >= 10) else 2
		if n % every == 0 or every == 1:
			srv = 1 - srv
	return {"score": sc, "winner": 0 if sc[0] > sc[1] else 1, "points": pts}


# ---------------------------------------------------------------- rules

func _on_contact(s: BallSim, contact: Dictionary) -> void:
	var who := armed
	var pl = players[who]
	pl.strike(s, contact)
	strokes += 1
	_disarm()
	if state == "toss":
		state = "play"
		serve_stroke = true
	else:
		serve_stroke = false
	hitter = who
	own_bounced = false
	good_bounce = false
	net_touch = false
	var rv = players[1 - who]
	if rv != null:
		rv.on_opponent_hit(clock)


func _on_event(e: Dictionary) -> void:
	match e.type:
		"paddle":
			pass
		"net":
			if state == "play":
				net_touch = true
		"table":
			if state == "toss":
				_end(1 - server, "serve_miss", true, "hitter")
				return
			var s: int = e.side
			if serve_stroke and not good_bounce:
				if not own_bounced:
					if s == hitter:
						own_bounced = true
					else:
						_end(1 - hitter, "serve_no_own", true, "hitter")
					return
				if s == hitter:
					_end(1 - hitter, "serve_double", true, "hitter")
					return
				if net_touch:
					lets += 1
				_good_bounce()
				return
			if not good_bounce:
				if s == hitter:
					_end(1 - hitter, "net" if net_touch else "own_half", false, "hitter")
				else:
					_good_bounce()
				return
			# Second bounce after a good one: the receiver failed.
			_receiver_failed()
		"floor", "table_side":
			if state == "toss":
				_end(1 - server, "serve_miss", true, "hitter")
				return
			if good_bounce:
				_receiver_failed()
				return
			var crossed: bool = TS.side_of_z(float(e.pos.z)) != hitter
			var reason := "net"
			if crossed:
				reason = "wide" if absf(float(e.pos.x)) > TS.HALF_W else "long"
			elif not net_touch and not serve_stroke:
				reason = "own_half" if e.type == "table_side" else "net"
			if serve_stroke:
				reason = "serve_" + reason
			_end(1 - hitter, reason, serve_stroke, "hitter")


func _good_bounce() -> void:
	good_bounce = true
	var rv := _receiver()
	_arm(rv)
	if players[rv] != null:
		players[rv].on_bounce(sim, clock)


## Why the receiver did not return a good ball: "left:<why>" (it read the ball as not
## playable: no bounce on its half, out, no reachable point), "unreachable" (its plan said the
## bat could not get there in time), "missed" (the bat was there per plan, no contact),
## "late" (still reacting), "no_bat" (that half has no player).
func receiver_failure(rv: int) -> String:
	var pl = players[rv]
	if pl == null:
		return "no_bat"
	match pl.status:
		"planned":
			return "missed"
		"unreachable":
			return "unreachable"
		"waiting", "idle":
			return "late"
	return pl.status


func _receiver_failed() -> void:
	var rv := _receiver()
	_end(hitter, receiver_failure(rv), false, "receiver")


func _timeout() -> void:
	if good_bounce:
		_receiver_failed()
	else:
		_end(1 - hitter, "out", serve_stroke, "hitter")


func _end(winner: int, reason: String, serve_fault: bool, by: String) -> void:
	_disarm()
	state = "over"
	result = {"winner": winner, "loser": 1 - winner, "reason": reason, "strokes": strokes,
			"serve_fault": serve_fault, "by": by, "lets": lets, "t": clock - point_start}
