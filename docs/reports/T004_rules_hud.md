# T004 report (condensed by lead)

**Accepted 2026-12-10.** Lead re-ran run_all.gd: 95 passed, 0 failed.
- rally_referee (24/24 scripted sequences: let, volley, edge in, side face out, double bounce, net, long, wide…), match_state (serve every 2, every point from 10-10, win by 2, bo1/3/5), match_session phases, toss-and-strike player serve (click or upward flick) with own-side-first serve solver, wall bot (4 serve kinds) as floating bat.
- UI foundation: ui_palette.gd + ui_theme_builder.gd → ui/theme.tres per ART_BIBLE §6; HUD score bar, pips, GAME/MATCH POINT/DEUCE pill, hint pill, callouts; practice HUD restyled.
- Table body collision: sides/ends/underside; top edge = in, side face = out.
- main.tscn now starts in match mode (modes: match, practice, launcher).
- Remaining: serve solve hitch up to 37 ms (bot) / 22 ms (player) in one frame; wall bot never errs (T005 replaces); opponent bat drawn 1.5×; no human playtest yet.
