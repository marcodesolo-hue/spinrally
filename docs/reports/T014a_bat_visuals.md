# T014a report (condensed by lead)

**Accepted 2026-12-11.** Lead re-ran run_all.gd: 223 passed; compare_refs.png reviewed — lean, short handle, black face, red opponent now match the Fury refs closely.
- Cause of collapsed lean: cross-court face turn about world up fought the roll; now about the blade's long axis. Roll 88°·tanh(x/1.0): handle 47.7° at table edges, 64° at full reach; handle/blade on screen 0.50–0.54 (runtime vertex squash, bat.glb untouched).
- Black face: tint/roughness 0.9/specular 0.08/rim 0.4 → luminance ≤ 0.024 in all venues. Opponent red: slight emission, pitch scale 0.25 → value 0.75–0.92, face dot 0.95 at rest.
- Balance gate: 24 games default + 95 % CI for serve faults; PASS. Physics/contact bit-identical.
- Lead confirms the added red brightness floor (HSV value ≥ 0.65).
