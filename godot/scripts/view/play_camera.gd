extends Camera3D
## Play camera (PLAN.md section 1, framing reference references/fury_ref_*.png): high behind
## the player's (+Z) end, the whole table in view, far end small, near end wide in the lower
## half, with free floor in the foreground for the big bat (T003). All numbers are exported so
## framing can be tuned without code.
##
## T003 retune with the bat in view: eye (0, 2.1, 4.0) -> target (0, 0.2, -0.6), FOV 34, near
## table edge ~0.53 of the screen width.
## T012 retune for the venues (T006 remaining problem: in play view the venue barely showed
## above the far barrier): the eye comes down 0.3 m and the view tilts up (target y 0.2 -> 0.4)
## with a slightly wider lens (FOV 36). The near edge keeps ~0.52 of the width at ~0.62 of the
## height, the far end moves from 0.26 to 0.34 of the height and the far barrier's top from
## 0.03 to ~0.18, so the top ~18 % of the screen shows the venue behind it (stands and fans,
## skyline, sea, cabinets), as in the framing references. The cursor -> bat mapping is a ray
## from this camera onto the hitting surface, so it follows the new pose by construction
## (tests/visual/t003_capture.gd gates re-run in T012).
##
## T012 extras:
##   start_intro(duration)   a fly-in from the venue's wide shot (high behind the player's
##                           right, the T006 overview) down to the play pose: match start and
##                           between games. update_view(dt) advances it; intro_active().
##   shake(strength, dur)    small camera shake (hit_fx.shake_requested), scaled by shake_scale
##                           (GameConfig.shake; 0 = off). Lens shift only (h/v offset).

## Eye position (m). Centred on the table axis.
@export var eye := Vector3(0.0, 1.8, 4.0)
## Point the camera looks at (m): beyond the net so the near end sits low.
@export var target := Vector3(0.0, 0.4, -0.6)
## Vertical field of view (degrees). With aspect "expand" a wider window shows more sides.
@export var fov_deg := 36.0

## Intro start pose: the T006 wide overview (tests/visual/t006_capture.gd --wide).
@export var intro_eye := Vector3(4.2, 4.4, 8.6)
@export var intro_target := Vector3(0.0, 0.6, -3.0)
@export var intro_fov := 60.0
## Camera shake: metres of lens shift at strength 1, and the user's scale (0 = off).
@export var shake_amount := 0.012
var shake_scale := 1.0

var _intro_t := -1.0
var _intro_len := 0.0
var _shake := 0.0
var _shake_t := 0.0
var _shake_len := 0.18
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	apply()


func apply() -> void:
	fov = fov_deg
	near = 0.05
	far = 200.0
	look_at_from_position(eye, target, Vector3.UP)


## Starts the fly-in from the wide shot (duration in real seconds).
func start_intro(duration: float = 2.4) -> void:
	_intro_t = 0.0
	_intro_len = maxf(0.1, duration)
	_pose_intro(0.0)


func intro_active() -> bool:
	return _intro_t >= 0.0


## Skips the rest of the intro (e.g. a click).
func end_intro() -> void:
	_intro_t = -1.0
	apply()


## Per frame (real seconds): intro and shake.
func update_view(dt: float) -> void:
	if _intro_t >= 0.0:
		_intro_t += dt
		if _intro_t >= _intro_len:
			end_intro()
		else:
			_pose_intro(_intro_t / _intro_len)
	var off := Vector2.ZERO
	if _shake_t > 0.0:
		_shake_t = maxf(0.0, _shake_t - dt)
		var a := _shake * shake_amount * shake_scale * (_shake_t / _shake_len)
		off = Vector2(_rng.randf_range(-a, a), _rng.randf_range(-a, a))
	h_offset = off.x
	v_offset = off.y


func shake(strength: float, duration: float = 0.18) -> void:
	if shake_scale <= 0.0:
		return
	_shake = maxf(_shake if _shake_t > 0.0 else 0.0, clampf(strength, 0.0, 1.0))
	_shake_len = maxf(0.05, duration)
	_shake_t = _shake_len


## Intro pose at u (0 = wide shot, 1 = play pose): eased position along a gentle arc, target
## and FOV eased with it.
func _pose_intro(u: float) -> void:
	var e := u * u * u * (u * (u * 6.0 - 15.0) + 10.0) # smootherstep
	var p := intro_eye.lerp(eye, e)
	p.y += sin(e * PI) * 0.6 # rise a little over the arc, so the court is never clipped
	var t := intro_target.lerp(target, e)
	fov = lerpf(intro_fov, fov_deg, e)
	look_at_from_position(p, t, Vector3.UP)


## Screen position of a world point in normalized 0..1 viewport coordinates (for tests).
func normalized_screen(p: Vector3) -> Vector2:
	var vs := get_viewport().get_visible_rect().size
	return unproject_position(p) / vs
