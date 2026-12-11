extends RefCounted
## Table-tennis rally rules (T004, PLAN.md section 1). Pure logic, no nodes: it is fed the ball
## sim's events (BallSim.step(): "table" (side, edge), "table_side", "net", "floor") plus
## "paddle" events that carry the hitter's id (0 = player, +Z half; 1 = opponent, -Z half), and
## decides when a point ends, who wins it and why.
##
## Usage: start_point(server); then on_event(e) for every event, in order. on_event returns {}
## while the rally goes on, or one decision:
##   {point: true, winner: 0|1, reason: String, serve: bool, rally: int, hitter: int}
##   {let: true, reason: "let"}       serve touched the net and then landed well: replay, no point
##   {retoss: true}                   the toss fell without being struck: hold the ball again
## After a decision the referee is "over" and ignores everything until start_point().
## on_timeout() ends a rally that stopped producing events (ball at rest, stuck).
##
## Rules (ITTF, arcade subset):
##   serve: must bounce on the server's half, then on the receiver's half; a serve that touches
##   the net and then lands well is a let; serve into the net / straight onto the receiver's
##   half / twice on the server's half loses.
##   rally: the return must land on the other half without bouncing on the hitter's half; the
##   receiver must let it bounce once (hitting it over the table before the bounce is a volley
##   and loses; hitting it after it has passed the end line or side line without bouncing wins
##   the point: it was going out); a second bounce, or the ball touching anything else after a
##   good bounce, wins the point for the hitter.
##   out: floor (or the slab's side/end face) before a good bounce: long, wide, side face, net
##   (the ball never crossed), the top edge counts as in.
## Preload it: const RallyReferee := preload("res://scripts/match/rally_referee.gd")

const TS := preload("res://scripts/sim/table_spec.gd")

## Reason codes. The winner of each point is in the decision; the reason says what happened.
const R_UNRETURNED := "unreturned" ## good ball not returned (floor/side after its bounce)
const R_DOUBLE_BOUNCE := "double_bounce" ## good ball bounced twice on the receiver's half
const R_NET := "net" ## the ball touched the net and never reached the other half
const R_LONG := "long"
const R_WIDE := "wide"
const R_SIDE_FACE := "side_face" ## hit the table's side or end face below the playing surface
const R_OWN_SIDE := "own_side" ## a return bounced on the hitter's own half
const R_VOLLEY := "volley" ## the receiver hit the ball over the table before it bounced
const R_DOUBLE_HIT := "double_hit"
const R_SERVE_NO_OWN := "serve_no_own" ## serve did not bounce on the server's half first
const R_SERVE_DOUBLE := "serve_double" ## serve bounced twice on the server's half
const R_SERVE_NET := "serve_net" ## serve into the net (did not reach the receiver)
const R_OUT := "out" ## anything else that never landed (stuck, off the table)
const R_LET := "let"

## Margin (m) around the table for the volley test: a ball hit beyond it had already passed
## the end/side line without bouncing, so it was out.
const VOLLEY_MARGIN := 0.02

## "idle" (no point running), "serve" (waiting for the server's stroke), "play", "over".
var state := "idle"
var server := 0
## Last player to hit the ball (-1 before the serve stroke).
var last_hitter := -1
## Bounces per half since the last stroke.
var bounces := [0, 0]
## True while the ball in play is still the serve stroke.
var serve_stroke := false
## The ball touched the net since the last stroke.
var net_touch := false
## The last stroke has made its good bounce on the receiver's half.
var landed := false
## Strokes after the serve in this rally (0 = the serve itself).
var rally := 0
var last_decision := {}


func start_point(p_server: int) -> void:
	server = p_server
	state = "serve"
	last_hitter = -1
	bounces = [0, 0]
	serve_stroke = false
	net_touch = false
	landed = false
	rally = 0
	last_decision = {}


func in_play() -> bool:
	return state == "play"


## Feeds one event. "paddle" events must carry "id". Returns {} or a decision (see top).
func on_event(e: Dictionary) -> Dictionary:
	match state:
		"serve":
			return _on_serve_wait(e)
		"play":
			return _on_play(e)
	return {}


## The rally stopped producing events (ball resting, stuck, or far away).
func on_timeout() -> Dictionary:
	if state != "play":
		return {}
	var h := last_hitter
	if landed:
		return _point(h, R_UNRETURNED)
	return _point(1 - h, R_NET if not _crossed_last else R_OUT)


# ---------------------------------------------------------------- internals

var _crossed_last := false ## the ball has been on the receiver's side of the net since the stroke


func _on_serve_wait(e: Dictionary) -> Dictionary:
	match e.type:
		"paddle":
			if int(e.id) != server:
				return {} # only the server may strike now (cannot happen with one armed bat)
			state = "play"
			serve_stroke = true
			rally = 0
			_set_hitter(server)
		"table", "floor", "table_side":
			# The tossed ball dropped without being struck: no fault in this arcade game.
			state = "idle"
			return _decide({"retoss": true})
	return {}


func _on_play(e: Dictionary) -> Dictionary:
	var h := last_hitter
	var o := 1 - h
	if e.has("pos"):
		var z: float = e.pos.z
		if TS.side_of_z(z) == o and absf(z) > TS.BALL_R:
			_crossed_last = true
	match e.type:
		"paddle":
			return _on_paddle(int(e.id), e)
		"net":
			if not landed:
				net_touch = true
			return {}
		"table":
			var s: int = e.side
			bounces[s] += 1
			if landed:
				# The good ball bounced again (either half) without being returned.
				return _point(h, R_DOUBLE_BOUNCE)
			if serve_stroke:
				if s == h:
					if bounces[h] == 1 and bounces[o] == 0:
						return {}
					return _point(o, R_SERVE_NET if net_touch else R_SERVE_DOUBLE)
				if bounces[h] == 0:
					return _point(o, R_SERVE_NO_OWN)
				if net_touch:
					state = "idle"
					return _decide({"let": true, "reason": R_LET})
				landed = true
				return {}
			if s == h:
				return _point(o, R_NET if net_touch else R_OWN_SIDE)
			landed = true
			return {}
		"table_side", "floor":
			if landed:
				return _point(h, R_UNRETURNED)
			return _point(o, _out_reason(e, h))
	return {}


func _on_paddle(id: int, e: Dictionary) -> Dictionary:
	var h := last_hitter
	if id == h:
		return _point(1 - id, R_DOUBLE_HIT)
	if bounces[id] == 0:
		# Struck before it bounced on the striker's half.
		var p: Vector3 = e.pos
		if absf(p.z) <= TS.HALF_L + VOLLEY_MARGIN and absf(p.x) <= TS.HALF_W + VOLLEY_MARGIN:
			return _point(1 - id, R_VOLLEY)
		# It had already passed the end or side line without bouncing: it was out.
		if serve_stroke and bounces[h] == 0:
			return _point(id, R_SERVE_NO_OWN)
		return _point(id, R_WIDE if absf(p.x) > TS.HALF_W + VOLLEY_MARGIN and absf(p.z) <= TS.HALF_L + VOLLEY_MARGIN else R_LONG)
	serve_stroke = false
	rally += 1
	_set_hitter(id)
	return {}


## Why a ball that never made a good bounce was out (hitter h loses).
func _out_reason(e: Dictionary, h: int) -> String:
	if e.type == "table_side":
		return R_SIDE_FACE
	var p: Vector3 = e.pos
	var far := TS.side_of_z(p.z) != h
	if serve_stroke:
		if bounces[h] == 0 and not far:
			return R_SERVE_NET if net_touch else R_OUT
		if not _crossed_last:
			return R_SERVE_NET if net_touch else R_OUT
	if not _crossed_last:
		return R_NET if net_touch or bounces[h] > 0 else R_OUT
	if absf(p.x) > TS.HALF_W and absf(p.z) <= TS.HALF_L + 0.3:
		return R_WIDE
	return R_LONG


func _set_hitter(id: int) -> void:
	last_hitter = id
	bounces = [0, 0]
	net_touch = false
	landed = false
	_crossed_last = false


func _point(winner: int, reason: String) -> Dictionary:
	state = "over"
	return _decide({"point": true, "winner": winner, "reason": reason,
			"serve": serve_stroke, "rally": rally, "hitter": last_hitter})


func _decide(d: Dictionary) -> Dictionary:
	if not d.has("point"):
		d["point"] = false
	last_decision = d
	return d
