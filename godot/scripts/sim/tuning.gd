extends Resource
## Arcade dials for the ball simulation (PLAN.md section 4). Defaults are close to a real
## 40 mm ball; change them here (or on a Tuning instance) to tune feel without touching
## ball_sim.gd. Preload it: const Tuning := preload("res://scripts/sim/tuning.gd")

## Simulated seconds per real second. 1.0 = real speed. 0.8 gives a slower arcade game with
## identical trajectory shapes (the sim still uses fixed 1/240 s substeps).
@export var speed_scale := 1.0
## Multiplier on g = 9.81 m/s^2.
@export var gravity_scale := 1.0
## Quadratic drag k in a = -k |v| v (1/m). Real ball: 0.5 rho Cd A / m ~ 0.13
## (terminal velocity ~ 8.7 m/s).
@export var drag := 0.13
## Magnus k in a = k (w x v) (w in rad/s). Real ball lift coefficient ~0.2 at spin
## parameter 0.25 gives ~0.004; 0.0035 keeps it slightly gentler.
@export var magnus := 0.0035
## Spin decay per second from air torque.
@export var spin_decay := 0.12

## Table: normal coefficient of restitution (ITTF drop test 30 cm -> ~23 cm).
@export var restitution := 0.90
## Table: Coulomb friction coefficient on the contact slip.
@export var table_friction := 0.25
## Table: arcade spin kick (not physical; 0 = pure Coulomb). Fraction of the spin's contact
## surface speed handed to the ball's tangential velocity at a bounce: topspin kicks forward
## and stays low, backspin checks and sits up.
@export var table_spin_kick := 0.25
## Below this normal speed (m/s) a bounce becomes resting contact (no micro-bounce jitter).
@export var rest_speed := 0.12
## Rolling deceleration (m/s^2) while the ball rests on a surface.
@export var rolling_decel := 0.6

## Net body (the mesh): fraction of velocity kept and spin kept after hitting it.
@export var net_keep_tangent := 0.35
@export var net_keep_normal := 0.12
@export var net_keep_spin := 0.3
## Net tape (top cord): restitution and friction when the ball clips it.
@export var tape_restitution := 0.3
@export var tape_friction := 0.35

## Floor bounce.
@export var floor_restitution := 0.7
@export var floor_friction := 0.4

# ---------------------------------------------------------------- player bat and strokes (T003)

## Cursor sensitivity: the cursor is scaled about the screen centre by this factor before it
## is mapped onto the hitting surface (> 1 reaches the edges with less hand movement).
@export var cursor_sensitivity := 1.0
## Bat blade contact radius (m, ball centre to blade centre in the hitting plane, without the
## ball's own radius).
@export var bat_radius := 0.08
## Forgiving extra contact radius (m) on top of bat_radius + ball radius.
@export var bat_assist_radius := 0.06
## Half-thickness of the contact slab along the hitting-surface normal (m, ball centre).
@export var bat_contact_depth := 0.05
## Bat model scale on screen (arcade: the bat reads big in the foreground, ART_BIBLE 4).
@export var bat_visual_scale := 2.0
## Aim assist 0..1: how far a shot that would miss is pulled back onto the table.
@export var aim_assist := 0.6
## Target correction (m) available at aim_assist = 1.
@export var assist_reach := 0.45
## Swipe fit window (s) and ring-buffer length (s).
@export var swipe_window := 0.075
@export var swipe_history := 0.15
## Swipe speeds (m/s of bat in the hitting plane): below block_speed the stroke is a block;
## swipe_full_speed gives full power (power can overshoot to 1.25 on bigger swipes).
@export var block_speed := 0.6
@export var swipe_full_speed := 5.0
## Outgoing horizontal ball speed range (m/s) for drives, from power 0 to 1.
@export var shot_speed_min := 5.0
@export var shot_speed_max := 15.0
## Fraction of the incoming ball's horizontal speed added to a drive (physical rebound).
@export var shot_rebound := 0.1
## Lateral aim gain: target x = 0.3 * contact x + aim_width * sin(swipe angle).
@export var aim_width := 1.1
## Spin gains: rad/s of topspin/backspin per m/s of up/down swipe, sidespin per rad of turn.
@export var topspin_gain := 45.0
@export var backspin_gain := 40.0
@export var sidespin_gain := 90.0
## Fraction of the incoming spin vector carried through the contact.
@export var spin_carry := 0.25
## Off-centre accuracy loss: max landing error (m) at the very rim of the contact radius.
@export var offcentre_error := 0.3

# ---------------------------------------------------------------- bat pose (T013)

## Roll of the blade about the view axis (deg) at full lean: 0 at the body centre (x = 0),
## leaning outward toward the sides as roll = bat_max_roll_deg * tanh(x / bat_roll_softness).
## One face always toward the camera (no forehand/backhand flip). Same rule, mirrored, for the
## opponent's bat.
## T014a: 60 -> 88 with the softness 0.6 -> 1.0: roll 57 deg at the table's side edge (on
## screen the handle ~48 deg from vertical, Fury ref 1) and 77 deg at full reach (x = 1.35; on
## screen ~64 deg, handle toward level as in Fury ref 2). The T014 pose drew 51 deg of roll as
## only 22 deg on screen (see BatController._apply_basis).
@export var bat_max_roll_deg := 88.0
## Lateral distance (m) over which the roll eases in (tanh scale): at the table's side edge
## (x = 0.7625) roll = 0.64 * max.
@export var bat_roll_softness := 1.0
## Time (s) for the critically damped roll spring to reach 90 % of a step (no overshoot).
@export var bat_roll_tau := 0.06
## Visual arc: as the bat goes out to the sides it is drawn closer to the camera (along the
## cursor ray, so it stays exactly under the cursor), as if on a cylinder of this radius (m)
## round the body. Visual only: the contact point (physics) stays on the T003 hitting plane.
@export var bat_arc_radius := 1.1
## Fraction of the cylinder's depth used (1 = full cylinder of bat_arc_radius).
@export var bat_arc_depth := 0.5
## Lunge (m): on a fast swipe the drawn bat travels forward along the swipe and toward the
## net by up to this much, returning over ~0.2 s. Visual only.
@export var bat_lunge := 0.08
## Follow-through (m): after contact the drawn bat keeps travelling along the swipe by up to
## this much (and rolls further that way), then eases back. Visual only.
@export var bat_follow := 0.1
## Handle tilt (deg, T014): the blade is pitched about its own width axis so the tip leans
## away from the camera and the handle comes toward it (short, foreshortened, as in
## references/fury_ref_*.png). 0 = the T013 upright blade. The opponent's bat uses the same
## angle mirrored (its handle toward its own end). Visual only.
@export var bat_handle_tilt_deg := 28.0
## Handle length (T014a, visual only): the drawn handle (below the blade) is this fraction of
## the bat.glb handle (the mesh is squashed at runtime, the file is unchanged), so on screen it
## is about half the blade as in the Fury references. 1 = the T002 model.
@export var bat_handle_length := 0.68
## Player's black rubber override (T014a, visual only; BatController.black_rubber): albedo
## tint (multiplies the texture), specular (0..1, default material 0.5) and rim strength, so
## the face reads black/charcoal under every venue's key light with a faint edge sheen.
@export var bat_black_tint := 1.5
@export var bat_black_specular := 0.08
@export var bat_black_rim := 0.4
## Opponent's red rubber (T014a, visual only; BatController.red_rubber): emission energy of
## its red, so the face reads red from the far end in every venue.
@export var bat_red_emission := 0.12
## Contact recess (m, T014): as a ball arrives (within RECESS_T of the bat) the drawn bat eases
## back along the view ray (same spot on screen) to this far behind the contact point, so the
## ball is drawn in front of the blade at the contact frame instead of behind it; it returns
## right after. Visual only.
@export var bat_contact_recess := 0.16

# ---------------------------------------------------------------- bat height (T014)

## "auto" (default): the cursor moves the bat side to side (x) and forward / back (depth z),
## the bat's height follows the incoming ball by itself (scripts/player/auto_height.gd), and
## the bat stays under the cursor on screen. "manual": the T003 control, the bat on the 38 deg
## hitting surface (cursor up = higher and toward the net). Strokes read the same in both:
## the swipe is the cursor's motion mapped onto the T003 surface (HitSurface.brush_point).
@export var height_mode := "auto"
## Auto height spring: time (s) to cover 90 % of a step (critically damped, no overshoot).
@export var auto_height_t90 := 0.07
## Lead (s): the eased part of the height (after a jump of the goal) is shown this far ahead
## along its own decay, so it settles a little sooner (never overshoots). See auto_height.gd.
@export var auto_height_lead := 0.02
## Rest height above the table top (m) when no ball is coming.
@export var auto_neutral_height := 0.2

# ---------------------------------------------------------------- serves and matches (T004)

## Serve spin as a fraction of the drive spin gains (a serve is a short brush, not a drive).
@export var serve_spin_scale := 0.6
## Serve second-bounce depth on the receiver's half (m beyond the net) at power 0 / 1.
@export var serve_depth_min := 0.45
@export var serve_depth_max := 1.15
## Serve first-bounce depth on the server's own half (m from the net) at power 0 / 1.
@export var serve_first_min := 0.55
@export var serve_first_max := 1.0
## Toss height (m) above the hold point; the hold point sits this far up the hitting surface
## from the bat centre (above the blade on screen).
@export var toss_height := 0.3
@export var serve_hold_offset := 0.2
## Opponent wall bot (T004 placeholder for the T005 AI): return speed range (m/s).
@export var bot_speed_min := 8.0
@export var bot_speed_max := 11.5
