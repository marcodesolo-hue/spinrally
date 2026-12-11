# T001 report (condensed by lead; full report in session transcript)

**Accepted 2026-12-10.** Lead re-ran `run_all.gd`: 27 passed, 0 failed, exit 0.

- Deterministic BallSim (1/240 s substeps, drag, Magnus, impulse bounce with spin-friction coupling, net body/tape, resting contact), launcher with 5 solved presets, placeholder Grand Dome court, play camera eye (0, 2.05, 3.4) → (0, 0.3, −0.7), FOV 46.
- Key numbers: drop 0.30 m → rebound apex 0.2244 m; topspin lands shorter (0.926) than no spin (1.626) than backspin (3.092) at 4.5°; topspin exits faster after bounce (7.07 vs 5.69 m/s); sidespin ±0.228 m lateral; bit-identical repeat; 60 vs 144 Hz frames identical; predict == stepping.
- Frame time 8.3 ms (120 Hz display cap), render CPU 0.34 ms.
- Remaining: table side edges/underside not collidable (ball below table height passes through); topspin speed-up after bounce is from arcade dial `table_spin_kick`; camera ~8 % smaller table than reference (T003 retunes with the bat in view); headless import also imported T002's assets (harmless).
