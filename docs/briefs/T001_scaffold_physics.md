# T001 — Project scaffold, test runner, ball physics, table scene, play camera, launcher

**Depends on:** nothing. **Runs in parallel with:** T002 (art kit; it owns `assets/blender/`, `tools/blender/`, `godot/assets/`; do not touch those).

## Objective
A new Godot 4.7.2 project in `~/Projects/SpinRally/godot` that opens to a placeholder table-tennis court: table (real dimensions, simple placeholder meshes), net, floor, lights, the **play camera** and a ball fired by a launcher across the table, simulated by a deterministic custom ball simulation. A headless test runner checks the physics with numbers.

## Inputs
- Read `~/Projects/SpinRally/PLAN.md` (all), `ART_BIBLE.md` §1, §3, `AGENTS.md`.
- Camera framing reference: `references/fury_ref_1.png`, `fury_ref_2.png` — high view from behind the player's end, whole table visible, far end small, near end wide; room in the foreground for a big bat (bat comes in T003). Match framing only.
- Optional reading for tuning numbers (do not modify, do not copy wholesale): `~/Projects/PingPong/public/js/physics.js`.
- Test window helper to copy: `~/Projects/SnowGame/godot/scripts/tests/test_window.gd` (copy into this project as `godot/tests/test_window.gd`; read-only source).
- Godot binary: `/Applications/Godot.app/Contents/MacOS/Godot`.

## Constraints
- Create files only under `~/Projects/SpinRally/godot/` (excluding `godot/assets/`) and `docs/inspection/T001/`. Touch nothing in SnowGame or PingPong.
- No Godot physics bodies for the ball. Pure GDScript sim, fixed substep 1/240 s, independent of frame rate.
- Do not open the Godot editor. Run `--headless --import` once after creating files so `.uid`/imports exist.
- Window: 1440×900 default, stretch mode `canvas_items`, aspect `expand`. Renderer Forward+ (keep `"Forward Plus"` in config/features).
- Placeholder art only (simple meshes, StandardMaterial3D in ART_BIBLE-ish colours); real art arrives in T002/T006.

## Required design
- `scripts/sim/table_spec.gd` (constants: table 2.74 × 1.525, top y 0.76, net h 0.1525, net overhang 0.1525 each side, ball r 0.020, mass 0.0027).
- `scripts/sim/tuning.gd` arcade dials (speed_scale, gravity_scale, drag, magnus, restitution, table friction) as a Resource or const class, defaults close to real but documented.
- `scripts/sim/ball_sim.gd` (`class_name BallSim`, RefCounted): state pos/vel/spin (Vector3, spin in rad/s), `step(dt)` that substeps; events emitted as an array of dictionaries per step (`{type: "table", side: 0|1, pos}`, `"net"`, `"floor"`, `"paddle"`) so rules code can consume them later; `predict(max_t)` returning sampled trajectory + events without mutating; `apply_paddle_hit(paddle_pos, paddle_normal, paddle_vel, rubber_params)` placeholder model (outgoing = reflected relative velocity with restitution along normal + friction tangential giving spin). Side 0 = player (+Z half), side 1 = opponent (−Z half).
- Bounce: normal restitution ~0.88 (tunable), tangential friction coupling spin↔velocity (topspin speeds up and keeps low after bounce, backspin slows/sits up). Net: ball hitting the net body loses most speed; clipping the tape top can roll over.
- `scripts/sim/launcher.gd`: fires shots from the far end toward the player with presets (flat, topspin, backspin, sidespin, lob).
- `scenes/main.tscn` + `scripts/main.gd`: court, table, net, floor, a key light with shadows + fills, WorldEnvironment (tonemap ACES/AgX, modest glow off by default), the play camera (`scripts/view/play_camera.gd`) and a ball mesh driven by BallSim at render interpolation. On run, the launcher fires a preset every 1.5 s in a loop so the scene is alive.
- `tests/run_all.gd` (SceneTree script) runs every `tests/unit/test_*.gd`, prints PASS/FAIL lines with measured numbers, exits 0/1.

## Acceptance test
1. `Godot --headless --path godot -s res://tests/run_all.gd` exits 0 and prints, with numbers:
   a. Drop from 0.30 m above the table with no spin: first rebound apex within 0.21–0.25 m above the table (real ball ~0.23 m). Print the value.
   b. Flat drive 12 m/s from 0.2 m above the far end aimed down the table lands on the near half; flight time printed.
   c. Same launch with heavy topspin (≥ 150 rad/s) lands **shorter** than with no spin, and with backspin **longer**; print the three landing z values.
   d. Topspin ball after bounce has higher forward speed than the same ball with backspin; print both.
   e. Sidespin curves the ball laterally in the expected direction; print lateral offset.
   f. Determinism: running the same launch twice gives bit-identical positions after 2 s; and stepping with dt=1/60 vs dt=1/144 frame times gives positions equal within 1e-6 (substep independence).
   g. Net: a ball launched low into the net emits a `net` event and does not cross to the other half.
   h. Negative: a ball with zero velocity on the table does not jitter or sink below table height over 5 s.
   i. `predict()` agrees with actual stepping (landing point within 1 mm).
2. Windowed minimized test `tests/visual/t001_capture.gd` (uses TestWindow) loads `main.tscn`, waits for a launched ball mid-flight, saves `docs/inspection/T001/play_camera.png` and one from a side camera `docs/inspection/T001/side.png`. Look at them: the whole table must be visible from the play camera, the near end wide at the bottom, the ball readable, nothing clipping. Compare framing with the references and iterate the camera at least 3 times; describe each iteration in the report.
3. Run `main.tscn` windowed-minimized for 10 s with a frame-time loop as in the TestWindow notes and print the average ms per frame and any errors from stdout/stderr. No script errors.

## Evidence to return
Full test output, the numbers above, screenshot paths, frame time, `git status --porcelain` of the repo (do not commit).

## Rollback
Delete `godot/` except `godot/assets/`.

## Report
Six headings: Task completed / Files created or modified / Implementation details / Tests performed and actual results / Remaining problems / Suggested next steps.
