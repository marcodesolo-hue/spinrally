# T014 report (condensed by lead)

**Accepted (controls) 2026-12-11; visuals rejected → T014a.** Lead re-ran run_all.gd: 223 passed.
- Auto height (default) + manual mode (Settings "Bat height", --height-mode): cursor ray picks x/depth, bat height from BallSim.predict crossing, split target + critically damped offset (90 % in 70 ms), neutral table + 0.2 m, toss rule for serves; swipes read on the T003 brush plane so stroke semantics unchanged.
- Results: height error median 0.3 mm / p95 0.5 mm; bot rally 100/100 auto and manual; anti-tunnelling 100/100; bat under cursor 0 px (unclamped); settings persist across restart; ball visible at contact (lunge held + contact recess).
- Rejected visuals (compare_refs.png): player bat hangs nearly vertical at the side (lean much weaker than Fury's ~45°); black face reads grey under overhead light; opponent bat reads as a dark maroon sliver; handle still long. Balance gate (L0 serve faults) flaky at 12 games.
