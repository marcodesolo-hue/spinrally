extends RefCounted
## Match statistics for the results screen (T009), collected from MatchSession events
## (main.gd emits them each frame as `session_events`). Per side [player, opponent]:
##   serve_points   points won while serving
##   fastest_kmh    fastest shot (km/h at the bat)
##   winners        points won by a ball the other side never returned (incl. aces)
##   errors         points lost on your own shot (net, long, wide, own side, faults ...)
## and longest_rally (hits in the longest rally).
## Preload it: const MatchStats := preload("res://scripts/tour/match_stats.gd")

## Referee reasons where the loser never got the ball back (the winner's shot won it).
const WINNER_REASONS := ["unreturned", "double_bounce"]

var serve_points := [0, 0]
var points := [0, 0]
var fastest_kmh := [0.0, 0.0]
var winners := [0, 0]
var errors := [0, 0]
var longest_rally := 0
var games: Array = []
var match_winner := -1


## One frame's events. session = the MatchSession (for the server of the point and the score).
func on_events(events: Array, session) -> void:
	for e in events:
		match e.type:
			"hit":
				var v: Vector3 = (e.shot as Dictionary).get("vel", Vector3.ZERO)
				var id: int = clampi(int(e.id), 0, 1)
				fastest_kmh[id] = maxf(fastest_kmh[id], v.length() * 3.6)
			"point":
				var w: int = int(e.winner)
				points[w] += 1
				var server: int = int(session.point_log[-1].get("server", -1)) if session != null and not session.point_log.is_empty() else -1
				if server == w:
					serve_points[w] += 1
				longest_rally = maxi(longest_rally, int(e.get("rally", 0)))
				if e.reason in WINNER_REASONS:
					winners[w] += 1
				else:
					errors[1 - w] += 1
				var aw: Dictionary = e.award
				if aw.get("match_over", false):
					match_winner = int(aw.match_winner)
					if session != null:
						games = session.score.history.duplicate(true)


func summary() -> Dictionary:
	return {"serve_points": serve_points, "points": points, "fastest_kmh": fastest_kmh,
			"winners": winners, "errors": errors, "longest_rally": longest_rally, "games": games,
			"match_winner": match_winner}
