extends RefCounted
## Table-tennis court constants (PLAN.md section 4). Metres, kilograms.
## Origin: table centre on the floor. +Y up, +Z toward the player.
## Side 0 = player half (+Z), side 1 = opponent half (-Z).
## Preload it: const TableSpec := preload("res://scripts/sim/table_spec.gd")

const LENGTH := 2.74 ## along Z
const WIDTH := 1.525 ## along X
const HALF_L := LENGTH * 0.5
const HALF_W := WIDTH * 0.5
const TOP_Y := 0.76 ## playing surface height
const TOP_THICKNESS := 0.03 ## placeholder slab thickness (visual only)
const LINE_W := 0.02 ## white edge lines (ART_BIBLE section 3: 2 cm)

const NET_H := 0.1525 ## net height above the playing surface
const NET_OVERHANG := 0.1525 ## net extends this far beyond each side line
const NET_HALF_W := HALF_W + NET_OVERHANG ## 0.915
const NET_TOP_Y := TOP_Y + NET_H ## 0.9125

const BALL_R := 0.020
const BALL_MASS := 0.0027

const SIDE_PLAYER := 0
const SIDE_OPPONENT := 1


## Which half a point on the table belongs to.
static func side_of_z(z: float) -> int:
	return SIDE_PLAYER if z > 0.0 else SIDE_OPPONENT


## True when (x, z) lies on the playing surface (optionally with a margin).
static func on_table(x: float, z: float, margin: float = 0.0) -> bool:
	return absf(x) <= HALF_W + margin and absf(z) <= HALF_L + margin
