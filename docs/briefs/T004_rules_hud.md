# T004 — Rules, serve, scoring, HUD score bar

**Depends on:** T003 (done). Builds on the sim events, bat controller and practice scene.

## Objective
A full match against a placeholder opponent (a "wall bot" that returns every ball to a random spot — the real AI is T005) is scored by real table tennis rules, with a serve for the player and a HUD score bar in our own design.

## Inputs
`PLAN.md` §1, §4; `ART_BIBLE.md` §6; `AGENTS.md`; existing `godot/scripts/sim/*`, `scripts/player/*`, `scripts/main.gd`. Rules ideas (read-only): `~/Projects/PingPong/public/js/game.js` functions `rallyPaddle`, `rallyTable`, `checkOut`, `awardPoint`, `newServe`, `computeServer` and README "Rules implemented".

## Required design
1. `scripts/match/rally_referee.gd` — pure logic (no nodes), consumes sim events (`table side`, `net`, `floor`, `paddle id`) and decides point outcomes with a reason code: serve must bounce own side then opponent side; serve net-touch that lands = let (replay); double bounce; volley (hitting before the bounce) = loses; hit onto own side; long/wide (floor) = loses; ball hitting net and not crossing = loses.
2. `scripts/match/match_state.gd` — score, games, server rotation (every 2 points, every point from 10-10), first to 11 win by 2, best of 1/3/5, ends switch is NOT needed (camera stays), match over.
3. **Player serve**: ball rests above the bat; click (or a small upward flick) tosses it ~0.3 m; swipe through it as it falls; the serve is a toss-and-strike so it bounces on the player's side first (the stroke model must support serves: lower, shorter, own-side-first trajectory with assist).
4. Opponent serve from the bot side with variety.
5. **UI foundation first**: create `godot/ui/theme.tres` and `godot/scripts/ui/ui_palette.gd` exactly per ART_BIBLE §6 (palette tokens, Oswald + Inter, radii, outlines, shadows, button states). Every later UI task builds on these; no hard-coded colours or fonts in scenes. Then the **HUD** `scenes/ui/hud.tscn` + script: our own score bar top-centre (ART_BIBLE §6): two rounded colour blocks (player colour / opponent colour), names, big point numbers, serve indicator dot, games as pips under the bar, a small "GAME POINT / MATCH POINT / DEUCE" tag. Point-result callout in the centre ("Out!", "Net", "Let", "Ace!") for ~1 s. Bundle an OFL font (e.g. download Oswald or Inter TTF from Google Fonts' GitHub, record licence in `assets/CREDITS.md`).
6. Between points: short pause, ball reset, server switch.
7. **Table collision gaps from T001** (`scripts/sim/ball_sim.gd`, allowed to modify for this): the table's side edges, end faces and underside are not collidable, so a ball below table height passes through the table. Add them (edge hits count per rules: top-edge = in, side face = out) with unit tests.

8. **Replace the T003 practice HUD's temporary colour constants and system font** with the theme/palette; the long control hint at the bottom currently runs under the bat and is low-contrast (`docs/inspection/T003/bat_ready.png`) — move hints to a short pill top-centre or below the score bar, and keep the lower third of the screen free for the bat.
9. Fonts: T006 (running in parallel) may already have put Oswald into `godot/assets/fonts/`. Reuse what's there, add only missing files (e.g. Inter), never delete or rename T006's files.
10. Opponent in matches is a **floating bat only** (user decision, AGENTS.md rule 11): show the wall bot as the T002 bat at the far end, moving to the ball and swinging. No figures.

## Constraints
Create under `godot/scripts/match/`, `godot/scenes/ui/`, `godot/scripts/ui/`, `godot/assets/fonts/`, `godot/tests/unit/`, `godot/tests/visual/`, `docs/inspection/T004/`; modify `scripts/main.gd`, `scenes/main.tscn`, `scripts/player/*` (serve support), `scripts/sim/tuning.gd`, `assets/CREDITS.md`. Explain anything else. A venue agent (T006) works in parallel in `godot/scripts/venue/`, `godot/venues/`, `godot/scenes/venues/`, `godot/scenes/venue_preview.tscn`, `godot/assets/{venues,textures/venues,hdri}/`, `tools/blender/venue_*`: never modify those.

## Acceptance test
1. Headless unit tests with printed cases: a table of ≥ 15 scripted event sequences → expected winner & reason (good serve, serve into net, let, double bounce, volley, own-side hit, long, wide, net-not-over, edge ball counted in, etc.), all pass.
2. Match state: scripted scores reach 10-10 → serve alternates each point; 11-9 wins; 11-10 doesn't; best-of-3 ends at 2 games. Print the sequence.
3. Bot-vs-wall full match simulation headless (player bot from T003 + wall bot) completes a game to 11 with no stuck state; print the point log (reasons).
4. Negative: a let never awards a point; the score never changes during a rally.
5. Visual minimized capture `docs/inspection/T004/hud_rally.png`, `hud_match_point.png`, `serve_ready.png`. Check readability at 1440×900; iterate ≥ 3 times.

## Report
Six headings, real output.
