extends RefCounted
## Match score and serve order (T004, PLAN.md section 1). Pure logic.
##   games to 11, win by 2; serve changes every 2 points, every point from 10-10;
##   best of 1, 3 or 5 games; the player who served first in a game receives first in the next.
## Ends are not switched (the camera stays behind the player).
## Usage: award(winner) after each point (never during a rally); it returns what happened.
## Preload it: const MatchState := preload("res://scripts/match/match_state.gd")

const POINTS_TO_WIN := 11
const LEAD := 2

var best_of := 3
## Points in the current game, [player, opponent].
var points := [0, 0]
## Games won.
var games := [0, 0]
## Who served first in the match / in the current game.
var match_first_server := 0
var game_first_server := 0
var server := 0
var over := false
var winner := -1
## Number of the game in progress (1-based).
var game_no := 1
## Completed games' scores, e.g. [[11, 7], [9, 11]].
var history: Array = []


func _init(p_best_of: int = 3, first_server: int = 0) -> void:
	assert(p_best_of in [1, 3, 5])
	best_of = p_best_of
	match_first_server = first_server
	game_first_server = first_server
	server = first_server


func games_to_win() -> int:
	return (best_of + 1) / 2


## Server for a given score in a game whose first server is first.
static func server_for(first: int, a: int, b: int) -> int:
	var t := a + b
	if a >= POINTS_TO_WIN - 1 and b >= POINTS_TO_WIN - 1:
		return (first + t) % 2
	return (first + t / 2) % 2


static func game_won(a: int, b: int) -> bool:
	return (a >= POINTS_TO_WIN or b >= POINTS_TO_WIN) and absi(a - b) >= LEAD


## Adds a point. Returns {game_over: bool, game_winner, match_over: bool, match_winner,
## server (for the next point), points, games}.
func award(p_winner: int) -> Dictionary:
	assert(not over)
	points[p_winner] += 1
	var out := {"game_over": false, "game_winner": -1, "match_over": false, "match_winner": -1}
	if game_won(points[0], points[1]):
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
	server = server_for(game_first_server, points[0], points[1])
	out["server"] = server
	out["points"] = points.duplicate()
	out["games"] = games.duplicate()
	return out


## Side (0/1) that wins the game with the next point, or -1.
func game_point_for() -> int:
	for s in 2:
		var a: int = points[s] + 1
		var b: int = points[1 - s]
		if a >= POINTS_TO_WIN and a - b >= LEAD:
			return s
	return -1


func is_deuce() -> bool:
	return points[0] >= POINTS_TO_WIN - 1 and points[0] == points[1]


## HUD tag: "MATCH POINT", "GAME POINT", "DEUCE" or "".
func tag() -> String:
	if over:
		return ""
	var s := game_point_for()
	if s >= 0:
		return "MATCH POINT" if games[s] + 1 >= games_to_win() else "GAME POINT"
	if is_deuce():
		return "DEUCE"
	return ""


## For tests: puts the match at a score (current game) without playing it.
func set_score(p_points: Array, p_games: Array, p_game_first: int = -1) -> void:
	points = p_points.duplicate()
	games = p_games.duplicate()
	game_no = games[0] + games[1] + 1
	if p_game_first >= 0:
		game_first_server = p_game_first
	server = server_for(game_first_server, points[0], points[1])
