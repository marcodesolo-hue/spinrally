# T012 — Integration: venues + AI + feel library into the live match

**Depends on:** T004, T005, T006, T008 (all done). Nothing runs in parallel; you may touch the whole `godot/` project, but keep changes to the integration seams and document every file.

## Objective
The game you launch is the real thing: a match in a chosen venue against the T005 AI (level + style), with the T008 ribbons, trails, hit FX, slow-mo and sound, the crowd reacting, and a camera that shows the venue.

## Inputs
Reports `docs/reports/T001…T008_*.md` (read all; their "Remaining problems" sections are part of this brief), `PLAN.md`, `ART_BIBLE.md`, `AGENTS.md` (rule 11). Screens: `docs/inspection/T004/hud_match_point.png`, `docs/inspection/T006/*_final.png`, `docs/inspection/T006/*_final_wide.png`.

## Required
1. **Venue in main**: `main.gd` instances `scenes/venues/<id>.tscn` (selectable by command-line `-- --venue=<id>` and by a `GameConfig` resource/autoload `scripts/game_config.gd` that menus will set later: venue, mode, AI level, AI style, best-of, sensitivity, assist, quality). The venue supplies table/net/lights/environment; remove the placeholder court when a venue is active (keep it for the `launcher` test mode if tests depend on it).
2. **AI in match**: replace the wall bot with `scripts/ai/ai_player.gd` behind the same session interface (`plan_return` / `return_shot` / `next_serve` or whatever T005 exposes — adapt with a thin adapter if needed); opponent visual = T005's `opponent_bat_view.gd` (celebrate/sulk on points). Name the opponent in the HUD from the level/style (e.g. "Rookie · All-round") until the tour adds names.
3. **Feel**: register `sfx.gd` as an autoload and the bus layout in `project.godot` (headless edit, editor closed); hook bat/table/net/floor/point/crowd sounds; bat ribbons on both bats; ball trail; hit FX with big-shot variant; camera shake from the FX signal (small, respects a setting); slow-mo on match-point winners and on smashes ≥ 18 m/s (brief, ≤ 0.6 s); crowd `set_excitement` driven by rally length and big shots, cheers on points.
4. **Camera/scenery**: in play view the venue barely shows above the far barrier (T006 remaining problem). Fix while keeping the T003 framing contract (near table edge ~0.50–0.55 of width, whole table visible, bat big in the lower foreground): options include slightly raising the eye and tilting, lowering far-barrier height, raising stands/skyline, or adding a short pre-serve intro fly-in using the wide shot at match start and between games. Aim: in play view the top ~15–20 % of the screen shows the venue's character (stands/fans, skyline, sea, cabinets) behind the far barrier. Verify bat cursor mapping still matches after any camera change (T003 capture gates).
5. **Serve hitch**: T004 measured up to 37 ms (bot serve solve) and 22 ms (player serve solve) in one frame. Cache/precompute: solve the bot's serve during the between-points pause; for the player, precompute a serve table at load or spread the solve; target worst frame ≤ 12 ms during serves and hits.
6. **Quality setting**: wire `GameConfig.quality` (low/medium/high) to venue `set_quality_high`, shadows, MSAA, FX density.

7. **Carry-overs from T005/T008 reports**: AI read spikes (≤ 22 ms) and serve-plan spikes (≤ 27 ms) must be spread over frames or precomputed (the ≤ 12 ms worst-frame gate applies). Import the T008 WAVs (headless `--import`, editor closed) so builds include them. **Bat ribbon must read as a bright arc trailing behind the swing from the blade's outer edge** (like a comet tail over the table), not a short smear across the blade face (`docs/inspection/T008/ribbon_swing_crop.png` shows the problem): lengthen the trail window (~0.2–0.3 s), widen it, draw it behind the bat in depth order, and verify in the play-view capture.

## Acceptance test
1. `run_all.gd` passes (all existing tests updated only where the integration legitimately changes behaviour; list each).
2. Headless full match: AI level 1 all-round vs the T003/T004 player bot in each of the 5 venues (headless instantiation) completes a game with no stuck states; print score logs.
3. Minimized windowed captures per venue from the play camera during a live rally (ball mid-flight, ribbon visible on a fast swing, HUD on): `docs/inspection/T012/<venue>_play.png`; plus `match_intro.png`, `smash_fx.png`, `point_callout.png`. Inspect each; iterate ≥ 3 times on camera/scenery; describe.
4. Frame time per venue during a 20 s live rally soak at medium: avg and worst ms; worst ≤ 12 ms excluding the first second; list any spike with cause.
5. Audio smoke: count of sound events by type during the soak (hits, bounces, net, crowd, stings) and no errors.
6. Negative: no characters/figures anywhere (rule 11); no hard-coded UI colours; the launcher/practice modes still run (`-- --mode=practice`).
7. Provide a one-line launch command for the user and add `tools/play.sh` that runs `open -n -a /Applications/Godot.app --args --path <repo>/godot` with optional `--venue`/`--mode` passthrough.

## Report
Six headings, real output.
