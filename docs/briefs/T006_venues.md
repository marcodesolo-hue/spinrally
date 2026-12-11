# T006 — Venues (5) + crowd, using the art kit

**Depends on:** T001, T002 (done). **Runs in parallel with:** T003 (it owns `scripts/main.gd`, `scenes/main.tscn`, `scripts/player/`, `scripts/practice/`, `scripts/view/play_camera.gd`, `scripts/sim/`). You must NOT edit those. Integration into the main scene is a later small task; you build self-contained venue scenes plus a preview scene.

## Objective
Five original, good-looking venues from ART_BIBLE §2 (Neon Rooftop, Sunset Boardwalk, Snow Lodge, Grand Dome, Arcade Hall), each a scene that contains everything around the table: floor and court, barriers with banners showing the venue name, stands/crowd or skyline as the theme needs, lights, sky/environment, and the T002 table + net recoloured to the venue palette. Bright, saturated, glossy, clean; the lit court is brightest, surroundings fall off darker; the ball must always read.

## Inputs
- `ART_BIBLE.md` §1–§3, §7 (venue palettes and readability); `PLAN.md` §2 (we do NOT copy Ping Pong Fury's flag-coloured city courts with the city name on the floor; venue names go on barrier banners and the table apron only).
- Framing: the play camera (eye (0, 2.05, 3.4) → (0, 0.3, −0.7), FOV 46 in `godot/scripts/view/play_camera.gd`; T003 may tweak it slightly) — judge every venue from this camera. `references/fury_ref_*.png` show the kind of overall richness to aim for (lit court, dark stands, banners, glossy floor) — not the designs.
- Art kit: `godot/assets/models/table.glb` (materials TableTop/TableLines/TableEdge/TableBase/TableApron), `net.glb`, `ball.glb`. Table top y 0.76, long axis Z, player at +Z.
- Blender 5.2.2 headless for any props (stands, skyline pieces, lamps, palms, barriers, ball-machine-free): `/Applications/Blender.app/Contents/MacOS/Blender --background --python …`. Never use the Blender MCP / the user's open Blender window.
- **Real textures welcome**: CC0 from Poly Haven (API `https://api.polyhaven.com/assets?t=textures`, files via `https://api.polyhaven.com/files/<id>`; HDRIs for skies) and ambientCG. 1k–2k jpg, put sources in `assets/source_textures/`, Godot copies in `godot/assets/textures/venues/`, HDRIs in `godot/assets/hdri/` (≤ 2k). Log every download in `assets/CREDITS.md` (name, URL, CC0).
- Fonts for banner text: draw banner textures with a script (Python in Blender's Python or a Godot tool script) using an OFL font you download (Oswald from github.com/google/fonts, licence logged), or bake text in Blender.

## Required design
- `godot/scripts/venue/venue_def.gd` (Resource: id, display name, palette colours, table top/apron colours, floor, sky/env, lights, crowd density) and `godot/venues/*.tres` for the 5 venues.
- `godot/scenes/venues/<id>.tscn` per venue (or one `venue.tscn` built from a VenueDef by `scripts/venue/venue_builder.gd` plus per-venue prop scenes — your call, document it). Root node exposes `apply_to_table(table_node)` or contains the table itself; T008/integration will instance it in main.
- **Crowd**: cheap instanced (MultiMesh) stylized spectators in the stands for indoor venues (Grand Dome, Arcade Hall, Snow Lodge), with a per-instance colour and a simple bob animation hook `set_excitement(x)`. Outdoor venues get skyline/props instead of or alongside a smaller crowd.
- Lighting per venue: a key spotlight on the table with shadows, stage-light look (visible light cones or glowing fixtures as emissive meshes, not expensive volumetrics), glossy floor via roughness (no SSR required; SSR only on a High setting flag `quality_high`).
- `godot/scenes/venue_preview.tscn` + `scripts/venue/venue_preview.gd`: loads a venue by id from the command line (`-- --venue=neon_rooftop`), places the play camera and a static ball above the table, for screenshots.
- Performance: each venue ≤ 150k triangles visible, ≤ 120 draw calls on Medium; report measured numbers.

## Files
Create: `godot/scripts/venue/**`, `godot/venues/**`, `godot/scenes/venues/**`, `godot/scenes/venue_preview.tscn`, `godot/assets/venues/**`, `godot/assets/textures/venues/**`, `godot/assets/hdri/**`, `godot/assets/fonts/**`, `tools/blender/venue_*.py`, `assets/blender/venue_*.blend`, `assets/source_textures/**`, `godot/tests/visual/t006_*.gd`, `godot/tests/unit/test_venues.gd`, `docs/inspection/T006/**`. Modify: `assets/CREDITS.md`. Nothing else.
Note: T003 runs Godot imports in parallel; that's fine, but do not delete or rename anything outside your paths.

## Render-compare loop (required)
For each venue: capture from the play camera (minimized window via `tests/test_window.gd`, 1440×900) to `docs/inspection/T006/<id>_vN.png`. Look at each image, list what is off (empty/boring areas, muddy colours, ball not reading, too dark/too bright, banner text unreadable, anything that looks like Fury's arenas), fix, re-capture. ≥ 3 iterations per venue. Final: `docs/inspection/T006/<id>_final.png` for all 5 and a contact sheet `venues_sheet.png`.

## Acceptance test
1. `run_all.gd` still passes; new `test_venues.gd` checks: all 5 VenueDefs load, every venue scene instantiates headless without errors, the table top is at y 0.76 in each, venue palette colours are applied to TableTop/TableApron materials.
2. Per venue, print measured triangle count and draw calls (`RenderingServer.get_rendering_info`) from the preview scene, and ms/frame over 300 frames (vsync off, as in `tests/visual/t001_frametime.gd`).
3. Ball readability: in each final screenshot sample the ball pixels vs the surrounding table pixels; contrast ratio ≥ 3:1 (print it).
4. Negative: no venue shows its name on the floor; no default grey StandardMaterial anywhere visible (print a check of materials without albedo texture or custom colour).
5. CREDITS.md lists every downloaded file.

## Report
Six headings, real output, and the paths of the 5 final screenshots.
