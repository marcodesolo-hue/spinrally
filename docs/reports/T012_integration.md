# T012 report (condensed by lead)

**Accepted 2026-12-11.** Lead re-ran run_all.gd: 161 passed.
- GameConfig autoload (venue, mode, level, style, best-of, quality, sensitivity, assist, shake, seed), Sfx autoload + bus layout in project.godot, venue instanced in main, AiOpponent adapter (reads + serve plans on worker threads), deferred stroke solve with sub-step replay, OpponentBatView with celebrate/sulk, ribbons both bats, ball trail, hit FX, camera shake, slow-mo (smash ≥ 18 m/s 0.45 s; match-winning point 0.6 s), crowd excitement, quality tiers, intro fly-in, HUD glyph prewarm, tools/play.sh.
- Play view: top ~17 % shows venue; near edge 0.520 of width.
- Headless full games all 5 venues PASS; soak worst frame ≤ 11.79 ms (gate 12).
- Remaining (→ T010): ball can sit on the bat 2–4 frames while a worker solve finishes (feel); ribbon still a downward pink tail rather than an arc; barrier banners dominate the middle of the screen; thin frame margin; crowd-loop leak message at quit; hint pill text "Club · All Round"; AI L1 loses heavily to the scripted bot — human playtest needed.
