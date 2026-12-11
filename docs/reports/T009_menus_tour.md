# T009 report (condensed by lead)

**Accepted 2026-12-11.** Lead re-ran run_all.gd: 185 passed.
- app.tscn main scene: title (menu backdrop orbit), quick match (venue thumbs, level Rookie/Club/Pro/Champion, style, best-of), World Tour (5 cups × QF/SF/Final, 15 invented opponents as name + town + style icon, rank #120→#1, user://tour.save), practice menu + target rings, settings (saved/applied live), calibration (3 swings → swipe_full_speed), first-launch flow, 5-step tutorial, pause (sim frozen, cursor freed), results with stats + trophy animation. Command-line flags still start a match directly.
- Style scan: 34 files, 0 colour/font literals; style_check.png consistent.
- Remaining (→ T010): caption labels below the 14 px minimum on some screens; play.sh header stale (plain launch now opens menus); no music tracks; auto quality untested in a real window; calibration/tutorial untested by a human.
