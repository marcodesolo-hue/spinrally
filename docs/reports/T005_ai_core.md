# T005 report (condensed by lead)

**Accepted 2026-12-11.** run_all.gd 148 passed; bench 18 gates 0 failed.
- AiProfile (levels 0–3) × styles (allround/attacker/defender); AiPlayer predicts with noise after reaction delay, moves under speed/accel limits, strikes via ShotSolver through swept contact; honest-noise errors + small documented unforced error; 5 serve kinds. ai_rally.gd self-contained runner; OpponentBatView (2×, backswing/contact/follow-through, fh/bh, celebrate/sulk); ai_demo.tscn.
- Win rate vs L1 ref over 30 games: L0 0 %, L1 53 %, L2 80 %, L3 100 %. Rally means 2.87 / 7.45 / 8.52 / 9.04. Returns of bot shots L0 49 %…L3 92 %. Serves 200/200 legal. Defender 91 % backspin, contact 0.91 m back.
- Remaining: read spikes to 22 ms, serve plan to 27 ms in one frame (T012); attacker pace ≈ all-round; no serve faults ever; L3 may be too strong — playtest.
