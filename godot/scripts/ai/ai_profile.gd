extends Resource
## AI opponent skill and style (T005). One resource per difficulty level in res://ai/levels/
## (level_0 .. level_3); a play style (allround / attacker / defender) is applied on top with
## styled(), so 4 levels x 3 styles come from 4 files. All errors in the AI come from these
## numbers fed through honest noise (perception, aim, launch pitch, reach and timing): see
## ai_player.gd. Preload it: const AiProfile := preload("res://scripts/ai/ai_profile.gd")

const STYLES := ["allround", "attacker", "defender"]

@export var level := 0
@export var display_name := "Beginner"
## Play style, set by styled(). The level files hold "allround".
@export var style := "allround"

@export_group("Reading the ball")
## Seconds after the opponent's contact before the AI commits to a plan (it reads the ball at
## that moment, with perception noise).
@export var reaction_time := 0.2
## Perception noise: sigma of the read ball velocity (fraction of its speed, per axis) and of
## the read spin (fraction of the spin magnitude). A misread velocity moves the planned contact
## point (bat in the wrong place or late); a misread spin makes the shot solve for the wrong
## carried spin, so the ball lands off target.
@export var perceive_vel_sigma := 0.03
@export var perceive_spin_sigma := 0.5
## Re-read the ball when it bounces on the own half and correct the contact point (the shot
## already chosen is kept).
@export var reread_on_bounce := false

@export_group("Moving the bat")
## Bat travel (the body moving the floating bat about): speed and acceleration limits (m/s,
## m/s^2). The swing is added on top and limited by swing_speed_max.
@export var move_speed := 2.5
@export var move_accel := 9.0
## Peak bat speed of the swing through the ball (m/s).
@export var swing_speed_max := 4.5
## Time the bat must be in place before the contact to swing properly (s).
@export var set_time := 0.12

@export_group("Shot making")
## Aim error sigma (m) on the target, before scaling by the incoming ball's difficulty
## (1 + difficulty_speed * |v| / 10 + difficulty_spin * |w| / 150).
@export var aim_sigma := 0.12
## Launch pitch error sigma (m/s on the vertical launch speed), same difficulty scaling:
## the main source of nets and long balls.
@export var pitch_sigma := 0.08
@export var difficulty_speed := 0.5
@export var difficulty_spin := 0.5
## Explicit unforced error: probability that a stroke's aim and pitch errors are drawn four
## times wider (a loose stroke). Small and per level; still flies through the real sim.
@export var unforced_error := 0.03
## Net clearance the AI wants over the tape (m): strokes that would skim lower are swapped
## for slower / more topspin ones.
@export var net_margin := 0.08
## How much of the launch pitch the AI corrects at the contact for where the ball really is
## (0 = plays the stroke prepared for the read contact point, 1 = full correction).
@export var contact_adjust := 0.5
## Horizontal ball speed range (m/s) for drives.
@export var pace_min := 6.0
@export var pace_max := 8.5
## Topspin range (rad/s) for drives.
@export var topspin_min := 20.0
@export var topspin_max := 70.0
## Backspin range (rad/s, magnitude) for pushes and chops.
@export var backspin_min := 40.0
@export var backspin_max := 90.0
## Sidespin magnitude used now and then (rad/s) and how often.
@export var sidespin_max := 20.0
@export var sidespin_chance := 0.1
## Probability of pushing/chopping (backspin) instead of driving a low ball, and the extra
## chop probability for any ball (defender style).
@export var push_chance := 0.3
@export var chop_chance := 0.0
## Smash chance on a high ball (contact >= 0.28 m above the table).
@export var aggression := 0.0
## Target spread on the opponent's half: max |x| (m) and depth range (m beyond the net).
@export var target_width := 0.35
@export var depth_min := 0.6
@export var depth_max := 1.0

@export_group("Position")
## Ready position: this far (m) behind the own end line, this high above the table.
@export var preferred_depth := 0.35
@export var ready_height := 0.25
## When to take the ball after its bounce: 0 = straight off the bounce (on the rise),
## 0.5 = top of the bounce, 1 = late, dropping toward the floor.
@export var timing := 0.5

@export_group("Serve")
## Serve kinds the AI picks from (see ai_player.gd SERVES) with relative weights.
@export var serve_kinds: PackedStringArray = PackedStringArray(["long_top", "short_back"])
@export var serve_weights: PackedFloat32Array = PackedFloat32Array([1.0, 1.0])
## Serve aim sigma (m on the second-bounce target) and pitch sigma (m/s).
@export var serve_aim_sigma := 0.06
@export var serve_pitch_sigma := 0.05
## Serve spin scale (1 = the kind's full spin range).
@export var serve_spin_scale := 0.6
## T010: chance per serve of a fumbled serve (into the net), so beginners give a few points away.
@export var serve_fault := 0.0


## A copy with a play style applied (allround = unchanged):
##   attacker: stands close (0.15 m behind the end), takes the ball on the rise, hits ~15 %
##             faster with more topspin, smashes more, rarely pushes;
##   defender: stands far back (1.0 m), takes the ball late and low, chops (backspin) most
##             balls at ~75 % pace, smashes less.
func styled(p_style: String) -> Resource:
	var p: Resource = duplicate()
	p.style = p_style
	match p_style:
		"attacker":
			p.preferred_depth = 0.15
			p.timing = 0.2
			p.pace_min *= 1.15
			p.pace_max *= 1.15
			p.topspin_min *= 1.25
			p.topspin_max *= 1.25
			p.aggression = minf(1.0, aggression + 0.3)
			p.push_chance = push_chance * 0.3
			p.chop_chance = 0.0
			p.target_width = minf(0.64, target_width + 0.05)
			p.net_margin = net_margin * 0.7
		"defender":
			p.preferred_depth = 1.0
			p.ready_height = 0.15
			p.timing = 0.85
			p.pace_min *= 0.75
			p.pace_max *= 0.75
			p.backspin_min *= 1.3
			p.backspin_max *= 1.4
			p.aggression = maxf(0.0, aggression - 0.4)
			p.push_chance = minf(1.0, push_chance + 0.4)
			p.chop_chance = 0.75
			p.depth_min = minf(depth_min + 0.1, 1.1)
			p.net_margin = net_margin * 1.4
		_:
			p.style = "allround"
	return p


## Difficulty multiplier of an incoming ball for the error sigmas.
func difficulty(speed: float, spin: float) -> float:
	return 1.0 + difficulty_speed * speed / 10.0 + difficulty_spin * spin / 150.0
