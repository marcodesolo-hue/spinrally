extends "res://scripts/match/match_state.gd"
## Debug short games (T009, GameConfig.short_game / --short-game=N): games to `target` points,
## won by a 1-point lead, so a scripted walkthrough can finish a best-of-1 in a few rallies.
## Same API as MatchState (the HUD, the session and the stats read it unchanged); the serve
## still changes every 2 points. Never used by the real game rules.
## Preload it: const ShortMatchState := preload("res://scripts/tour/short_match_state.gd")

var target := 3


func _init(p_best_of: int = 1, first_server: int = 0, p_target: int = 3) -> void:
	super(p_best_of, first_server)
	target = maxi(1, p_target)


func _won(a: int, b: int) -> bool:
	return (a >= target or b >= target) and a != b


func award(p_winner: int) -> Dictionary:
	assert(not over)
	points[p_winner] += 1
	var out := {"game_over": false, "game_winner": -1, "match_over": false, "match_winner": -1}
	if _won(points[0], points[1]):
		var gw := 0 if points[0] > points[1] else 1
		games[gw] += 1
		history.append([points[0], points[1]])
		out.game_over = true
		out.game_winner = gw
		if games[gw] >= games_to_win():
			over = true
			winner = gw
			out.match_over = true
			out.match_winner = gw
		else:
			points = [0, 0]
			game_no += 1
			game_first_server = 1 - game_first_server
	server = (game_first_server + (points[0] + points[1]) / 2) % 2
	out["server"] = server
	out["points"] = points.duplicate()
	out["games"] = games.duplicate()
	return out


func game_point_for() -> int:
	for s in 2:
		if points[s] + 1 >= target and points[s] + 1 > points[1 - s]:
			return s
	return -1


func is_deuce() -> bool:
	return false
