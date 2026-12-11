# T013 report (condensed by lead)

**Accepted 2026-12-11.** Lead re-ran run_all.gd: 204 passed.
- Roll = 60° · tanh(x / 0.6) about the camera view axis, critically damped (90 % in 62 ms, no overshoot); no forehand/backhand flip; camera always sees black, opponent always shows red; visual arc, lunge (0.08 m), follow-through (0.1 m + 12° roll); opponent mirrored. Contact point unchanged (0.0 px); bot rally 100/100; soak 0 face switches; frame time +0.02–0.04 ms.
- compare_refs.png: lean direction now matches Fury refs. Differences left: our handle hangs long and straight; Fury's is tilted toward the camera (foreshortened). Lunge hides the ball behind the blade for ~1 frame at contact. Wall-bot opponent_bat.gd still not continuous (unused in matches since T012).
- User request relayed via agent: cursor = side + forward/back, height automatic → T014.
