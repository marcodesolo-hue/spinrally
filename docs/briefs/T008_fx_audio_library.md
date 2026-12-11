# T008 — Feel library: bat ribbon, ball trail, hit FX, slow-mo helper, sound bank (standalone)

**Depends on:** T001–T004 (done). **Runs in parallel with:** T005 (owns `scripts/ai/`, `ai/`, `scenes/ai_demo.tscn`, `tests/*t005*`, `tests/unit/test_ai*`). Integration into the live match happens in T012, so here you build self-contained, tested components plus a demo scene. Do **not** modify `scripts/main.gd`, `scripts/match/`, `scripts/player/`, `scripts/sim/`, `scripts/ui/`, `scenes/ui/`, `scripts/venue/`, venues.

## Objective
Everything that makes hits feel great, as drop-in components with a clean API:
1. **Bat ribbon** (`scripts/fx/bat_ribbon.gd`): a bright ribbon following the bat's blade edge when it moves fast (fades in above a speed threshold, fades out over ~0.15 s), coloured by side (player coral #FF4D5E, opponent cyan #2EC8FF from `scripts/ui/ui_palette.gd`), additive/unshaded, tapered, smooth (Catmull-Rom over sampled points), ≤ 1 draw call. API: `track(node: Node3D)`, `set_color(c)`, `set_speed(v)`.
2. **Ball trail** (`scripts/fx/ball_trail.gd`): thin trail at speed, hotter/longer for smashes, never covering the ball itself (ART_BIBLE §7.3).
3. **Hit FX** (`scripts/fx/hit_fx.gd`): contact flash ring + small spark burst scaled by impact speed; "big shot" variant (smash > ~16 m/s, or "Perfect" centred hit) with a short shockwave ring and slight screen shake request (emit a signal; the camera applies it later); table-bounce puff; net-hit wobble hook. GPUParticles3D or CPUParticles3D, pooled, no per-hit allocations.
4. **Slow-mo helper** (`scripts/fx/slowmo.gd`): request(duration, scale) for match point winners/smash replays, eased in/out, implemented by scaling the sim's `speed_scale` or `Engine.time_scale` (document which and why; the sim must stay deterministic in substep count — prefer scaling the sim time per real second via `tuning.speed_scale`, reading but not modifying `tuning.gd`'s API).
5. **Sound bank** (`scripts/audio/sfx.gd` autoload-ready but not registered — T012 registers it): bat hit (pitch/volume by power, rubber vs edge), table bounce, net touch, floor bounce, serve toss, point won/lost stings, crowd ambience loop + cheer/ooh/applause by excitement, UI click/hover, match point heartbeat. Sources: CC0 only — Kenney audio packs (https://kenney.nl/assets, e.g. "Impact Sounds", "Interface Sounds", "UI Audio"), freesound CC0 only if downloadable without login, or synthesise in GDScript/Python (AudioStreamWAV generated offline into `godot/assets/audio/`). Log every download in `assets/CREDITS.md`. Polyphony pooled, per-event cooldowns, a master/sfx/music/crowd bus layout in `godot/default_bus_layout.tres`.
6. **Demo** `scenes/fx_demo.tscn` + `scripts/fx/fx_demo.gd`: a bat sweeping and a ball flying across a placeholder table, firing every FX and sound on a loop, for screenshots.

## Files
Create only: `godot/scripts/fx/**`, `godot/scripts/audio/**`, `godot/assets/audio/**`, `godot/assets/fx/**` (textures/shaders), `godot/default_bus_layout.tres`, `godot/scenes/fx_demo.tscn`, `godot/tests/unit/test_fx*.gd`, `godot/tests/visual/t008_*.gd`, `tools/audio/**`, `docs/inspection/T008/**`. Modify: `assets/CREDITS.md` (append). If `project.godot` needs the bus layout path, report it instead of editing (T012 does it).

## Acceptance test
1. `run_all.gd` passes; new unit tests: ribbon point buffer and fade timing; slow-mo easing curve values; sfx cooldown (two hits within 20 ms → one sound), pitch mapping monotonic with power; pools don't grow past their cap after 500 events.
2. Visual (minimized TestWindow): `docs/inspection/T008/ribbon_swing.png` (ribbon readable, coral, not covering the ball), `smash_fx.png`, `bounce_puff.png`, `slowmo.png`; iterate ≥ 3 times, describe.
3. Audio: list every sound file with duration, peak dBFS (≤ −1 dBFS, no clipping) and source/licence; print it from a test script that loads each stream.
4. Perf: 200 hits/bounces in 10 s in the demo — avg and worst ms/frame, draw calls added by FX (≤ 8).
5. Negative: with FX disabled flag `fx_enabled=false` nothing spawns; ribbon never shows when bat speed < threshold.

## Report
Six headings, real output.
