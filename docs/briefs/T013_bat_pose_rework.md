# T013 — Bat pose and motion rework: continuous roll, no forehand/backhand flip, arc movement

**Depends on:** T010 (done). Nothing runs in parallel.

## Why (user feedback, 2026-12-11)
The user compared our bat with Ping Pong Fury: "they don't just move vertically; when the paddle is in the middle it's straight up and smoothly rotates to a left and right angle; it doesn't flip sides." Our bat currently flips forehand/backhand (red/black) with hysteresis around a slow body follower (`scripts/player/bat_controller.gd` lines ~104–145, `FLIP_TAU`, `FLIP_HYSTERESIS`; same rule in `scripts/ai/opponent_bat_view.gd`), and its position moves mostly up/down the hitting plane.

## Research basis
No published description of Fury's controls exists (web search 2026-12-11: only real-sport grip guides and Table Tennis Touch reviews: "the paddle follows your finger precisely", "swipe up toward the ball to hit, faster = harder, drag sideways after contact for spin"). Evidence is the two reference frames:
- `references/fury_ref_1.png`: bat right of centre → blade top leans right, handle points down-left toward the player; the camera sees the **black** face.
- `references/fury_ref_2.png`: bat left of centre → blade top leans left, handle points down-right; the camera still sees the **black** face.
So: one face toward the camera always (red faces the net), the bat **rolls continuously with horizontal position** (upright at centre, leaning outward toward the sides, handle pointing back toward a virtual body/elbow below the camera), no side flip.

## Required
1. **Player bat pose** (`bat_controller.gd`), replacing the forehand/backhand flip entirely:
   - Roll (about the camera's view axis, i.e. the blade leans left/right on screen) = smooth function of the bat's x relative to a fixed body centre (x = 0, or a very slow follower ≤ 0.3 of the offset): 0° at centre, about ±40–50° at the table's side edges, eased (e.g. `roll = max_roll * tanh(x / k)`), continuous, no hysteresis, no sign change of the face.
   - Equivalent model welcome: the handle always points from the blade centre toward a virtual pivot (elbow) below and behind the bat (e.g. 0.45 m below, 0.35 m toward the camera from the hitting surface centre). Moving the bat sideways then rolls it naturally. Pick whichever looks best in captures; document.
   - Rotation is smoothed with a short critically-damped spring (≈ 40–70 ms) so it never snaps but stays responsive; position stays exactly under the cursor (no positional lag).
   - The camera always sees the same face (black), red toward the net.
   - Keep the existing face pitch with swipe (closes on topspin/upward, opens on backspin/downward) and the small yaw toward a sideways swipe, layered on top of the roll.
2. **Not just vertical** — motion that reads like an arm swing, layered visually (the physics contact point stays exactly at the cursor-mapped bat centre so hitting precision is unchanged):
   - **Arc**: as the bat goes out to the sides it also comes slightly back toward the camera/down (hitting surface curved around the body, e.g. a cylinder of radius ~0.9–1.2 m around the body pivot) — tune so near-table reach is unchanged; if the physics surface changes, re-run all T003 gates.
   - **Lunge**: on a fast swipe the bat travels forward toward the net along the swipe direction and returns over ~0.2 s (T003 had none; the old prototype had one).
   - **Follow-through**: after contact the bat keeps moving along the swipe direction and rolls a little further in that direction, then eases back.
3. **Opponent bat** (`opponent_bat_view.gd`): same continuous-roll rule mirrored (upright at its centre, leaning outward to its sides), remove its forehand/backhand flip; keep backswing/contact/follow-through phases, now driven along an arc. The player always sees the opponent's red face toward them.
4. Stroke model: forehand/backhand currently may influence shot logic (check `stroke_model.gd`, `ai_player.gd` plan `forehand`). Keep any gameplay meaning (if any) but decouple from visuals; no change to shot outcomes unless a test requires it — report.
5. Tuning dials in `tuning.gd`: `bat_max_roll_deg`, `bat_roll_softness`, `bat_roll_tau`, `bat_arc_radius`, `bat_lunge`, `bat_follow`.

## Files
Modify `scripts/player/bat_controller.gd`, `scripts/player/hit_surface.gd` (only if the arc is physical), `scripts/ai/opponent_bat_view.gd`, `scripts/sim/tuning.gd`, `scripts/fx/bat_ribbon.gd` (anchor follows the new pose), tests as needed. Create `tests/unit/test_t013_bat_pose.gd`, `tests/visual/t013_*.gd`, `docs/inspection/T013/**`. Document anything else.

## Acceptance test
1. `run_all.gd` passes (all 190 + new). T003 bot rally still ≥ 95/100; anti-tunnelling 100/100.
2. Unit: sweep cursor x across the screen in 200 steps → print roll angle per step: monotonic, continuous (max step change ≤ 2°), 0 ± 1° at centre, sign follows side, |roll| ≥ 35° at the table side edges; the camera-facing face never changes (dot(face_normal, to_camera) keeps one sign for all 200 steps). Same sweep for the opponent bat (mirrored). Spring: a step change in x reaches 90 % of the target roll within 80 ms, no overshoot > 5 %.
3. Visual strip `docs/inspection/T013/roll_strip.png`: the player bat at 7 x positions (far left → far right) from the play camera, side by side, plus `opponent_roll_strip.png`; compare with `references/fury_ref_1.png`/`fury_ref_2.png` (handle pointing back toward the player, blade leaning outward, same face visible). Also `swing_lunge.png` (mid-lunge) and a short frame sequence `swing_seq_*.png` of one fast cross-court swing. Iterate ≥ 3 times; describe each.
4. Negative: no frame anywhere in a 20 s soak where the visible face of either bat switches red↔black (sample every frame, print count = 0); ribbon never covers the ball.
5. Frame time unchanged within 0.3 ms avg.

## Report
Six headings, real output.
