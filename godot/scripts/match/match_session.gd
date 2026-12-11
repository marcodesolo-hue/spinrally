extends RefCounted
## A match against the wall bot (T004), free of nodes so the game scene and the headless
## bot-vs-wall test run the identical logic (same pattern as PracticeSession, T003).
## Each frame, update(dt, bat_pos):
##   1. records the player's bat path into the swipe tracker at the substep rate,
##   2. runs the phase: serve_ready (the ball rests above the player's bat until toss()),
##      toss (the ball rises ~0.3 m and falls; the bat is armed once it falls), bot_serve
##      (short wait, then the wall bot serves), rally, point_over (pause, ball keeps moving,
##      no rules), match_over,
##   3. steps the BallSim with the armed bat (player: swept from its previous to its new
##      position; bot: still at its planned crossing) and feeds every event to the referee,
##   4. on a decision: awards the point (MatchState), logs it, pauses, then sets up the next
##      serve (server from MatchState).
## The score changes only in _decide(), i.e. only when the referee has ended the rally.
## Returns the frame's session events:
##   {type: "serve_ready", server}  {type: "toss"}  {type: "retoss"}  {type: "whiff"}
##   {type: "hit", id, shot}  {type: "let"}
##   {type: "point", winner, reason, serve, rally, award: MatchState.award() result}
##   T012 (AI opponent): {type: "bot_toss"}  {type: "bot_retoss"}
## The raw BallSim events of the frame (bounces, net, floor, paddle) are in frame_sim_events.
##
## T012 opponent: pass an AiOpponent (scripts/match/ai_opponent.gd) as `p_ai` and the T005 AI
## plays instead of the wall bot: it serves with a toss (phase "bot_serve" holds the ball while
## its serve is prepared, "bot_toss" until it strikes), reads the ball after the player's
## stroke and is armed (the sim's swept bat follows its bat every frame) from the good bounce
## on its half, as in ai_rally.gd. Without p_ai the wall bot plays (T004 behaviour, tests).
## async_solves = true (with defer_strokes, T010: off by default) moves the player's stroke /
## serve solve to a worker thread: the ball waits at the contact point until the solve lands (normally the next frame),
## then the substeps since the contact are replayed with the solved ball, so the trajectory is
## exactly the inline one. The "hit" event is delivered when the solve lands.
## Preload it: const MatchSession := preload("res://scripts/match/match_session.gd")

const TS := preload("res://scripts/sim/table_spec.gd")
const Tuning := preload("res://scripts/sim/tuning.gd")
const HitSurface := preload("res://scripts/player/hit_surface.gd")
const SwipeTracker := preload("res://scripts/player/swipe_tracker.gd")
const StrokeModel := preload("res://scripts/player/stroke_model.gd")
const RallyReferee := preload("res://scripts/match/rally_referee.gd")
const MatchState := preload("res://scripts/match/match_state.gd")
const WallBot := preload("res://scripts/match/wall_bot.gd")
const AiOpponent := preload("res://scripts/match/ai_opponent.gd")

## Pause after a point (s) before the next serve; longer after a game.
const POINT_PAUSE := 1.4
const GAME_PAUSE := 2.4
## Wait (s) before the bot serves.
const BOT_SERVE_DELAY := 0.9
## A rally that produces no event for this long (s) is ended (stuck / resting ball).
const STUCK_AFTER := 3.0
## Upward swipe (m/s along the hitting surface) that tosses the ball while serve_ready, and the
## calm time after the ball returns to the hold (start, retoss, caught toss) before a flick
## counts, so the end of a missed swipe does not toss again at once.
const FLICK_SPEED := 1.2
const FLICK_CALM := 0.4
const STEP_SPEED := 3.0
const MAX_SHIFT := 0.8
const MIN_CONTACT_H := 0.06
const PLAYER := 0
const BOT := 1

var tuning: Tuning
var sim: BallSim
var referee: RallyReferee
var score: MatchState
var bot: WallBot
var stroke: StrokeModel
var swipe: SwipeTracker
## Real seconds since the session started.
var clock := 0.0
var phase := "idle"
var phase_until := 0.0
## Which bat the sim has armed: -1 none, 0 player, 1 bot.
var armed_id := -1
## Bot's planned contact {ok, pos, t (session clock)} for the opponent bat visual.
var bot_plan := {}
## Last referee decision, last shot per side, point log.
var last_decision := {}
var last_shot := {}
var point_log: Array = []
## Player step-in (as PracticeSession).
var surface_shift := 0.0
var shift_goal := 0.0
var lets := 0
var retosses := 0
var whiffs := 0
## Rallies ended by the stuck/resting fallback (referee.on_timeout()).
var timeouts := 0
var hits := [0, 0]
## Flick-to-toss enabled (the game scene also tosses on click).
var flick_toss := true
## T012: the AI opponent (null = wall bot), its clock (sim seconds) and bat centre this frame.
var ai: AiOpponent
var ai_clock := 0.0
var ai_bat := Vector3.ZERO
## T012: player solves on a worker thread (see top). Off by default (tests stay frame-exact).
var async_solves := false
## T010: with async_solves, also defer the strokes themselves (the player's stroke / serve solve
## and the AI's contact re-aim) to a worker, holding the ball on the bat until they land. Off:
## the T010 solver finishes inside the contact substep (worst ~2.5 ms), so the ball leaves the
## bat in the contact frame; async_solves then only covers the AI's reads and serve plans.
var defer_strokes := false
## Frames a deferred solve may take before the session blocks on it (a safety net: worker
## solves measured up to ~36 ms, i.e. 2-3 frames; blocking earlier caused 13-14 ms frames).
var async_max_frames := 12
## Raw sim events of the last update() (for sound / FX).
var frame_sim_events: Array = []
## Deferred-solve accounting: count, worst frames waited, forced waits, worst solve ms.
var solve_stats := {"deferred": 0, "frames_worst": 0, "forced": 0, "ms_worst": 0.0, "inline_ms_worst": 0.0, "settled": 0,
		"ai_inline_ms_worst": 0.0, "inline": 0}

var _bat := Vector3.ZERO
## T014: last point recorded into the swipe tracker (the bat centre, or the auto-height mode's
## brush point: update(dt, bat_pos, swipe_pos)).
var _swipe_p := Vector3.ZERO
var _frame_t0 := 0.0
var _frame_dt := 0.0
var _pending := {}
var _last_event_clock := 0.0
var _flick_after := 0.0
var _queue: Array = [] ## events raised outside update() (toss()), delivered by the next update()
var _ai_t0 := 0.0
var _deferred := {} ## {task, contact, sw, serve, ticks, frames, result, ms}
var _owed := 0.0


func _init(p_tuning: Tuning = null, best_of: int = 3, first_server: int = PLAYER,
		seed_value: int = 1, p_sim: BallSim = null, p_ai: AiOpponent = null) -> void:
	ai = p_ai
	tuning = p_tuning if p_tuning != null else Tuning.new()
	sim = p_sim if p_sim != null else BallSim.new(tuning)
	referee = RallyReferee.new()
	score = MatchState.new(best_of, first_server)
	bot = WallBot.new(tuning, seed_value)
	stroke = StrokeModel.new(tuning)
	swipe = SwipeTracker.new()
	sim.on_paddle_contact = _on_contact
	_bat = HitSurface.CENTRE
	_swipe_p = _bat
	sim.paddle_teleport(_bat)


## Starts the first point.
func start() -> Array:
	var out: Array = []
	_begin_point(out)
	return out


func reset_bat(p: Vector3, swipe_p: Vector3 = Vector3.INF) -> void:
	_bat = p
	_swipe_p = p if swipe_p == Vector3.INF else swipe_p
	if armed_id != BOT:
		sim.paddle_teleport(p)
	swipe.clear()


func current_swipe() -> Dictionary:
	return swipe.fit(clock, tuning.swipe_window, HitSurface.normal())


## Where the held ball rests for the player's serve: up the hitting surface from the bat.
func hold_position(bat_pos: Vector3) -> Vector3:
	return bat_pos + HitSurface.up_dir() * tuning.serve_hold_offset


## Tosses the held ball (click, or a flick in update()). Returns true if it was tossed.
func toss() -> bool:
	if phase != "serve_ready":
		return false
	var v0 := sqrt(2.0 * BallSim.G * tuning.gravity_scale * tuning.toss_height)
	sim.launch(hold_position(_bat), Vector3(0.0, v0, 0.0))
	phase = "toss"
	_last_event_clock = clock
	_queue.append({"type": "toss"})
	return true


## swipe_pos (T014): the point the swipe tracker records (auto height mode: the cursor's brush
## point, HitSurface.brush_point); default = bat_pos.
func update(dt: float, bat_pos: Vector3, swipe_pos: Vector3 = Vector3.INF) -> Array:
	var out: Array = _queue.duplicate()
	_queue.clear()
	var n := maxi(1, int(round(dt * tuning.speed_scale / BallSim.SUBSTEP)))
	var sp := bat_pos if swipe_pos == Vector3.INF else swipe_pos
	swipe.add_segment(clock, _swipe_p, clock + dt, sp, n)
	_swipe_p = sp
	_frame_t0 = clock
	_frame_dt = dt
	clock += dt
	_bat = bat_pos
	frame_sim_events = []
	if ai != null:
		var sim_dt := dt * tuning.speed_scale
		_ai_t0 = ai_clock
		ai_bat = ai.update(ai_clock + sim_dt, sim_dt, sim)
		ai_clock += sim_dt
	if not _deferred.is_empty():
		_poll_deferred(out)
	match phase:
		"serve_ready":
			sim.launch(hold_position(bat_pos), Vector3.ZERO)
			sim.paddle_teleport(bat_pos)
			if flick_toss and clock >= _flick_after:
				var sv := HitSurface.to_plane(current_swipe().vel)
				if sv.y > FLICK_SPEED and absf(sv.x) < sv.y:
					if toss():
						out.append_array(_queue)
						_queue.clear()
		"bot_serve":
			if ai != null:
				sim.launch(ai.serve_hold(), Vector3.ZERO)
				if clock >= phase_until and ai.serve_ready():
					_ai_toss(out)
			else:
				sim.launch(bot.serve_pos, Vector3.ZERO)
				if clock >= phase_until:
					_bot_serve(out)
		"point_over":
			_step(out)
			if clock >= phase_until:
				if score.over:
					phase = "match_over"
				else:
					_begin_point(out)
			return out
		"match_over":
			_step(out)
			return out
	if phase == "toss":
		if armed_id < 0 and sim.vel.y < 0.0:
			_arm_player()
		_step(out)
		if phase == "toss" and clock - _last_event_clock > STUCK_AFTER:
			_retoss(out)
	elif phase == "bot_toss":
		if armed_id < 0 and sim.vel.y < 0.0:
			_arm_ai()
		_step(out)
		if phase == "bot_toss" and clock - _last_event_clock > STUCK_AFTER:
			_retoss(out)
	elif phase == "rally":
		_step(out)
		if phase == "rally":
			var stuck := clock - _last_event_clock > STUCK_AFTER or sim.resting_on != "" \
					or sim.pos.length() > 30.0
			if stuck:
				timeouts += 1
				_decide(referee.on_timeout(), out)
	surface_shift = move_toward(surface_shift, shift_goal, STEP_SPEED * dt)
	return out


## Where the incoming ball will cross the player's (stepped-in) hitting surface after its
## bounce: {ok, pos, t (session clock)}. For bots and debug overlays.
func predict_crossing(max_t: float = 2.0) -> Dictionary:
	var pr := sim.predict(max_t)
	var c := HitSurface.find_crossing(pr.points, pr.times, pr.events, 0.1, true, shift_goal)
	if not c.get("ok", false):
		return {"ok": false}
	var now := sim.get_time()
	c["sim_t"] = c.t
	c["t"] = clock + (float(c.t) - now) / tuning.speed_scale
	return c


# ---------------------------------------------------------------- internals

func _step(out: Array) -> void:
	if armed_id == PLAYER:
		sim.paddle_target(_bat)
	elif armed_id == BOT and ai != null:
		sim.paddle_target(ai_bat)
	if not _deferred.is_empty():
		# The ball waits on the bat for the solve: owe the time, replay it when it lands.
		_owed += _frame_dt
		return
	var dt := _frame_dt + _owed
	_owed = 0.0
	var evs := sim.step(dt)
	for e in evs:
		frame_sim_events.append(e)
		_on_sim_event(e, out)


func _begin_point(out: Array) -> void:
	_disarm()
	referee.start_point(score.server)
	bot_plan = {}
	shift_goal = 0.0
	if ai != null:
		ai.reset(ai_clock)
	if score.server == PLAYER:
		if ai != null:
			ai.drop_serve()
		phase = "serve_ready"
		_flick_after = clock + FLICK_CALM
		sim.launch(hold_position(_bat), Vector3.ZERO)
	else:
		phase = "bot_serve"
		phase_until = clock + BOT_SERVE_DELAY
		if ai != null:
			ai.prepare_serve()
			sim.launch(ai.serve_hold(), Vector3.ZERO)
		else:
			sim.launch(bot.serve_pos, Vector3.ZERO)
	_last_event_clock = clock
	out.append({"type": "serve_ready", "server": score.server})


func _bot_serve(out: Array) -> void:
	var s := bot.next_serve()
	sim.launch(s.pos, s.vel, s.spin)
	bot.advance_serve_pos()
	phase = "rally"
	_last_event_clock = clock
	last_shot = s
	hits[BOT] += 1
	out.append({"type": "hit", "id": BOT, "shot": s, "serve": true})
	_decide(referee.on_event({"type": "paddle", "id": BOT, "pos": s.pos}), out)
	if phase == "rally":
		_arm_player()


## The AI tosses its prepared serve (it is armed once the toss falls, in update()).
func _ai_toss(out: Array) -> void:
	var toss: Dictionary = ai.begin_serve(ai_clock)
	sim.launch(toss.pos, toss.vel)
	phase = "bot_toss"
	_last_event_clock = clock
	out.append({"type": "bot_toss"})


## Arms the sim's swept bat on the AI's bat (its serve, or a good ball on its half).
func _arm_ai() -> void:
	sim.paddle_radius = tuning.bat_radius + TS.BALL_R + tuning.bat_assist_radius
	sim.paddle_half_depth = tuning.bat_contact_depth
	sim.paddle_normal = ai.ai.normal()
	sim.paddle_teleport(ai.ai.bat_pos)
	sim.paddle_armed = true
	armed_id = BOT


func _arm_player() -> void:
	sim.paddle_radius = tuning.bat_radius + TS.BALL_R + tuning.bat_assist_radius
	sim.paddle_half_depth = tuning.bat_contact_depth
	sim.paddle_normal = HitSurface.normal()
	sim.paddle_teleport(_bat)
	sim.paddle_armed = true
	armed_id = PLAYER
	if phase == "rally":
		shift_goal = _choose_shift()


func _arm_bot() -> void:
	bot_plan = {}
	var c := WallBot.plan_return(sim)
	if not c.get("ok", false):
		_disarm()
		return
	var now := sim.get_time()
	bot_plan = {"ok": true, "pos": c.pos, "t": clock + (float(c.t) - now) / tuning.speed_scale}
	sim.paddle_radius = 0.2
	sim.paddle_half_depth = 0.06
	sim.paddle_normal = WallBot.normal()
	sim.paddle_teleport(c.pos)
	sim.paddle_armed = true
	armed_id = BOT


func _disarm() -> void:
	sim.paddle_armed = false
	armed_id = -1


func _choose_shift() -> float:
	var pr := sim.predict(2.0)
	var k := 0.0
	while k <= MAX_SHIFT + 1e-6:
		var c := HitSurface.find_crossing(pr.points, pr.times, pr.events, 0.0, true, k)
		if c.get("ok", false) and c.pos.y >= TS.TOP_Y + MIN_CONTACT_H:
			return k
		k += 0.1
	return 0.0


## Sim contact callback: decides the outgoing ball (the sim reports a "paddle" event after).
func _on_contact(s: BallSim, contact: Dictionary) -> void:
	_pending = {"id": armed_id}
	if armed_id == BOT and ai != null and async_solves and defer_strokes:
		_defer_ai_strike(s, contact)
		return
	if armed_id == BOT and ai != null:
		var t_ai := Time.get_ticks_usec()
		ai.strike(s, contact)
		solve_stats.ai_inline_ms_worst = maxf(solve_stats.ai_inline_ms_worst, (Time.get_ticks_usec() - t_ai) / 1000.0)
		var st: Dictionary = ai.ai.last_stroke.duplicate()
		st["vel"] = s.vel
		st["spin"] = s.spin
		st["contact"] = contact
		st["speed_kmh"] = s.vel.length() * 3.6
		_pending["shot"] = st
		return
	if armed_id == BOT:
		var r := bot.return_shot(contact)
		s.vel = r.vel
		s.spin = r.spin
		_pending["shot"] = r
		return
	var tc := _frame_t0 + float(contact.frame_frac) * _frame_dt
	var sw := swipe.fit(tc, tuning.swipe_window, HitSurface.normal())
	if async_solves and defer_strokes:
		var serve := phase == "toss"
		if not (serve and HitSurface.to_plane(sw.get("vel", Vector3.ZERO)).length() < tuning.block_speed):
			_defer_solve(s, contact, sw, serve)
			return
	var t_solve := Time.get_ticks_usec()
	var shot: Dictionary
	if phase == "toss":
		shot = stroke.compute_serve(contact, sw, TS.SIDE_PLAYER)
		if shot.get("whiff", false):
			s.vel = Vector3(0.0, 0.4, 0.0) # a still bat just catches the toss
			s.spin = Vector3.ZERO
			_pending["whiff"] = true
			return
	else:
		shot = stroke.compute(contact, sw)
	shot["swipe"] = sw
	shot["contact"] = contact
	s.vel = shot.vel
	s.spin = shot.spin
	_pending["shot"] = shot
	solve_stats.inline += 1
	solve_stats.inline_ms_worst = maxf(solve_stats.inline_ms_worst, (Time.get_ticks_usec() - t_solve) / 1000.0)


## Starts the player's stroke solve on a worker; the ball rests at the contact until it lands.
func _defer_solve(s: BallSim, contact: Dictionary, sw: Dictionary, serve: bool) -> void:
	var job := {"contact": contact, "sw": sw, "serve": serve, "ticks": s.ticks, "frames": 0,
			"result": {}, "ms": 0.0, "task": -1}
	var st := stroke
	var run := func() -> void:
		var t0 := Time.get_ticks_usec()
		var shot: Dictionary = st.compute_serve(contact, sw, TS.SIDE_PLAYER) if serve else st.compute(contact, sw)
		shot["swipe"] = sw
		shot["contact"] = contact
		job.result = shot
		job.ms = (Time.get_ticks_usec() - t0) / 1000.0
	job.task = WorkerThreadPool.add_task(run, true, "stroke_solve")
	_deferred = job
	solve_stats.deferred += 1
	s.vel = Vector3.ZERO
	s.spin = Vector3.ZERO
	_pending["deferred"] = true


## As _defer_solve, for the AI's stroke (its contact-time re-aim, up to ~8 ms).
func _defer_ai_strike(s: BallSim, contact: Dictionary) -> void:
	var aj: Dictionary = ai.strike_job(contact)
	var job := {"contact": contact, "serve": phase == "bot_toss", "ticks": s.ticks, "frames": 0,
			"result": {}, "ms": 0.0, "task": -1, "id": BOT, "ai_job": aj}
	job.task = WorkerThreadPool.add_task(aj.run, true, "ai_strike")
	_deferred = job
	solve_stats.deferred += 1
	s.vel = Vector3.ZERO
	s.spin = Vector3.ZERO
	_pending["deferred"] = true


## Lands a finished (or overdue) deferred solve: the ball leaves the contact point with the
## solved velocity and the substeps since the contact are replayed.
func _poll_deferred(out: Array) -> void:
	var job := _deferred
	var task: int = job.task
	if not WorkerThreadPool.is_task_completed(task):
		job.frames += 1
		if job.frames < async_max_frames:
			return
		solve_stats.forced += 1
	WorkerThreadPool.wait_for_task_completion(task)
	_deferred = {}
	solve_stats.frames_worst = maxi(solve_stats.frames_worst, int(job.frames))
	var id: int = job.get("id", PLAYER)
	var shot: Dictionary = job.result
	if id == BOT:
		var r: Dictionary = ai.strike_apply(job.ai_job)
		job.ms = job.ai_job.res.ms
		shot = ai.ai.last_stroke.duplicate()
		shot["vel"] = r.vel
		shot["spin"] = r.spin
		shot["contact"] = job.contact
		shot["speed_kmh"] = (r.vel as Vector3).length() * 3.6
	var c: Dictionary = job.contact
	var k := sim.ticks - int(job.ticks)
	sim.pos = c.pos
	sim.vel = shot.vel
	sim.spin = shot.spin
	sim.ticks = int(job.ticks)
	sim.resting_on = ""
	var after: Dictionary = job.get("after", {})
	var evs: Array = []
	# Replay with the paddle off: _substep() would test the ball against the bat segment cached
	# from the contact substep (the striker's bat), while the session has since armed the other
	# side, which cannot reach the ball within the rest of the contact frame anyway.
	var armed := sim.paddle_armed
	sim.paddle_armed = false
	for i in k:
		sim._prev_pos = sim.pos
		sim._substep(evs)
	sim._prev_pos = sim.pos
	sim.paddle_armed = armed
	if not after.is_empty() and phase == "rally":
		_after_hit(int(after.id), float(after.ai_t0))
	solve_stats.ms_worst = maxf(solve_stats.ms_worst, float(job.ms))
	last_shot = shot
	out.append({"type": "hit", "id": id, "shot": shot, "serve": job.serve})
	for e in evs:
		frame_sim_events.append(e)
		_on_sim_event(e, out)


## A decision (point, let, retoss) while a solve is still on a worker: wait for it, adopt its
## shot (the ball flies off as struck, its hit event precedes the decision) without replaying
## substeps, so nothing from the finished point leaks into the next one.
func _settle_deferred(out: Array) -> void:
	if _deferred.is_empty():
		return
	var job := _deferred
	_deferred = {}
	_owed = 0.0
	WorkerThreadPool.wait_for_task_completion(int(job.task))
	solve_stats.settled += 1
	var id: int = job.get("id", PLAYER)
	var shot: Dictionary = job.result
	if id == BOT:
		var r: Dictionary = ai.strike_apply(job.ai_job)
		shot = ai.ai.last_stroke.duplicate()
		shot["vel"] = r.vel
		shot["spin"] = r.spin
		shot["contact"] = job.contact
	sim.vel = shot.get("vel", Vector3.ZERO)
	sim.spin = shot.get("spin", Vector3.ZERO)
	last_shot = shot
	out.append({"type": "hit", "id": id, "shot": shot, "serve": job.serve})


## Arms / notifies the side that must answer a hit by `id` (contact at AI clock t0).
func _after_hit(id: int, t0: float) -> void:
	if id == PLAYER:
		if ai != null:
			_disarm()
			ai.on_opponent_hit(t0)
		else:
			_arm_bot()
	else:
		_arm_player()


func _on_sim_event(e: Dictionary, out: Array) -> void:
	if phase in ["point_over", "match_over"]:
		return
	_last_event_clock = clock
	if e.type == "paddle":
		var id: int = _pending.get("id", armed_id)
		if _pending.get("whiff", false):
			_pending = {}
			whiffs += 1
			_disarm()
			phase = "serve_ready"
			_flick_after = clock + FLICK_CALM
			out.append({"type": "whiff"})
			return
		var shot: Dictionary = _pending.get("shot", {})
		var deferred: bool = _pending.get("deferred", false)
		_pending = {}
		armed_id = -1
		hits[id] += 1
		var was_toss := phase == "toss" or phase == "bot_toss"
		if was_toss:
			phase = "rally"
		if not deferred:
			last_shot = shot
			out.append({"type": "hit", "id": id, "shot": shot, "serve": was_toss})
		var ev := e.duplicate()
		ev["id"] = id
		_decide(referee.on_event(ev), out)
		if phase == "rally":
			if deferred and not _deferred.is_empty():
				# The ball waits on the bat for the solve: the other side is armed / told only when
				# it lands (_after_deferred), with the contact-time clock, so nobody (the AI's read,
				# a predict_crossing() caller such as the PlayerBot) sees the held ball.
				_disarm()
				_deferred["after"] = {"id": id, "ai_t0": _ai_t0}
			else:
				_after_hit(id, _ai_t0)
		return
	var d := referee.on_event(e)
	_decide(d, out)
	# T012: the AI is armed from the good bounce on its half (ai_rally.gd), and reads it.
	if ai != null and phase == "rally" and e.type == "table" and armed_id != BOT \
			and referee.landed and referee.last_hitter == PLAYER:
		_arm_ai()
		ai.on_bounce(sim, ai_clock)


func _decide(d: Dictionary, out: Array) -> void:
	if d.is_empty():
		return
	last_decision = d
	_settle_deferred(out)
	if d.get("retoss", false):
		_retoss(out)
		return
	_disarm()
	if ai != null:
		ai.end_point()
	if d.get("let", false):
		lets += 1
		point_log.append({"let": true, "server": score.server, "clock": clock})
		phase = "point_over"
		phase_until = clock + POINT_PAUSE
		out.append({"type": "let"})
		if ai != null and score.server == BOT:
			ai.prepare_serve() # solved during the pause
		# Same server replays the point (the score is untouched).
		return
	var aw := score.award(int(d.winner))
	if ai != null and not score.over and score.server == BOT:
		ai.prepare_serve() # solved during the pause, not in the serve frame
	point_log.append({"winner": d.winner, "reason": d.reason, "serve": d.serve, "rally": d.rally,
			"server": referee.server, "score": aw.points, "games": aw.games, "clock": clock})
	phase = "point_over"
	phase_until = clock + (GAME_PAUSE if aw.game_over else POINT_PAUSE)
	var ev := d.duplicate()
	ev["type"] = "point"
	ev["award"] = aw
	out.append(ev)


func _retoss(out: Array) -> void:
	retosses += 1
	_disarm()
	referee.start_point(score.server)
	_last_event_clock = clock
	if ai != null and score.server == BOT:
		ai.reset(ai_clock)
		ai.prepare_serve()
		phase = "bot_serve"
		phase_until = clock + BOT_SERVE_DELAY
		sim.launch(ai.serve_hold(), Vector3.ZERO)
		out.append({"type": "bot_retoss"})
		return
	phase = "serve_ready"
	_flick_after = clock + FLICK_CALM
	out.append({"type": "retoss"})


## Waits for worker tasks (call before dropping the session).
func shutdown() -> void:
	if not _deferred.is_empty():
		WorkerThreadPool.wait_for_task_completion(int(_deferred.task))
		_deferred = {}
	if ai != null:
		ai.shutdown()
