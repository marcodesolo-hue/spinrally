# T002 — Art kit 1: bat, ball, stylized table (Blender → GLB), CC0 textures

**Depends on:** nothing. **Runs in parallel with:** T001 (it owns `godot/` except `godot/assets/`; you must not touch its files or run Godot).

## Objective
Original, stylized, game-ready models exported as GLB into `godot/assets/models/`, built by reviewable headless Blender scripts, with renders proving they look good:
1. **Bat** (`bat.glb`): ITTF-like blade (~15 × 15.8 cm head), red rubber one side, black the other, visible sponge/ply edge, flared handle with a coloured stripe (stripe colour as a separate material `BatStripe` so the game can tint it). Origin at blade centre, red face toward +Z (glTF), handle along −Y. ≤ 6k tris. This bat is seen BIG in the foreground, so it must look great up close: bevelled edges, subtle rubber pimple normal/roughness, wood grain on the handle.
2. **Table** (`table.glb`): 2.74 × 1.525 m top at height 0.76 m (top surface exactly y=0.76, centred at origin, long axis Z). Stylized chunky base: two solid tapered pedestal blocks or a sleek sculpted A-frame (our own design, not a copy of any brand or of the references), separate materials named `TableTop`, `TableLines` (or lines baked into top texture), `TableEdge`, `TableBase`, `TableApron` so venues can recolour. Net assembly separate: `net.glb` (mesh with alpha, white tape band, posts/clamps), net height 15.25 cm, overhang 15.25 cm each side. ≤ 8k tris table, ≤ 2k net.
3. **Ball** (`ball.glb`) optional — a UV sphere r=0.02 with a subtle seam texture; ≤ 600 tris.

## Inputs
- `~/Projects/SpinRally/ART_BIBLE.md` §3–§4, `PLAN.md` §2 (what we must NOT copy).
- Framing references (bat size on screen only): `references/fury_ref_1.png`, `fury_ref_2.png`. Do not copy their table base design or logos.
- Ideas only (read-only, don't modify): `~/Projects/PingPong/tools/paddle_blender.py`, `~/Projects/PingPong/tools/make_textures.py`, and the render `~/Projects/PingPong/assets/blender/paddle_preview.png`.
- Blender 5.2.2: `/Applications/Blender.app/Contents/MacOS/Blender --background --python <script>`.
- CC0 textures allowed: Poly Haven (https://polyhaven.com, API https://api.polyhaven.com), ambientCG. Download with curl into `assets/source_textures/` (keep sizes ≤ 2k, jpg). Record each in `assets/CREDITS.md` (asset name, URL, licence CC0). Procedurally generated textures (Python/PIL or Blender bake) are fine too.

## Constraints
- Files you may create/modify: `tools/blender/*.py`, `tools/textures/*.py`, `assets/blender/*.blend`, `assets/source_textures/**`, `assets/CREDITS.md`, `godot/assets/models/**`, `godot/assets/textures/**`, `docs/inspection/T002/**`.
- **Never use the Blender MCP / the user's open Blender window.** Headless Blender only. Never open other projects' .blend files.
- Do not run Godot (T001 is importing in parallel). Godot will import your GLBs later.
- No Tripo.
- Textures embedded in GLB (`export_format='GLB'`, images packed) and also saved as jpg/png in `godot/assets/textures/` for reuse.
- Real-world scale, metres, apply transforms before export, +Y up in glTF.

## Render-compare loop (required)
For each asset: render with Eevee headless (3-point light, neutral grey backdrop) from (a) a hero ¾ view, (b) the in-game angle (bat: from above-behind like it would sit in the foreground of the reference; table: from a high camera behind one end ~1.3 m above the table, ~1.6 m behind it). Save PNGs into `docs/inspection/T002/`. **Look at each render yourself**, list what looks off (scale, silhouette, materials, plasticky look, edges), fix, re-render. At least 3 iterations per asset; keep iteration images named `*_v1.png`, `*_v2.png`… Final: `docs/inspection/T002/kit_final.png` showing bat + table + net together from the in-game angle.

## Acceptance test
1. Each GLB exists; a headless Blender verification script re-imports each GLB into an empty scene and prints dimensions (bounding box), tri count, material names, and confirms the table top max y = 0.76 ± 0.002 and bat blade size. Paste output.
2. Final renders exist and you describe them honestly against ART_BIBLE §3–§4.
3. Negative: no material named with defaults (`Material.001`), no unapplied scale (all object scales 1.0 on re-import), no image textures missing from the GLB (print packed image count).
4. `assets/CREDITS.md` lists every downloaded file.

## Rollback
Delete the files listed under Constraints.

## Report
Six headings: Task completed / Files created or modified / Implementation details / Tests performed and actual results / Remaining problems / Suggested next steps.
