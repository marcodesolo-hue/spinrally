# T014a — Bat visuals correction (narrow)

**Depends on:** T014 (committed). Visual only: do not change physics, contact, auto height, swipe/brush mapping or AI decisions.

## Failure (lead review of `docs/inspection/T014/compare_refs.png`)
1. **Lean too weak**: with the bat right of centre, ours hangs nearly vertical (handle straight down); Fury ref 1 shows the blade leaning ~45° outward with the handle pointing down-left toward the player; ref 2 (left) handle points right, nearly horizontal. After T014's 28° handle tilt the on-screen lean collapsed. Target: on-screen handle angle from vertical ≈ 35–50° at the table side edges, ≈ 60–75° at full reach; upright at centre.
2. **Handle too long on screen**: Fury's handle ≈ 0.5× blade length on screen; ours ≈ 0.9×. Foreshorten by pitching the handle toward the camera more and/or a visual-only handle scale on the player bat (don't edit `bat.glb`; scale the handle node or use a shorter variant at runtime).
3. **Black face reads grey** near the centre (tilt reflects the overhead key light). Make it read black/charcoal under every venue's lighting: raise rubber roughness, lower specular, slight dark tint or a material override for the player bat, keeping a subtle sheen/rim so its edge reads against dark floors.
4. **Opponent bat reads as a dark maroon sliver**: its red face must read clearly as red and show a visible area (not edge-on) at its rest and swing poses; brighten/raise emission slightly on the opponent's red rubber and fix its pitch so the face is turned toward the player camera (keep the never-flip rule; the T013 opponent soak must still report 0 switches with min dot ≥ 0.2).
5. Balance test robustness: `t010_balance.gd` L0 serve-fault gate failed at 12 games (6.1 % vs ≤ 6 %). Make the gate statistically robust (use ≥ 24 games by default or a binomial confidence band) instead of tuning the AI.

## Files
`scripts/player/bat_controller.gd`, `scripts/ai/opponent_bat_view.gd`, `scripts/sim/tuning.gd` (visual dials only), a material override resource under `godot/assets/materials/` if needed, `tests/t010_balance.gd`, `tests/visual/t014a_capture.gd`, `docs/inspection/T014a/**`.

## Acceptance
1. `run_all.gd` passes (223+). T003/T013/T014 gates unchanged (contact point, under-cursor 0 px, no face flip).
2. `docs/inspection/T014a/compare_refs.png` (ours left/right/centre vs both Fury refs) and `roll_strip.png` (7 positions): measured on-screen handle angle per position printed; handle/blade on-screen length ratio printed (target 0.45–0.65).
3. Face colour: mean luminance of the player's black face ≤ 0.12 (linear) and opponent red face hue within ±15° of red with saturation ≥ 0.45, in all 5 venues (print per venue).
4. Iterate ≥ 3 times; describe each.
5. `t010_balance.gd` passes at its default size.

## Report
Six headings, real output.
