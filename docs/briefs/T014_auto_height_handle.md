# T014 — Cursor = side + forward/back, automatic bat height; handle tilt toward the camera

**Depends on:** T013 (done). Nothing runs in parallel.

## Why (user requests, 2026-12-11)
1. The user asked that the cursor control side-to-side and forward/back, with the bat's **height adjusting on its own** (like Ping Pong Fury), instead of today's fixed 38° slanted surface where cursor-up both raises the bat and moves it toward the net (`scripts/player/hit_surface.gd`, `bat_controller.gd`; T003 report).
2. `docs/inspection/T013/compare_refs.png`: Fury's handle is tilted toward the camera (short, foreshortened); ours hangs long and straight.

## Required
1. **Control mapping** (`hit_surface.gd`, `bat_controller.gd`, tuning dials):
   - Cursor x → bat x (as now, reach ±1.35 m).
   - Cursor y → bat **depth** z (forward toward the net / back from the end line), over a sensible range (e.g. from ~0.9 m behind the end line to ~0.35 m over the table), mapped through the play camera so the bat still sits **under the cursor on screen** (ray-cast the cursor onto a surface whose height is the auto height at that x/z — iterate 2–3 times or solve analytically).
   - **Auto height**: bat height y follows the incoming ball: when a ball is coming toward the player, use `BallSim.predict` to find the ball's height where its path crosses the bat's current (x, z) (or the nearest point of the path), and ease the bat height toward it with a fast critically-damped spring (≈ 60–90 ms) plus a small lead; when no ball is incoming, rest at a neutral height (~0.2 m above the table). Clamp to a range (table − 0.2 m … table + 0.9 m). During the serve, height follows the tossed ball.
   - A setting `height_mode`: `auto` (default) / `manual` (today's behaviour) in GameConfig + Settings screen, so the old control stays available.
   - The swipe velocity used for strokes must still come from real cursor motion: in auto mode the vertical (y) swipe component that today gives topspin/backspin comes from **cursor-y motion converted to a "brush" direction** (upward cursor movement during contact = brushing up = topspin; downward = backspin). Keep stroke semantics identical from the player's point of view: swipe up through the ball = topspin drive, swipe down = backspin push, faster = harder, sideways = aim, curve = sidespin. Document the mapping.
2. **Handle tilt**: tilt the blade's pitch back so the handle points toward the camera (foreshortened, like the Fury refs), keeping the T013 roll and never-flip rule; tune against `references/fury_ref_*.png` and `docs/inspection/T013/compare_refs.png`. Also stop the T013 lunge from hiding the ball at the contact frame (offset the lunge sideways or delay it by one frame after contact).
3. Opponent AI: unaffected physically; check its bat height already follows its plan; match the handle tilt visually (mirrored).
4. Tutorial and practice hints: update texts if the control description changes (still ART_BIBLE §6 UI).

## Files
Modify `scripts/player/hit_surface.gd`, `bat_controller.gd`, `stroke_model.gd` (only the swipe→brush mapping), `swipe_tracker.gd` if needed, `scripts/sim/tuning.gd`, `scripts/game_config.gd`, `scripts/ui/settings_screen.gd`, `scripts/ui/tutorial_screen.gd` (text only), `scripts/ai/opponent_bat_view.gd` (visual tilt), `scripts/main.gd` (wiring), tests. Create `tests/unit/test_t014_*.gd`, `tests/visual/t014_*.gd`, `docs/inspection/T014/**`. Document anything else.

## Acceptance test
1. `run_all.gd` passes. Re-run and report every T003 gate in auto mode **and** manual mode: bot rally ≥ 95/100 (bot now drives cursor x/y only and lets height auto-follow), anti-tunnelling 100/100, still-bat negative 0 hits, stroke mapping monotonic/spin-sign/aim tests.
2. Auto-height unit tests: for 100 machine feeds (mixed drill), print the bat-to-ball height error at the moment the ball reaches the bat's (x, z): median ≤ 2 cm, p95 ≤ 5 cm; no oscillation (spring overshoot ≤ 5 %); neutral height reached within 0.3 s after the ball leaves.
3. Bat under cursor: 0–1 px error across a 9×9 grid of cursor positions in auto mode (print max).
4. AI balance re-run (`t010_balance.gd`): L0 loses to the moderate bot, L3 beats it (bot now uses auto height).
5. Visual: `docs/inspection/T014/compare_refs.png` (ours vs Fury refs, handle foreshortened), `auto_height_seq_*.png` (bat rising to a high ball and dropping for a low one), contact frame with the ball visible. Iterate ≥ 3 times.
6. Settings: switching height mode persists across restart.
7. Negative: in auto mode the bat never moves vertically when no ball is incoming except toward neutral; never goes below table − 0.2 m.

## Report
Six headings, real output.
