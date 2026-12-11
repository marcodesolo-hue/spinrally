extends RefCounted
## World Tour content (T009): 5 cups, one per venue, 3 rounds each (QF / SF / Final) against
## named, original fictional opponents (invented names; no real players). Opponents are names,
## a home town and a play-style icon only: no faces, figures or avatars (AGENTS.md rule 11).
## Level and style rise through the tour: levels never go down from one match to the next.
## Preload it: const TourData := preload("res://scripts/tour/tour_data.gd")

const ROUNDS := ["QF", "SF", "FINAL"]
const ROUND_NAMES := ["Quarter-final", "Semi-final", "Final"]
const LEVEL_NAMES := ["Rookie", "Club", "Pro", "Champion"]

## Cups in tour order. best_of per round.
const CUPS := [
	{"id": "night_series", "name": "Night Series", "venue": "neon_rooftop", "best_of": [1, 3, 3],
		"opponents": [
			{"name": "Milo Brask", "home": "Harbour Town", "level": 0, "style": "allround"},
			{"name": "Tilda Wren", "home": "Copperfield", "level": 0, "style": "defender"},
			{"name": "Dex Navarro", "home": "Port Alder", "level": 1, "style": "attacker"},
		]},
	{"id": "summer_open", "name": "Summer Open", "venue": "sunset_boardwalk", "best_of": [3, 3, 3],
		"opponents": [
			{"name": "Coral Ainsley", "home": "Saltmarsh", "level": 1, "style": "allround"},
			{"name": "Teo Marchetti", "home": "Vellora", "level": 1, "style": "defender"},
			{"name": "Sunny Okafor", "home": "Bay Point", "level": 1, "style": "attacker"},
		]},
	{"id": "winter_classic", "name": "Winter Classic", "venue": "snow_lodge", "best_of": [3, 3, 3],
		"opponents": [
			{"name": "Freya Holmgard", "home": "Pinecrest", "level": 1, "style": "defender"},
			{"name": "Ivo Petrak", "home": "Kestrel Falls", "level": 2, "style": "allround"},
			{"name": "Nadia Frostwick", "home": "Whitepeak", "level": 2, "style": "attacker"},
		]},
	{"id": "high_score_cup", "name": "High Score Cup", "venue": "arcade_hall", "best_of": [3, 3, 3],
		"opponents": [
			{"name": "Rex Kowalczyk", "home": "Neon Row", "level": 2, "style": "attacker"},
			{"name": "Lumi Saarinen", "home": "Glimmerton", "level": 2, "style": "defender"},
			{"name": "Zane Quillfeather", "home": "Bitford", "level": 3, "style": "allround"},
		]},
	{"id": "championship_finals", "name": "Championship Finals", "venue": "grand_dome", "best_of": [3, 3, 5],
		"opponents": [
			{"name": "Odette Varga", "home": "Marrowgate", "level": 3, "style": "defender"},
			{"name": "Kai Moreau-Lind", "home": "Sunhollow", "level": 3, "style": "attacker"},
			{"name": "Bram Ellingwood", "home": "Grand Dome", "level": 3, "style": "allround"},
		]},
]


static func cup_count() -> int:
	return CUPS.size()


static func cup(i: int) -> Dictionary:
	return CUPS[clampi(i, 0, CUPS.size() - 1)]


static func opponent(cup_i: int, round_i: int) -> Dictionary:
	return cup(cup_i).opponents[clampi(round_i, 0, 2)]


## Every opponent in tour order (15).
static func all_opponents() -> Array:
	var out: Array = []
	for c in CUPS:
		out.append_array(c.opponents)
	return out


## Match setup for a tour match (fields the app copies into GameConfig).
static func match_setup(cup_i: int, round_i: int) -> Dictionary:
	var c := cup(cup_i)
	var o := opponent(cup_i, round_i)
	return {"venue": c.venue, "level": o.level, "style": o.style, "best_of": c.best_of[clampi(round_i, 0, 2)],
			"opponent": o.name, "cup": cup_i, "round": round_i}


static func level_name(level: int) -> String:
	return LEVEL_NAMES[clampi(level, 0, 3)]
