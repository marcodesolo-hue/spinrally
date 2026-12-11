# T003 — Cursor bat, stroke model, hit model, ball machine practice

**Depends on:** T001 (done). Builds on `godot/scripts/sim/*`, `scripts/main.gd`, `scenes/main.tscn`, `scripts/view/play_camera.gd`, tests runner.

## Objective
The player can rally against a ball machine with the cursor: the bat follows the cursor, a swipe through the ball returns it with power, aim and spin taken from the swipe. This is the heart of the game; it must feel responsive and forgiving on a MacBook trackpad.

## Inputs
- `PLAN.md` §1, §4; `ART_BIBLE.md` §4; `AGENTS.md`.
- Framing references `references/fury_ref_*.png`: the bat sits big in the lower foreground, under the cursor.
- Ideas (read-only): `~/Projects/PingPong/public/js/shots.js`, `game.js` lines ~186–235 (cursor→plane mapping, swipe history) and README "Plays like" section.
- If `godot/assets/models/bat.glb` exists (from T002) use it for the player's bat; otherwise a placeholder.

## Required design
1. **Cursor → bat** (`scripts/player/bat_controller.gd`): mouse position ray-cast from the play camera onto a hitting surface: a plane tilted toward the net, about 0.2–0.3 m above the table near the player's end line, extending beyond the table sides (so wide balls are reachable). Moving the cursor up moves the bat higher and further toward the net. Bat follows with very little smoothing (latency budget: ≤ 1 frame visual lag). Use `Input.MOUSE_MODE_CONFINED_HIDDEN` during play; Esc releases. Mouse/trackpad sensitivity setting (scale about the screen centre) in `tuning.gd`/settings.
2. **Swipe sampling**: record bat world positions at the physics substep rate with timestamps (ring buffer ~150 ms); swipe velocity = robust fit (least-squares slope) over the last ~60–90 ms; curvature from the fit residual/turn for sidespin.
3. **Contact detection** in the sim (swept test between previous and current bat pose vs ball, so fast swipes can't tunnel); bat radius ~0.08 m plus a forgiving assist radius (tuning dial).
4. **Stroke → shot** (`scripts/player/stroke_model.gd`): not raw reflection only. Combine physics with intent: swipe speed → ball speed (clamped arcade range), swipe direction → aim on the opponent half, vertical component → topspin/backspin, curvature → sidespin, zero motion → block (returns with incoming pace damped). An **aim assist** (dial 0–1, default ~0.6) nudges the outgoing velocity so shots that would just miss land in. Off-centre hits lose accuracy. Use `BallSim.predict` to solve the assist.
5. **Ball machine** (`scripts/practice/ball_machine.gd`): at the far end, feeds varied balls (mixed, topspin, backspin, fast, wide) every ~1.6 s or after the previous ball dies. Simple visual (placeholder box + tube).
6. **Practice HUD** minimal (Label, ART_BIBLE §6 colours and Oswald/Inter only; the shared theme arrives in T004): returns in a row, best, last shot speed km/h and spin type. Proper HUD comes in T004.
7. Player bat visual pose: face tilts with the swipe (closes on topspin, opens on backspin), forehand/backhand side flips the face depending on cursor x relative to body centre. Ball shadow on table (blob) and bat shadow help depth.

8. **Camera retune with the bat in view** (`scripts/view/play_camera.gd`): T001 chose eye (0, 2.05, 3.4) → (0, 0.3, −0.7), FOV 46; the table then looks ~8 % smaller than in the references (`docs/inspection/T001/play_camera.png`). With the bat now in the foreground, adjust so the near table edge spans ~0.50–0.55 of screen width while keeping the whole table and the far end readable, and the bat big in the lower foreground. Retune the cursor→bat surface for this view.
9. T002's `godot/assets/models/bat.glb` may still be being revised by the art agent; load it at runtime by path so a newer export is picked up, and never edit files in `godot/assets/`.

## Constraints
- Files: create under `godot/scripts/player/`, `godot/scripts/practice/`, `godot/tests/unit/`, `godot/tests/visual/`, `docs/inspection/T003/`; modify `scripts/main.gd`, `scenes/main.tscn`, `scripts/sim/ball_sim.gd` (contact only), `scripts/sim/tuning.gd`. Anything else: explain why.
- Never touch `godot/assets/` except reading.
- Do not open the editor.

## Acceptance test
1. Headless unit tests (added to `run_all.gd`), all with printed numbers:
   a. Swipe fit: synthetic cursor path at constant 3 m/s gives velocity 3.00 ± 0.05; a 90 ms curved path gives non-zero curvature with the correct sign.
   b. Stroke mapping: for a fixed incoming ball, faster swipe → faster outgoing ball (monotonic over 5 speeds); upward swipe → topspin (spin sign), downward → backspin; leftward swipe → ball lands left of centre.
   c. **Bot rally test**: a scripted "player" that moves the bat to `predict()`'s interception point and swipes through it at a moderate speed returns ≥ 80 % of 100 ball-machine feeds (mixed drill) onto the opponent half. Print the %, and the breakdown by miss type.
   d. Anti-tunnelling: a 15 m/s swipe through a 10 m/s incoming ball always registers a hit (100/100).
   e. Negative: a stationary bat 30 cm away from the ball's path never registers a hit.
2. Windowed minimized test `tests/visual/t003_capture.gd`: inject mouse motion events for a swipe while a machine ball arrives; save `docs/inspection/T003/bat_ready.png` (bat big in the lower foreground, under the cursor position) and `docs/inspection/T003/after_hit.png` (ball travelling back). Compare bat size/placement with the references; iterate ≥ 3 times; describe iterations.
3. Measure input→bat latency: frames between a mouse motion event and the bat's rendered position change. Report it (target ≤ 1 frame).
4. No script errors in a 20 s minimized run.

## Rollback
Delete new files; `git checkout` the modified ones.

## Report
Six headings, real output.
