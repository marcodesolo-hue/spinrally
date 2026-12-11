# SpinRally — plan

3D table tennis for a laptop, played with the cursor (trackpad or mouse). Godot 4.7.2. Started 2026-12-10.

## 1. The game
Camera high behind your end; the whole table is in view and your bat is big in the foreground. The bat follows the cursor. There is no body: both players are floating bats, and you control yours. You hit by moving the bat through the ball:
- **speed of the cursor** at contact = power
- **direction** = aim (left/right, depth)
- **moving up / down through the ball** = topspin / backspin
- **a curved swipe** = sidespin
- **holding still** = a block

Matches: games to 11, win by 2, serve switches every 2 points (every point from 10-10); 1, 3 or 5 games.

## 2. Reference handling
`references/fury_ref_1.png`, `fury_ref_2.png` (Ping Pong Fury) are used **only** for camera framing, bat size on screen, ball readability and HUD space. We copy none of its name, characters, arenas (flag-coloured city courts with the city name on the floor), logos, UI layouts or music. Our own look is in `ART_BIBLE.md`.

The user's earlier browser prototype `~/Projects/PingPong` (three.js) may be **read** for ideas and tuning numbers (`public/js/physics.js`, `shots.js`, `ai.js`). It is never modified, and code is not copied wholesale: this is a new game.

## 3. Defaults chosen while the user was away (2026-12-10)
| Question | Default | Why |
|---|---|---|
| Opponents | Computer only (+ Practice). No online. | Online doubles the scope |
| Look | Bright, stylized, glossy; original venues | ART_BIBLE |
| Input | Tuned for trackpad, works with mouse; sensitivity + calibration | User is on a MacBook Air |
| Characters | **None. User decision: floating bats only, no bodies, arms or avatars** | User asked for this explicitly |
| Name | SpinRally (working title) | |

## 4. Architecture
- `godot/` is the Godot project (Forward+). Main scene `res://scenes/main.tscn`.
- **Ball physics** `scripts/sim/ball_sim.gd`: pure GDScript (RefCounted), no Godot physics bodies. Fixed 240 Hz substeps; gravity, quadratic drag, Magnus lift, table bounce with spin/friction exchange, net and post collision, paddle contact. Deterministic: same input → same output, so tests can replay shots and the AI can predict.
- **Units**: metres, seconds, kg. Origin at table centre on the floor; +Z toward the player; table top at y = 0.76. Table 2.74 × 1.525 m, net 0.1525 m high, ball r = 0.020 m, m = 0.0027 kg.
- **Arcade dials** in `scripts/sim/tuning.gd` (speed scale, gravity scale, assist) so the feel can be tuned without touching physics code.
- **Rules / match state** `scripts/match/` ; **AI** `scripts/ai/` ; **input/bat** `scripts/player/` ; **presentation** (camera, effects, HUD) `scripts/view/`, `scenes/ui/`.
- **Tests**: headless `Godot --headless --path godot -s res://tests/run_all.gd` for logic; windowed-minimized tests (TestWindow) for screenshots in `docs/inspection/T###/`.

## 5. Milestones
| # | Milestone | Done when |
|---|---|---|
| M0+M1 | Project, test runner, ball physics, table scene, ball launcher | physics tests pass with numbers; screenshot of table from play camera |
| M2 | Cursor bat, stroke model, ball machine practice | bot test returns ≥ 80 % of machine balls; screenshot; **user playtest gate** |
| M3 | Rules, serve, scoring, HUD score bar | scripted points scored correctly |
| M4 | AI opponent, 4 levels | AI-vs-AI rallies; win rates increase with level |
| M5 | Art: venues, table, bat, ball (Blender + CC0 textures; no characters) | side-by-side inspection vs ART_BIBLE |
| M6 | Feel: trails, hit effects, slow-mo, sound, crowd | screenshots + audio list |
| M7 | Menus, settings, calibration, tutorial, World Tour ladder, pause, results, Mac build | full loop playable from menu |

## 6. Performance
60 fps minimum on a MacBook Air at 1440×900, 120 fps on ProMotion where possible. Graphics setting Low / Medium / High; expensive effects (SSR, glow, high shadows) only on High.
