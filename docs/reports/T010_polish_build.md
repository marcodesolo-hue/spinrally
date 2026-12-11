# T010 report (condensed by lead)

**Accepted 2026-12-11.** Lead re-ran run_all.gd: 190 passed. build/SpinRally.app 225 MB, universal, ad-hoc signed.
- Solver rework: stroke worst 9.61 → 2.36 ms, serve worst 14.53 → 2.49 ms, accuracy better; ball leaves the bat in the contact frame (no deferred hold).
- Ribbon capped/steered into a short arc over the table; far barrier lowered 0.82 → 0.66 m (band 11.4 % → 9.2 % of height); naming unified; captions 18 px; crowd synth improved; synthesised menu music loop; AI rebalance (L3 beats moderate bot 22/24, L0–L2 lose; serve fumbles 2.5/2.5/1 %); auto-quality 3 s benchmark; play.sh documented; README; icon; export preset.
- Perf (avg ms, 5 venues): Low 3.9–4.0, Medium 4.0–4.1, High 5.4–6.0; worst frames ~10–11 ms. At 1.5× resolution High is over 12 ms in 4/5 venues.
- Remaining: first-ever launch of the built app freezes ~3.2 s while Metal compiles shaders (needs Xcode Metal toolchain for precompiled shaders, or a warm-up behind the first fade); Godot texture-leak warning at quit (engine bug); in-game timings measured only in unfocused windows; no human playtest yet (audio, AI feel, ribbon, calibration).
