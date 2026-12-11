# T006 report (condensed by lead)

**Accepted 2026-12-10.** run_all.gd 76 passed (31 venue checks); perf PASS; capture PASS.
- 5 venues (Neon Rooftop, Sunset Boardwalk, Snow Lodge, Grand Dome, Arcade Hall): VenueDef resources + venue.gd builder (`apply_to_table`, `set_excitement`, `set_quality_high`), mesh batching, MultiMesh crowd of floating fan paddles (rule 11: no figures), emissive stage lights, Poly Haven floors + HDRIs, banner atlases with venue name/tagline, non-text floor emblems.
- Perf (Medium): 20–31 draw calls, 21k–132k tris, 3.0–3.6 ms uncapped.
- Ball contrast 4.6:1 – 13.6:1.
- Remaining: in the play view little scenery shows above the far barrier (integration task to retune camera/barrier height); Oswald is OFL (allowed, AGENTS rule 8 updated); High quality not perf-measured; .tres hand-tuned (source of truth).
