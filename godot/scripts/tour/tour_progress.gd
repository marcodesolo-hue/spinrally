extends RefCounted
## World Tour progress (T009), saved to user://tour.save (GameConfig.tour_path()).
##   cup        the cup being played (0..4); == TourData.cup_count() when the tour is complete
##   round_no      the round being played in that cup (0 QF, 1 SF, 2 Final)
##   trophies   ids of the cups won
##   points     ranking points (+ROUND_POINTS per match won); rank() maps them to a ranking
##   played / won / lost   match counts
## record_result(won): a win moves QF -> SF -> Final; winning the Final wins the cup (trophy)
## and unlocks the next cup at its QF. A loss keeps you in the same round (play it again).
## Preload it: const TourProgress := preload("res://scripts/tour/tour_progress.gd")

const TourData := preload("res://scripts/tour/tour_data.gd")

## Ranking points for winning a QF / SF / Final; the ranking starts at START_RANK.
const ROUND_POINTS := [10, 20, 40]
const START_RANK := 120

var cup := 0
var round_no := 0
var trophies: Array = []
var points := 0
var played := 0
var won := 0
var lost := 0
## The last result: {won, cup, round_no, cup_won, tour_complete}.
var last := {}


func is_complete() -> bool:
	return cup >= TourData.cup_count()


func cup_unlocked(i: int) -> bool:
	return i <= cup


func cup_won(i: int) -> bool:
	return TourData.cup(i).id in trophies


## World ranking from the points: 120th at the start, 1st once every match is won.
func rank() -> int:
	var total := 0
	for c in TourData.cup_count():
		for r in 3:
			total += ROUND_POINTS[r]
	return maxi(1, START_RANK - roundi((START_RANK - 1) * float(points) / float(total)))


## Applies a match result. Returns `last`.
func record_result(p_won: bool) -> Dictionary:
	last = {"won": p_won, "cup": cup, "round_no": round_no, "cup_won": false, "tour_complete": false}
	if is_complete():
		return last
	played += 1
	if not p_won:
		lost += 1
		return last
	won += 1
	points += ROUND_POINTS[round_no]
	if round_no < 2:
		round_no += 1
	else:
		trophies.append(TourData.cup(cup).id)
		last.cup_won = true
		cup += 1
		round_no = 0
		last.tour_complete = is_complete()
	return last


func reset() -> void:
	cup = 0
	round_no = 0
	trophies = []
	points = 0
	played = 0
	won = 0
	lost = 0
	last = {}


func save(path: String) -> bool:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var cf := ConfigFile.new()
	for k in ["cup", "round_no", "trophies", "points", "played", "won", "lost"]:
		cf.set_value("tour", k, get(k))
	return cf.save(path) == OK


## Loads a save (a missing or unreadable file = a fresh tour). Returns true if a file was read.
func load_from(path: String) -> bool:
	reset()
	var cf := ConfigFile.new()
	if cf.load(path) != OK:
		return false
	cup = clampi(int(cf.get_value("tour", "cup", 0)), 0, TourData.cup_count())
	round_no = clampi(int(cf.get_value("tour", "round_no", 0)), 0, 2)
	var t = cf.get_value("tour", "trophies", [])
	trophies = t if t is Array else []
	points = maxi(0, int(cf.get_value("tour", "points", 0)))
	played = int(cf.get_value("tour", "played", 0))
	won = int(cf.get_value("tour", "won", 0))
	lost = int(cf.get_value("tour", "lost", 0))
	return true
