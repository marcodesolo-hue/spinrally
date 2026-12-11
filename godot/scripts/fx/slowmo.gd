extends Node
## Slow-motion helper (T008): request(duration, scale) eases the game into slow motion, holds,
## and eases back out, e.g. for match-point winners or a smash replay.
##
## How: it scales the SIM, not the engine. It writes `tuning.speed_scale` (simulated seconds per
## real second, an existing dial of scripts/sim/tuning.gd; that file is read, not changed). The
## ball sim keeps its fixed 1/240 s substeps and simply runs fewer of them per real second, so
## every trajectory, bounce and prediction is the same as at full speed (deterministic substep
## count per simulated second). Engine.time_scale was rejected: the match/practice sessions
## record swipe samples on a clock advanced by the frame delta (match_session.gd tick), and
## Engine.time_scale shrinks that delta, so the same hand movement would read 1/scale times
## faster (overpowered shots); it would also slow UI tweens and every other _process user.
## FX that should slow down too read current_factor() (e.g. hit_fx.time_scale).
##
## Real time drives it: _process delta is unaffected because Engine.time_scale is untouched.
##
## API
##   setup(tuning)                    the Tuning resource the ball sim uses
##   request(duration, scale)         duration in real seconds (ramps included), scale e.g. 0.3
##   cancel()                         ease out now
##   current_factor() -> float        1.0 normal .. scale in full slow motion
##   factor_at(t) -> float            the curve at t real seconds into the request (tests)
##   signals started, finished
##
## Preload it: const SlowMo := preload("res://scripts/fx/slowmo.gd")

signal started(scale: float, duration: float)
signal finished

const Tuning := preload("res://scripts/sim/tuning.gd")

## Ease-in and ease-out times (real s). Compressed proportionally for very short requests.
@export var ease_in := 0.12
@export var ease_out := 0.3
@export var autoplay := true

var tuning: Tuning
var active := false
var base_scale := 1.0
var target := 1.0
var duration := 0.0
var elapsed := 0.0
var _factor := 1.0


func setup(p_tuning: Tuning) -> void:
	tuning = p_tuning


func request(p_duration: float, scale: float) -> void:
	if tuning == null:
		push_warning("SlowMo.request before setup(tuning)")
		return
	scale = clampf(scale, 0.02, 1.0)
	if active:
		# Overlapping request: keep the deeper scale, restart the hold from the current factor.
		target = minf(target, scale)
		duration = maxf(duration - elapsed, p_duration)
		elapsed = minf(elapsed, _ramp_in_time())
	else:
		base_scale = tuning.speed_scale
		target = scale
		duration = maxf(p_duration, 0.01)
		elapsed = 0.0
		active = true
	started.emit(target, duration)


func cancel() -> void:
	if active:
		elapsed = maxf(elapsed, duration - _ramp_out_time())


func current_factor() -> float:
	return _factor


func _process(delta: float) -> void:
	if autoplay:
		advance(delta)


## Advances by real seconds and writes the sim speed.
func advance(real_dt: float) -> void:
	if not active:
		return
	elapsed += real_dt
	if elapsed >= duration:
		active = false
		_factor = 1.0
		tuning.speed_scale = base_scale
		finished.emit()
		return
	_factor = factor_at(elapsed)
	tuning.speed_scale = base_scale * _factor


func _ramp_in_time() -> float:
	var total := ease_in + ease_out
	return ease_in * minf(1.0, duration / total) if total > 0.0 else 0.0


func _ramp_out_time() -> float:
	var total := ease_in + ease_out
	return ease_out * minf(1.0, duration / total) if total > 0.0 else 0.0


## The eased curve: 1 -> target over the ramp-in (smoothstep), hold, target -> 1 over the
## ramp-out (smoothstep). t in real seconds since the request.
func factor_at(t: float) -> float:
	var ri := _ramp_in_time()
	var ro := _ramp_out_time()
	var w := 1.0
	if t <= 0.0:
		w = 0.0
	elif t < ri:
		w = smoothstep(0.0, ri, t)
	elif t > duration - ro:
		w = 1.0 - smoothstep(duration - ro, duration, t)
	if t >= duration:
		w = 0.0
	return lerpf(1.0, target, w)
