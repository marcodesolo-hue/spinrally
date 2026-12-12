# T015 — Table details (net, top edge, base)

**Depends on:** T014a. Visual only: no physics, rules, camera or AI changes. User request, 2026-12-12.

## Request
Table details, match Fury (`references/fury_table_closeup.png`, `references/fury_ref_1.png`):
1. **Net:** light blue-grey see-through mesh (table visible through it), thicker off-white top tape with soft shading, chunkier dark posts with angled red clamp brackets.
2. **Table edge:** thicker dark navy edge under the white line and thin red trim, so the top reads as a solid slab.
3. **Base:** remove the dark slab. Four separate white square legs with red brackets and black feet at the bottom, a red frame/apron between the legs set back under the table, with the name in big dark letters filling the apron's height. Open underneath.

Screenshot close-up and play view next to Fury and commit.

## Files
`tools/blender/table.py`, `tools/blender/venue_banners.py`, `tools/textures/make_kit_textures.py` (net texture only), `godot/assets/models/table.glb`, `net.glb`, `godot/assets/textures/net_mesh.png`, `godot/assets/textures/venues/name_panel_<id>.png`, `godot/scripts/venue/venue_builder.gd`, `godot/tests/visual/t015_table_capture.gd`, `ART_BIBLE.md` section 3, `docs/inspection/T015/**`.

## Acceptance
1. `run_all.gd` passes; `tools/blender/verify_kit.py` passes (top at 0.76, 1.525 x 2.74, net top 0.9125, tri budgets).
2. Close-ups and the play view, before and after, in `docs/inspection/T015/`.
