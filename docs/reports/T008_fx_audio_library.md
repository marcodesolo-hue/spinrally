# T008 report (condensed by lead)

**Accepted 2026-12-11.** run_all.gd 148 passed; capture PASS; perf PASS.
- bat_ribbon (Catmull-Rom, fades > 2.2 m/s, 1 draw call), ball_trail (hot ≥ 14–16 m/s, gap behind ball), hit_fx (pooled MultiMesh sparks/rings/puffs, big-shot shockwave + shake signal, bounce puff, net wobble signal), slowmo via tuning.speed_scale (sim stays deterministic), sfx.gd sound bank (21 synthesised WAVs, pooled, cooldowns, pitch/volume by power, crowd by excitement), default_bus_layout.tres with limiter.
- Perf: FX add ≤ 3 draw calls, ~0.2 ms.
- Remaining: sounds unheard by a human (crowd may sound synthetic → Kenney CC0 swap later); WAVs not imported yet; ribbon in the capture reads as a short pink smear across the blade rather than a trailing arc — T012 must make it trail from the blade edge behind the swing; shake/net wobble not yet hooked.
