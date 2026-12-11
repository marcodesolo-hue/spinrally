# SpinRally — asset credits

Every external file used in the project is listed here with its source URL and licence (CC0 only, see AGENTS.md rule 8).

## Downloaded files
T002 (art kit 1) used no downloads. T006 (venues) downloaded the files below on 2026-12-10. Originals are kept in `assets/source_textures/`; the copies Godot uses are in the folder named in each row.

### Textures (Poly Haven, CC0 1.0), 1k JPG: `_diff_1k.jpg`, `_nor_gl_1k.jpg`, `_rough_1k.jpg` -> `godot/assets/textures/venues/`
Download URL pattern: `https://dl.polyhaven.org/file/ph-assets/Textures/jpg/1k/<id>/<id>_{diff,nor_gl,rough}_1k.jpg`

| Poly Haven id | Page | Used for |
|---|---|---|
| `plank_flooring_04` | https://polyhaven.com/a/plank_flooring_04 | Sunset Boardwalk deck/floor |
| `concrete_tiles_02` | https://polyhaven.com/a/concrete_tiles_02 | Neon Rooftop floor, rooftop slab |
| `corrugated_iron` | https://polyhaven.com/a/corrugated_iron | Neon Rooftop AC units / sheds |
| `herringbone_parquet` | https://polyhaven.com/a/herringbone_parquet | Snow Lodge floor |
| `dark_planks` | https://polyhaven.com/a/dark_planks | Snow Lodge timber walls / stands |
| `laminate_floor_02` | https://polyhaven.com/a/laminate_floor_02 | Grand Dome floor |
| `dirty_carpet` | https://polyhaven.com/a/dirty_carpet | Arcade Hall carpet base (neon confetti is procedural on top) |

### HDRIs (Poly Haven, CC0 1.0) -> `godot/assets/hdri/`
Download URL pattern: `https://dl.polyhaven.org/file/ph-assets/HDRIs/hdr/<res>/<id>_<res>.hdr`

| File | Page | Used for |
|---|---|---|
| `rogland_clear_night_2k.hdr` | https://polyhaven.com/a/rogland_clear_night | Neon Rooftop sky (graded magenta, plus procedural stars) |
| `kloppenheim_06_puresky_2k.hdr` | https://polyhaven.com/a/kloppenheim_06_puresky | Sunset Boardwalk sky (graded to sunset) |
| `snowy_forest_path_01_2k.hdr` | https://polyhaven.com/a/snowy_forest_path_01 | Snow Lodge ambient / reflections |
| `circus_arena_1k.hdr` | https://polyhaven.com/a/circus_arena | Grand Dome ambient / reflections |
| `wooden_studio_10_1k.hdr` | https://polyhaven.com/a/wooden_studio_10 | Arcade Hall ambient / reflections |

(`qwantani_sunset_puresky_2k.hdr` was downloaded for evaluation and deleted unused.)

### Font -> `godot/assets/fonts/Oswald-Bold.ttf` (licence copy `godot/assets/fonts/OFL.txt`)
| File | Source | Licence | Used for |
|---|---|---|---|
| `Oswald-Bold.ttf` | https://github.com/googlefonts/OswaldFont/raw/main/fonts/ttf/Oswald-Bold.ttf | SIL Open Font License 1.1 (text from https://github.com/google/fonts/blob/main/ofl/oswald/OFL.txt) | Banner lettering, rendered into the banner PNGs by `tools/blender/venue_banners.py` |

Note: Oswald is OFL, not CC0. OFL permits use, embedding and redistribution in a game (the licence text ships alongside); it was chosen because no CC0 condensed display face of comparable quality was found. Flagged for the reviewer in the T006 report.

### Fonts for the UI (T004) -> `godot/assets/fonts/`
| File | Source | Licence | Used for |
|---|---|---|---|
| `Inter-Regular.ttf`, `Inter-SemiBold.ttf` (licence copy `Inter-OFL.txt`) | `extras/ttf/` of https://github.com/rsms/inter/releases/download/v4.1/Inter-4.1.zip (sha256 Regular 40d692fc..., SemiBold 78a843fa...) | SIL Open Font License 1.1 | UI body text (ART_BIBLE 6), via `godot/ui/theme.tres` |
| `Oswald-Bold.ttf` (T006's file, reused, not changed) | see above | SIL Open Font License 1.1 | UI headings, scores, numbers, buttons (ART_BIBLE 6), via `godot/ui/theme.tres` |

Inter is OFL like Oswald (ART_BIBLE 6 names both faces); the brief for T004 asked for an OFL font from Google Fonts' / the designers' GitHub.

## Original / generated assets (no third-party content)
| Asset | Made by | Licence |
|---|---|---|
| `godot/assets/textures/bat_rubber_red.jpg`, `bat_rubber_black.jpg`, `bat_rubber_normal.png`, `bat_rubber_rough.png`, `bat_handle_wood.jpg`, `bat_plies.jpg`, `net_mesh.png`, `ball_seam.jpg` | procedural, `tools/textures/make_kit_textures.py` (T002) | project-original |
| `godot/assets/models/bat.glb`, `table.glb`, `net.glb`, `ball.glb` (and `assets/blender/*.blend`) | procedural, `tools/blender/bat.py`, `table.py`, `ball.py` (T002) | project-original |

| `godot/assets/textures/venues/banners_<venue>.png` (5 banner atlases) | `tools/blender/venue_banners.py` (T006), headless Blender, Oswald Bold lettering | project-original |
| `godot/assets/venues/*.glb` (fan_paddle, palm, arcade_cabinet, water_tower, lamp_post, pendant_lamp, stage_fixture) and `assets/blender/venue_props.blend` | procedural, `tools/blender/venue_props.py` (T006) | project-original |
| `godot/assets/venues/shaders/*.gdshader` (floor, banner, props, crowd, sky grade, skyline, water, light cone) | written for T006 | project-original |

The rubber emblem (ring + swoosh, no text) and the table design (two tapered pedestals with a waist band) are our own and copy no brand or reference.

## T008 (feel library): sounds and FX, no downloads
T008 downloaded nothing. Every sound is synthesised by a project script; no third-party audio is used (Kenney/freesound packs were not needed).

| Asset | Made by | Licence |
|---|---|---|
| `godot/assets/audio/*.wav` (21 files: `bat_hit_rubber_1-3`, `bat_hit_edge_1-2`, `table_bounce_1-3`, `net_touch`, `floor_bounce_1-2`, `serve_toss`, `point_won`, `point_lost`, `crowd_ambience_loop`, `crowd_cheer`, `crowd_ooh`, `crowd_applause`, `ui_click`, `ui_hover`, `heartbeat_loop`) | synthesised (damped modes, filtered noise, formant voices, clap grains), `tools/audio/synth_sfx.py` (T008), fixed seeds | project-original |
| `godot/assets/fx/ribbon.gdshader`, `godot/assets/fx/fx_quads.gdshader` | written for T008 | project-original |

## T010 (polish and build): no asset downloads
T010 downloaded no assets. Kenney's audio catalogue (https://kenney.nl/assets/category:Audio, checked 2026-12-11) has no crowd pack, and its only music pack (Music Jingles, CC0) offers no direct download link without the site's download flow, so per the brief the synthesised crowd was improved instead and the menu music was synthesised too. The only download was the official Godot 4.7.2 export templates (build tooling, not shipped content: https://github.com/godotengine/godot/releases/tag/4.7.2-stable, SHA-512 checked against SHA512-SUMS.txt).

| Asset | Made by | Licence |
|---|---|---|
| `godot/assets/audio/crowd_ambience_loop.wav`, `crowd_cheer.wav`, `crowd_ooh.wav`, `crowd_applause.wav` (regenerated) | synthesised: more talker groups, a formant-coloured roar, finger whistles, shaped hand claps, denser applause; `tools/audio/synth_sfx.py --only=crowd` (T010), fixed seeds | project-original |
| `godot/assets/audio/music_menu_loop.wav` (19.2 s seamless loop, 100 BPM, I-V-vi-IV in C) | synthesised: detuned saw pad, plucked arpeggio, sine bass, kick and hat; `tools/audio/synth_sfx.py --only=music` (T010) | project-original |
| `godot/assets/ui/icon.png` (1024 x 1024 app icon: coral bat, cyan ball) | drawn by `godot/tools/make_icon.gd` (T010), UiPalette colours | project-original |
