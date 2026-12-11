# T009 — Menus, settings, calibration, tutorial, World Tour ladder, pause, results

**Depends on:** T012 (done). Builds on `scripts/game_config.gd` (from T012), the UI theme (`ui/theme.tres`, `scripts/ui/ui_palette.gd`), HUD, venues, AI levels/styles, sfx.

## Objective
The game is playable start to finish from a title screen, with no command-line flags: pick a mode, set it up, play, see results, go again. Everything follows ART_BIBLE §6 exactly (one shared theme; no hard-coded colours/fonts).

## Required screens (all `scenes/ui/*.tscn` + `scripts/ui/*.gd`, keyboard/mouse navigable, Esc = back)
1. **Title / main menu** over a slow orbit of the current venue (camera orbit while in menus): logo text "SPINRALLY" in Oswald (our own simple wordmark: two-colour coral/cyan, no copied logos), buttons: Quick Match, World Tour, Practice, Settings, Quit.
2. **Quick Match setup**: venue picker (5 cards with a thumbnail rendered from each venue's play view — generate them with a tool script into `godot/assets/ui/venue_thumbs/`), opponent level (Rookie / Club / Pro / Champion = L0–L3) and style (All-round / Attacker / Defender), best of 1/3/5, Play.
3. **World Tour**: a ladder of 5 cups, one per venue (e.g. Neon Rooftop "Night Series" → Sunset Boardwalk "Summer Open" → Snow Lodge "Winter Classic" → Arcade Hall "High Score Cup" → Grand Dome "Championship Finals"), 3 rounds each (QF/SF/Final) against named, original fictional opponents (invented names, no real players) with level/style rising through the tour; progress, trophies and a ranking saved to `user://tour.save`. Opponent intro card before each match ("VS" card with names, style, venue).
4. **Practice**: drill picker (mixed, topspin, backspin, fast, wide) and a target-ring mode (3 gold target rings on the far half, score for hits) — reuse `scripts/practice/*`.
5. **Settings**: cursor sensitivity, aim assist (Off / Low / Medium / High), invert nothing, graphics quality Low/Medium/High (auto default by measured fps), screen shake on/off, master/sfx/crowd/music volume, ball colour white/orange, show landing marker. Saved to `user://settings.cfg`, applied live.
6. **Calibration** (from Settings and first launch): "swing three times" — measures the player's typical swipe speed on their trackpad/mouse and sets `swipe_full_speed` so a normal swing = a medium drive; shows the measured speeds.
7. **Tutorial** (first launch, skippable, replayable from Practice): 5 short steps in a practice venue — move the bat, block, swipe to hit, topspin/backspin, serve (click toss + swipe) — each step completes on the action, with a pill hint top-centre.
8. **Pause** (Esc during play): Resume, Restart, Settings, Quit to menu; game sim frozen; cursor freed.
9. **Results**: winner banner, game scores, stats (points won on serve, longest rally, fastest shot km/h, winners, errors), buttons Rematch / Next (tour) / Menu; trophy animation when a cup is won.
10. Transitions: 150–250 ms fades; UI sounds from sfx (click/hover).

## Files
Create under `godot/scenes/ui/`, `godot/scripts/ui/`, `godot/scripts/tour/`, `godot/assets/ui/`, `godot/tests/unit/test_t009_*.gd`, `godot/tests/visual/t009_*.gd`, `tools/` (thumbnail tool), `docs/inspection/T009/`. Modify `scripts/main.gd`, `scripts/game_config.gd`, `project.godot` (main scene → title flow, headless edit), `scripts/ui/hud.gd` only as needed. Document everything.

## Acceptance test
1. `run_all.gd` passes; new unit tests: settings save/load round trip; tour progression (win QF→SF→Final unlocks next cup; loss keeps you in the round; save/load); calibration maps measured speeds to `swipe_full_speed` monotonically; opponent table has 15 unique names with rising level.
2. Scripted UI walkthrough in a minimized window: Title → Quick Match → setup → Play → (scripted bot plays a short best-of-1 to 3 points via a debug short-game flag) → Results → Menu; World Tour first match → results → ladder shows progress; Settings change persists after restart. Print each step.
3. Screenshots in `docs/inspection/T009/`: title, quick_match, tour_ladder, vs_card, settings, calibration, tutorial_step, pause, results, plus `style_check.png` (a side-by-side sheet of 4 screens) to prove one consistent style. Iterate ≥ 3 times on looks; describe.
4. Negative: no hard-coded colours or fonts in any new scene/script (grep the files for `Color(` / `#` hex and font paths outside ui_palette/theme; print the result); Esc never leaves the cursor captured in menus.
5. First-launch flow: with no `user://` files, the game opens Tutorial offer → Calibration → Title.

## Report
Six headings, real output.
