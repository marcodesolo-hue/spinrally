# T010 — Polish pass, performance tiers, Mac build

**Depends on:** T009 (done). Nothing runs in parallel. Read every report in `docs/reports/`; all "Remaining problems" not yet fixed are inputs here.

## Objective
Fix the known rough edges, make the feel crisp, verify performance on every quality tier, and produce a double-clickable macOS app `build/SpinRally.app`.

## Required fixes (each with a before/after measurement or screenshot)
1. **Ball held on the bat while solving** (T012): the ball can sit on the bat 2–4 frames while a worker-thread stroke solve runs (up to 39 ms). Make contact feel instant: e.g. precomputed solver lookup tables (speed × elevation × spin → landing) built at load or cached to `user://`, or an analytic first guess + 1 refinement, so the solve finishes inside the contact frame (target ≤ 3 ms worst), and release the ball the same frame. Verify the bot-rally and serve tests still pass with equal or better accuracy.
2. **Bat ribbon** (T008/T012): must read as a bright arc sweeping behind the swing over the table (comet tail following the blade's path), not a downward pink streak. Check `docs/inspection/T012/*_play.png`. Iterate visually ≥ 3 times with play-view captures of a fast cross-court swing; ribbon must never hide the ball.
3. **Barrier banners dominate the middle of the screen** (T012 captures): lower/shrink the far barrier band (or tilt/push it back) so the table and opponent bat dominate; keep the venue name readable; keep the top ~15–20 % showing venue character. Re-run T003/T012 framing gates.
4. HUD hint text formatting ("Club · All Round serves" → consistent "CLUB · ALL-ROUND" style naming everywhere); any leftover callout ghosts at match intro.
5. Crowd-loop leak message at quit: stop/free streams on exit cleanly if feasible.
6. Sound pass: listen-proxy checks (RMS/peak levels balanced across events, no clipping when 10 events overlap); if crowd sounds are weak and Kenney CC0 packs are downloadable without login (https://kenney.nl/assets/category:Audio), replace crowd cheer/ooh/applause/ambience with CC0 recordings (log in CREDITS); otherwise improve the synth.
7. AI balance sanity: player-bot (T003, moderate skill) vs each AI level in a best-of-1: L0 should lose to the moderate bot, L3 should beat it; tune profiles if not. Add a few serve faults at L0/L1 (≈ 2–4 %).

8. **UI text size**: several captions (e.g. "OPPONENT LEVEL", the title tagline, keyboard help, stat labels in results) render below ART_BIBLE §6's 14 px minimum at 1440×900 (`docs/inspection/T009/style_check.png`). Enforce the type scale in the theme/ui_kit; re-capture T009 screens.
9. `tools/play.sh` header: a plain launch now opens the menus; document `--menu` and the match flags.
10. Music: optional short CC0 menu loop (Kenney music jingles or synthesised) on the Music bus at low volume, off during rallies; skip if no good CC0 source.

## Performance tiers
- Quality Low / Medium / High measured in every venue: avg + worst ms over a 20 s live rally soak (vsync off loop as in earlier tests). Targets on this Mac: High worst ≤ 12 ms, Medium worst ≤ 10 ms, Low worst ≤ 8 ms. Also simulate a weaker GPU by rendering at 1.5× resolution scale and report.
- Auto quality: first launch picks a tier from a 3 s benchmark; Settings overrides.

## Mac build
- Export templates: if `~/Library/Application Support/Godot/export_templates/4.7.2.stable/` is missing, download the official Godot 4.7.2 export templates (`Godot_v4.7.2-stable_export_templates.tpz`) from the official GitHub releases page of godotengine/godot (or the official godotengine.org download mirror) and install them there. Do not use unofficial sources.
- `godot/export_presets.cfg` with a macOS preset (universal, ad-hoc signed or unsigned, no notarization), app name "SpinRally", a simple original icon (coral/cyan bat-and-ball mark drawn by a script into `godot/assets/ui/icon.png`, 1024×1024).
- Export headless: `Godot --headless --path godot --export-release "macOS" ../build/SpinRally.app` (or .zip then unzip). Launch the built app minimized-safe: run its binary with a test flag that plays 10 s of AI-vs-bot and quits, and capture its log. Report the app size.
- `README.md` at repo root: what the game is, how to play (controls), how to launch (`tools/play.sh` or the app), settings, credits pointer.

## Acceptance test
1. `run_all.gd` passes.
2. Before/after for fixes 1–3 with numbers/screenshots in `docs/inspection/T010/`.
3. Perf table for 5 venues × 3 tiers.
4. `build/SpinRally.app` exists, launches, runs the 10 s self-test, exits 0 (log pasted). `build/` stays gitignored.
5. Negative: no characters (rule 11); no hard-coded UI colours; no non-CC0/OFL assets (CREDITS complete).
6. Final contact sheet `docs/inspection/T010/final_sheet.png`: title, quick match, play view in 3 venues, results.

## Report
Six headings, real output.
