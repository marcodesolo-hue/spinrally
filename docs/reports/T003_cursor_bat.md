# T003 report (condensed by lead)

**Accepted 2026-12-10.** Lead re-ran run_all.gd: 45 passed, 0 failed.
- Cursor → 38° hitting plane, no smoothing, auto step-in toward short balls, 240 Hz swipe buffer with LSQ velocity (75 ms) + quadratic turn for sidespin.
- Swept bat-vs-ball contact (radius 0.16 m incl. assist), stroke model (power 5–15 m/s, aim, top/back/side spin, block < 0.6 m/s, off-centre error), aim assist 0.6, solver for elevation.
- Ball machine (mixed/top/back/fast/wide), practice HUD, bat pose with forehand/backhand flip, blob shadows; bat.glb loaded at runtime, drawn at 2.0×.
- Camera now eye (0, 2.1, 4.0) → (0, 0.2, −0.6), FOV 34; near edge spans 0.53 of the width.
- Results: bot returns 100/100; anti-tunnelling 100/100; still bat 0 hits; latency 0 frames from event delivery; 20 s soak 119 fps, 0 errors.
- Remaining: hit solve up to ~6.7 ms in one frame; some short targets unreachable (lands off-target but in); table sides not collidable (T004); fonts missing (T004); hint text overlaps bat (T004 HUD); untested by a human — USER PLAYTEST GATE pending.
