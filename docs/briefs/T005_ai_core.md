# T005 — AI opponent core (4 levels, 3 styles) + expressive floating opponent bat

**Depends on:** T001, T003 (done). **Runs in parallel with:** T004 (it owns `scripts/main.gd`, `scenes/main.tscn`, `scripts/match/`, `scripts/ui/`, `scenes/ui/`, `ui/`, and is editing `scripts/sim/ball_sim.gd`, `scripts/sim/tuning.gd`, `scripts/player/shot_solver.gd`, `scripts/player/stroke_model.gd`). You must not modify any of those. Read them freely; if their API changes under you mid-task, adapt. Wiring the AI into the live match is a later task (T012), so you build the AI as a self-contained, tested module plus a standalone demo scene.

## Objective
A computer opponent that plays real rallies from the far end (side 1, −Z) using the same physics, at 4 difficulty levels and 3 play styles, controlling a **floating bat only** (AGENTS rule 11: no body/arm). Its bat moves and swings expressively so the player can read what it's doing.

## Inputs
`PLAN.md`, `AGENTS.md` (rule 11), `ART_BIBLE.md` §4; reports `docs/reports/T001_*.md`, `T003_*.md`. Code: `scripts/sim/ball_sim.gd` (`predict`, `apply_paddle_hit`/contact), `scripts/player/shot_solver.gd` (elevation solve), `scripts/player/stroke_model.gd`. Ideas (read-only): `~/Projects/PingPong/public/js/ai.js` and `tests/style_test.js`, `ai_test.js` there (it had levels with measured win rates and attacker/defender/all-round styles).

## Required design
- `scripts/ai/ai_profile.gd` (Resource): reaction time, move speed/accel, position error, aim error (scaled by incoming ball difficulty: speed + spin), pace range, spin usage, aggression (smash chance on high balls), preferred depth (attacker close/defender back with chops), serve repertoire.
- `scripts/ai/ai_player.gd`: each time the ball is hit toward it, predicts with `BallSim.predict` (with reaction delay and perception noise), chooses an interception point (on the rise/top of bounce/dropping per style), moves its bat there with acceleration limits, chooses a target and shot type, and strikes using the same shot solver path as the player so physics stays consistent. Errors come from honest noise (aim, timing, unreachable balls), not scripted coin flips; a small explicit "unforced error" probability per level is OK if documented.
- Serves: short/long, top/back/side variety, legal (own side first).
- 4 levels (`ai/levels/level_0..3.tres`) × 3 styles (`allround`, `attacker`, `defender`).
- `scripts/ai/opponent_bat_view.gd`: drives a Node3D with the T002 bat (`godot/assets/models/bat.glb`, loaded by path) from the AI state: anticipation lean, backswing before contact, follow-through after, forehand/backhand side flip, idle bob, a small celebration wiggle hook `celebrate()` and a disappointed droop hook `sulk()`. Must be readable from the play camera at the far end (bat scaled like the player's, ~2×).
- Standalone demo `scenes/ai_demo.tscn` + `scripts/ai/ai_demo.gd`: AI vs a mirrored AI (or vs the T003 test bot on the near side) rallying on a placeholder table with the play camera, for screenshots.

## Files
Create only: `godot/scripts/ai/**`, `godot/ai/levels/**`, `godot/scenes/ai_demo.tscn`, `godot/tests/unit/test_ai*.gd`, `godot/tests/visual/t005_*.gd`, `docs/inspection/T005/**`.

## Acceptance test
1. `run_all.gd` passes (existing + new).
2. Headless: AI (near side, mirrored) vs AI rallies 200 balls per level; print rally length distribution and error breakdown per level. Higher levels must have longer average rallies.
3. Headless: AI level k vs a fixed reference opponent (level 1 all-round) over ≥ 30 simulated games per level: win rate strictly increases with level; print the table. Level 0 should lose most games, level 3 win most.
4. Styles: attacker stands closer and hits faster on average than defender; defender uses more backspin; print the numbers.
5. Serve legality: 200 AI serves per level: ≥ 95 % legal at level 0, ≥ 99 % at level 3; print.
6. Return of the T003 player-bot's shots: AI level 3 returns ≥ 85 % of the bot's moderate shots; level 0 returns 40–70 %.
7. Determinism: the same seed gives the same rally.
8. Negative: the AI never contacts the ball on the near half (z > 0) and never moves faster than its profile's limit (assert over all runs).
9. Visual: `docs/inspection/T005/ai_backswing.png`, `ai_contact.png`, `ai_follow.png` from the play camera in the demo scene (minimized TestWindow); the far bat must be clearly visible and its motion readable. Iterate ≥ 3 times.
10. CPU cost: print avg/worst ms per AI decision.

## Report
Six headings, real output.
