# T015 — Table details: report

## Task completed
All three parts are built and rendered in the five venues. Done in a cloud session on the public snapshot, so two things from the request are missing: there is no side-by-side with Fury (`references/` is not in the public repo, so the Fury screenshots were never seen: the work follows the written description), and the result has not been looked at on the Mac.

## Files created or modified
- `tools/blender/table.py`: new slab edge, open base, new net assembly. `assets/blender/table.blend`, `godot/assets/models/table.glb`, `net.glb` regenerated.
- `tools/textures/make_kit_textures.py`: net mesh recipe. `godot/assets/textures/net_mesh.png` regenerated (the other kit textures were left as committed).
- `tools/blender/venue_banners.py`: `build_panel()` and `--panels-only`. New `godot/assets/textures/venues/name_panel_<id>.png` (1280 x 200), one per venue. The banner atlases were not regenerated.
- `godot/scripts/venue/venue_builder.gd`: name boards on the end panels, `TableSlab` and `TableLeg` materials.
- `godot/tests/visual/t015_table_capture.gd`: play view and three close-ups per venue.
- `ART_BIBLE.md` section 3, `TASK_QUEUE.md`, `docs/briefs/T015_table_details.md`, `docs/inspection/T015/`.

## Implementation details
- **Net.** Mesh texture: light blue-grey threads (#c6d2e6) at 62 % opacity, thinner than before, 1.2 cm cells, plus a 7 % veil in the holes; from the play camera it averages to a pale haze and the table shows through. Tape 2.4 cm (was 1.5), off-white with a darker hem and a rounded bevel. Posts 3.4 cm square (was 2), dark (`NetPole`, never recoloured). Each post has an angled clamp: a side plate that rises from the table edge to the post, an upper jaw on the playing surface and a lower jaw under the slab (`NetPost`, so the venue's `net_post_color` colours it).
- **Edge.** The slab is 6 cm thick (was 2.5): white band 8 mm, accent trim 9 mm (`TableApron`), dark edge 43 mm (`TableSlab`). The builder sets `TableSlab` to the venue's top colour x 0.6 with a little self-light, because the edge is vertical and the venue lights come from above: without it the edge rendered black, not navy.
- **Base.** Pedestals, plinths and the old apron are gone. Four 7.5 cm white legs (`TableLeg`), black feet (`TableBase`), an accent socket with an angled shoulder above each foot, an accent frame: a 1.2 x 0.215 m panel between the legs at each end (face 17 cm back from the table end), slim rails along the sides and one cross rail under the net. The name board (1.152 x 0.18 m) sits inside the panel's raised rim.
- **Why the panel hangs 4.5 cm below the slab.** From the play camera the slab's overhang hides everything above about 0.63 m at the panel's depth. A panel right under the slab would lose the top of its letters, so the panel spans 0.44 to 0.655 m and the whole name is visible in play.
- **Colours.** The request says red. The models' own colours are red, navy and white, but the venue builder recolours the accent parts to each venue's `apron_color` / `net_post_color`, as it did before (ART_BIBLE: venue-matched table). A venue whose apron colour is red gets the red trim, frame and brackets.
- GLB materials: table `TableTop, TableLines, TableEdge, TableSlab, TableApron, TableLeg, TableBase`; net `NetMesh, NetTape, NetTapeHem, NetPole, NetPost`.

## Tests performed and actual results
- `tools/blender/verify_kit.py`: `RESULT ALL PASS` (table 3000 tris of 8000, top max y 0.76000, 1.5250 x 2.7400; net 1458 tris of 2000, tape top 0.9125, ends at x = 0.915).
- `godot --headless --path godot -s res://tests/run_all.gd`: `== 223 passed, 0 failed`.
- `t015_table_capture.gd`, all five venues, Godot 4.7.2 Forward+ on software Vulkan. Colour of the top seen through the mesh against the bare top next to it (0 = invisible net): neon_rooftop 0.151, sunset_boardwalk 0.158, snow_lodge 0.156, grand_dome 0.196, arcade_hall 0.218. The old dark mesh in grand_dome, measured through the mirrored spot: 1f14a2 against a top of 2819b4 (darker than the top); the new one 493eb5 (lighter).
- Sheets: `docs/inspection/T015/compare_play.png`, `compare_closeups.png` (grand_dome before and after), `venues_play.png` (all five venues after, plus one close-up).
- Iterations: (1) first build: slab edge rendered black; (2) slab at 0.85 of the top colour, still black, lighting not albedo was the cause; (3) slab and legs given self-light: edge reads navy, legs white.

## Remaining problems
- Built with Blender 5.3.1 (`bpy` module) and Godot 4.7.2 on Linux, not the Mac's Blender 5.2. Not viewed on the Mac's renderer.
- The menu thumbnails (`godot/assets/ui/venue_thumbs/`) still show the old table: run `tools/make_venue_thumbs.sh` on the Mac (regenerating them here changed their framing, so they were left alone).
- The placeholder court (`--venue=none`, `main.gd`) keeps its old box table.
- In play the bat can cover part of the name, as it could before.

## Suggested next steps
Compare `docs/inspection/T015/compare_play.png` with `references/fury_table_closeup.png` on the Mac, regenerate the thumbnails there, and adjust panel height or leg inset if Fury's proportions differ.
