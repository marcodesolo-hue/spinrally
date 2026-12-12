# SpinRally — task queue

| ID | Task | Owner | Depends | Status |
|---|---|---|---|---|
| T001 | Project scaffold, test runner, ball physics, table scene, play camera, ball launcher | game-developer | — | done |
| T002 | Art kit 1: bat, ball, stylized table (Blender → GLB), CC0 textures | game-developer | — | done |
| T003 | Cursor bat, stroke model, hit model, ball machine practice | game-developer | T001 | done |
| T004 | Rules, serve, scoring, HUD score bar | game-developer | T003 | done |
| T005 | AI opponent core (4 levels × 3 styles) + expressive floating opponent bat (absorbs T007), standalone | game-developer | T003 | done |
| T006 | Venues (5) + crowd, integrate art kit | game-developer | T002, T001 | done |
| T007 | ~~Characters~~ CANCELLED by user: floating bats only, no bodies or arms. Instead: make the opponent's floating bat move and swing expressively | game-developer | T006 | queued |
| T012 | Integration: venues + AI + FX/audio into the live match, venue select, camera/barrier retune, serve-hitch fix | game-developer | T005, T006, T008 | done |
| T008 | Feel library (standalone): bat ribbon, ball trail, hit FX, slow-mo helper, sound bank, demo | game-developer | T004 | done |
| T009 | Menus, settings, calibration, tutorial, tour ladder, pause, results | game-developer | T008 | Feel library (standalone): bat ribbon, ball trail, hit FX, slow-mo helper, sound bank, demo | game-developer | T004 | done |
| T010 | Performance tiers, polish pass, Mac build | game-developer | T009 | done |
| T013 | Bat pose rework: continuous roll by x (no forehand/backhand flip), arc + lunge + follow-through, both bats (user feedback) | game-developer | T010 | done |
| T014 | Cursor = side + forward/back with automatic bat height (manual mode kept), handle tilted toward camera (user requests) | game-developer | T013 | done (visuals → T014a) |
| T014a | Bat visuals correction: strong Fury-like lean + short foreshortened handle, black face stays black, opponent red face readable; robust balance gate | game-developer | T014 | done |
| T015 | Table details toward the Fury look (user request): see-through net with thick tape and angled clamps, solid slab edge, open four-leg base with a big name panel | lead (cloud session) | T014a | done on branch `claude/table-details-fury`; no Fury side-by-side (no `references/` in the public repo); venue thumbnails not regenerated |
