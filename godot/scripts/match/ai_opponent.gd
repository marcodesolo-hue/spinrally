extends RefCounted
## T012: the T005 AI (ai_player.gd) as the match opponent, behind MatchSession. Owns the
## AiPlayer and moves its two expensive computations off the frame:
##   - reads (perceive + plan + shot solve, up to ~22 ms, T005 report) and re-reads,
##   - the serve plan (toss + ShotSolver.solve_serve, up to ~27 ms), which is precomputed
##     during the between-points pause (prepare_serve()) and only adopted at the serve.
## Each job runs on a *clone* of the AI (same profile, RNG state, anchor, clock and plan) over a
## copy of the ball sim, on a WorkerThreadPool task; the live AI is never touched by the
## worker. When the task is done (poll(), next frame) its plan, status and RNG state are
## copied back, so the result is exactly what the inline call would have produced, only
## applied a frame or two later (the bat keeps drifting toward its ready position meanwhile,
## like a slightly longer reaction). With threaded = false every job runs inline at once
## (headless tests: deterministic frame for frame).
## Preload it: const AiOpponent := preload("res://scripts/match/ai_opponent.gd")

const TS := preload("res://scripts/sim/table_spec.gd")
const Tuning := preload("res://scripts/sim/tuning.gd")
const AiPlayer := preload("res://scripts/ai/ai_player.gd")

var ai: AiPlayer
var threaded := false
## Job accounting (tests / reports).
var stats := {"reads": 0, "rereads": 0, "async": 0, "waited": 0, "wait_ms_worst": 0.0,
		"job_ms_worst": 0.0, "serves_ready": 0, "serves_inline": 0, "discarded": 0}

var _job := {} ## {task, clone, kind, gen, done, ms}
var _serve := {} ## {task, clone, toss, done, ms}
var _gen := 0


func _init(profile: Resource, p_tuning: Tuning, seed_value: int = 1, p_threaded: bool = false) -> void:
	ai = AiPlayer.new(profile, p_tuning, TS.SIDE_OPPONENT, seed_value)
	ai.keep_stroke_log = false
	ai.decide_hook = _on_decide
	threaded = p_threaded


## A copy of the live AI that a worker may run freely.
func _clone() -> AiPlayer:
	var c := AiPlayer.new(ai.profile, ai.tuning, ai.side, 1)
	c.rng.state = ai.rng.state
	c.anchor = ai.anchor
	c.anchor_vel = ai.anchor_vel
	c.bat_pos = ai.bat_pos
	c.swing_off = ai.swing_off
	c.clock = ai.clock
	c.plan = ai.plan.duplicate()
	c.status = ai.status
	c.keep_stroke_log = false
	return c


# ---------------------------------------------------------------- reads

func _on_decide(kind: String, sim: BallSim) -> void:
	_finish_job() # never two reads in flight
	var c := _clone()
	var simc := sim.duplicate_sim()
	var job := {"clone": c, "kind": kind, "gen": _gen, "done": false, "ms": 0.0, "task": -1}
	var run := func() -> void:
		var t0 := Time.get_ticks_usec()
		if kind == "reread":
			c._reread(simc)
		else:
			c._decide(simc, kind == "left")
		job.ms = (Time.get_ticks_usec() - t0) / 1000.0
	if kind == "reread":
		stats.rereads += 1
	else:
		stats.reads += 1
	_job = job
	if threaded:
		stats.async += 1
		job.task = WorkerThreadPool.add_task(run, true, "ai_read")
	else:
		run.call()
		_apply_job()


func _apply_job() -> void:
	var job := _job
	_job = {}
	if job.is_empty():
		return
	if int(job.task) >= 0:
		WorkerThreadPool.wait_for_task_completion(int(job.task))
	stats.job_ms_worst = maxf(stats.job_ms_worst, float(job.ms))
	if int(job.gen) != _gen:
		stats.discarded += 1
		return
	var c: AiPlayer = job.clone
	ai.plan = c.plan
	ai.status = c.status
	ai.rng.state = c.rng.state
	ai._record(float(job.ms), "reread" if job.kind == "reread" else "read")


## Applies a finished read; blocks on an unfinished one (counted in stats.waited).
func _finish_job() -> void:
	if _job.is_empty():
		return
	if int(_job.task) >= 0 and not WorkerThreadPool.is_task_completed(int(_job.task)):
		var t0 := Time.get_ticks_usec()
		WorkerThreadPool.wait_for_task_completion(int(_job.task))
		_job.task = -1
		stats.waited += 1
		stats.wait_ms_worst = maxf(stats.wait_ms_worst, (Time.get_ticks_usec() - t0) / 1000.0)
	_apply_job()


## Per frame, before update(): adopt finished worker results.
func poll() -> void:
	if not _job.is_empty() and int(_job.task) >= 0 and WorkerThreadPool.is_task_completed(int(_job.task)):
		_apply_job()
	if not _serve.is_empty() and not _serve.done and int(_serve.task) >= 0 \
			and WorkerThreadPool.is_task_completed(int(_serve.task)):
		WorkerThreadPool.wait_for_task_completion(int(_serve.task))
		_serve.task = -1
		_serve.done = true


func busy() -> bool:
	return not _job.is_empty()


# ---------------------------------------------------------------- match hooks

## Advances the bat to clock t_end (sim seconds) and returns its centre.
func update(t_end: float, dt: float, sim: BallSim) -> Vector3:
	poll()
	return ai.update(t_end, dt, sim)


func on_opponent_hit(t: float) -> void:
	_finish_job()
	ai.on_opponent_hit(t)


func on_bounce(sim: BallSim, t: float) -> void:
	# A read still in flight must land first: the bounce may re-read from its plan.
	_finish_job()
	ai.on_bounce(sim, t)


func strike(s: BallSim, contact: Dictionary) -> void:
	_finish_job()
	ai.strike(s, contact)


## Deferred strike (MatchSession async_solves): returns a job whose `run` callable computes the
## stroke on a clone (worker thread); strike_apply(job) then adopts it and returns {vel, spin}.
## The live AI is marked "struck" at once, so its bat recovers as after an inline strike.
func strike_job(contact: Dictionary) -> Dictionary:
	_finish_job()
	var c := _clone()
	ai.status = "struck"
	var dummy := BallSim.new(ai.tuning)
	dummy.vel = contact.vel
	dummy.spin = contact.spin
	# The lambda writes its timing into `res`, never into `job` itself: a job holding a lambda that
	# captures the job is a reference cycle (leaked clone + sim at exit).
	var res := {"ms": 0.0}
	var run := func() -> void:
		var t0 := Time.get_ticks_usec()
		c.strike(dummy, contact)
		res.ms = (Time.get_ticks_usec() - t0) / 1000.0
	return {"clone": c, "dummy": dummy, "res": res, "run": run}


func strike_apply(job: Dictionary) -> Dictionary:
	var c: AiPlayer = job.clone
	ai.rng.state = c.rng.state
	ai.status = c.status
	ai.last_stroke = c.last_stroke
	ai.near_half_contacts += c.near_half_contacts
	var ms: float = job.res.ms
	ai._record(ms, "strike")
	stats.job_ms_worst = maxf(stats.job_ms_worst, ms)
	var d: BallSim = job.dummy
	return {"vel": d.vel, "spin": d.spin}


## The point is over: drop reads in flight, forget the plan's pending read.
func end_point() -> void:
	_gen += 1
	if not _job.is_empty():
		_apply_job() # waits for the worker, then discards (gen changed)
	ai.read_at = -1.0


## Back to the ready position (start of a point).
func reset(t: float) -> void:
	end_point()
	ai.reset()
	ai.clock = t


# ---------------------------------------------------------------- serve

## Starts solving the next serve now (call in the pause before the AI serves).
func prepare_serve() -> void:
	if not _serve.is_empty():
		return
	_finish_job()
	var c := _clone()
	c.plan = {}
	var srv := {"clone": c, "toss": {}, "done": false, "ms": 0.0, "task": -1}
	var run := func() -> void:
		var t0 := Time.get_ticks_usec()
		srv.toss = c.begin_serve(0.0)
		srv.ms = (Time.get_ticks_usec() - t0) / 1000.0
	_serve = srv
	if threaded:
		srv.task = WorkerThreadPool.add_task(run, true, "ai_serve")
	else:
		run.call()
		srv.done = true


func serve_ready() -> bool:
	poll()
	return not _serve.is_empty() and _serve.done


## Where the AI holds the ball before its serve (the prepared toss position).
func serve_hold() -> Vector3:
	if not _serve.is_empty() and _serve.done:
		return _serve.toss.pos
	return Vector3(0.0, TS.TOP_Y + AiPlayer.SERVE_HOLD_H, -(TS.HALF_L + AiPlayer.SERVE_BEHIND))


## Adopts the prepared serve at clock t (sim seconds): the AI's plan, bat and RNG become what
## ai.begin_serve(t) would have produced. Returns the toss {pos, vel}.
func begin_serve(t: float) -> Dictionary:
	if _serve.is_empty():
		stats.serves_inline += 1
		var was := threaded
		threaded = false
		prepare_serve()
		threaded = was
	elif not _serve.done:
		WorkerThreadPool.wait_for_task_completion(int(_serve.task))
		_serve.task = -1
		_serve.done = true
		stats.waited += 1
	else:
		stats.serves_ready += 1
	var srv := _serve
	_serve = {}
	var c: AiPlayer = srv.clone
	ai.rng.state = c.rng.state
	ai.clock = t
	ai.read_at = -1.0
	ai.plan = c.plan
	ai.plan["tc"] = float(c.plan.tc) + t
	ai.anchor = c.anchor
	ai.anchor_vel = Vector3.ZERO
	ai.swing_off = Vector3.ZERO
	ai.bat_pos = ai.anchor
	ai.status = "idle"
	ai._record(float(srv.ms), "serve")
	stats.job_ms_worst = maxf(stats.job_ms_worst, float(srv.ms))
	return srv.toss


## Throws away a prepared serve (e.g. the server changed).
func drop_serve() -> void:
	if _serve.is_empty():
		return
	if int(_serve.task) >= 0:
		WorkerThreadPool.wait_for_task_completion(int(_serve.task))
	_serve = {}


## Waits for every worker task (call before freeing the session).
func shutdown() -> void:
	_gen += 1
	if not _job.is_empty():
		_apply_job()
	drop_serve()
