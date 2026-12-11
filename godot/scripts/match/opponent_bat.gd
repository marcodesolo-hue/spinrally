extends Node3D
## The opponent, drawn as a floating bat only (AGENTS.md rule 11, ART_BIBLE 4: no body, arm,
## hand or avatar). Visual only: the wall bot's real contact is the sim's swept bat at the
## planned crossing (MatchSession._arm_bot); this node moves the T002 bat model there in time,
## swings through it (back-swing below and behind, follow-through up and toward the net) and
## otherwise drifts with the ball behind the far end. For its serve it holds under the ball.
## Drawn at OPP_SCALE so it stays readable at the far end (ART_BIBLE 7.2).

const TS := preload("res://scripts/sim/table_spec.gd")
const HitSurface := preload("res://scripts/player/hit_surface.gd")
const BatController := preload("res://scripts/player/bat_controller.gd")
const BlobShadow := preload("res://scripts/player/blob_shadow.gd")

const OPP_SCALE := 1.5
## Idle spot: just above table height behind the far end line. Higher or further
## back would put the blade under the score bar on screen (T004 capture: idle at +0.28 m /
## 0.35 m back had 96 % of the blade under the HUD).
const IDLE := Vector3(0.0, TS.TOP_Y + 0.1, -TS.HALF_L - 0.2)
const FOLLOW_TAU := 0.07
const SWING_BACK := 0.22 ## m behind/below the contact point at the start of the swing
const SWING_TIME := 0.22 ## s of forward swing before contact
const FOLLOW_TIME := 0.25 ## s of follow-through after contact

var _pivot: Node3D
var _shadow: MeshInstance3D
var _last_hits := 0
var _since_hit := 10.0
var _hit_pos := Vector3.ZERO
var _tilt := 0.0


func setup() -> void:
	name = "OpponentBat"
	_pivot = Node3D.new()
	_pivot.name = "Pivot"
	add_child(_pivot)
	var bc := BatController.new()
	var model: Node3D = bc._load_model()
	bc.free()
	_pivot.add_child(model)
	_shadow = BlobShadow.make("OpponentBatShadow")
	_shadow.top_level = true
	add_child(_shadow)
	position = IDLE
	_apply_basis(0.0)


## Swing direction: up the bot's hitting surface (up and toward the net, +Z).
static func swing_dir() -> Vector3:
	var u := HitSurface.up_dir()
	return Vector3(u.x, u.y, -u.z)


func update_from(session, dt: float) -> void:
	var hits: int = session.hits[1]
	if hits != _last_hits:
		_last_hits = hits
		_since_hit = 0.0
		_hit_pos = position
	_since_hit += dt
	var goal := IDLE
	var ball: Vector3 = session.sim.get_render_position()
	var swing := 0.0 # -1 = fully back, 0 = at contact, +1 = follow-through end
	var plan: Dictionary = session.bot_plan
	if session.phase == "bot_serve":
		goal = session.bot.serve_pos - swing_dir() * 0.16
		var left: float = session.phase_until - session.clock
		swing = -clampf(1.0 - left / 0.5, 0.0, 1.0) * 0.6
	elif session.armed_id == 1 and plan.get("ok", false):
		var t_to: float = float(plan.t) - session.clock
		goal = plan.pos
		swing = -clampf(t_to / SWING_TIME, 0.0, 1.0)
	elif _since_hit < FOLLOW_TIME:
		goal = _hit_pos
		swing = _since_hit / FOLLOW_TIME
	else:
		goal = Vector3(clampf(ball.x * 0.7, -0.9, 0.9), IDLE.y, IDLE.z)
	var sd := swing_dir()
	var off := sd * (SWING_BACK * swing if swing < 0.0 else 0.18 * swing)
	var target := goal + off
	var k := 1.0 - exp(-dt / FOLLOW_TAU)
	if session.armed_id == 1 and plan.get("ok", false) and float(plan.t) - session.clock < SWING_TIME:
		k = 1.0 # on the swing itself, be exactly on the path
	position = position.lerp(target, k)
	_tilt = lerpf(_tilt, swing, 1.0 - exp(-dt / 0.05))
	_apply_basis(_tilt)
	BlobShadow.place(_shadow, position, 0.2 * OPP_SCALE, 0.4)


## Hitting face toward the player (+Z), closing a little through the swing; handle down,
## tip up and toward the bat's own forehand side (its left as seen from the camera).
func _apply_basis(swing: float) -> void:
	var close := deg_to_rad(18.0 + 14.0 * clampf(swing, -1.0, 1.0))
	var side := -1.0 if position.x > 0.0 else 1.0
	var nf := Vector3(0.0, -sin(close), cos(close)).rotated(Vector3.UP, deg_to_rad(-20.0) * side)
	var tip := Vector3(0.45 * side, 1.0, 0.0).normalized()
	var axis := (tip - nf * tip.dot(nf)).normalized()
	var z := nf
	var y := (axis - z * axis.dot(z)).normalized()
	var x := y.cross(z).normalized()
	_pivot.basis = Basis(x, y, z).scaled(Vector3.ONE * OPP_SCALE)
