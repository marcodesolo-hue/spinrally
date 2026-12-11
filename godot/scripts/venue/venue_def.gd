extends Resource
## T006: everything that distinguishes one venue (ART_BIBLE section 2) from another.
## Instances live in res://venues/<id>.tres; venue_builder.gd turns one into a scene.
## Colours are written as sRGB hex in the .tres; the builder converts where shaders need
## linear values. No class_name on purpose (preload this script instead).

@export var id := ""
@export var display_name := ""
@export var tagline := ""
## Theme builder in venue_themes.gd: rooftop | boardwalk | lodge | dome | arcade.
@export var theme := ""

@export_group("Palette")
@export var color_a := Color.WHITE
@export var color_b := Color.WHITE

@export_group("Table")
## Deep, venue-matched top (ball contrast >= 3:1, ART_BIBLE section 7).
@export var table_top_color := Color("2d1a8c")
@export var apron_color := Color("ffcf3f")
@export var table_base_color := Color("1d1f2a")
@export var net_post_color := Color("2b2f3a")

@export_group("Floor")
## Base name of a CC0 texture set in res://assets/textures/venues/ (<name>_diff_1k.jpg etc).
@export var floor_texture := "laminate_floor_02"
@export var floor_tex_metres := 2.0 ## one texture tile covers this many metres
@export var outer_color := Color("1a1240") ## surround (multiplies the texture, 0.5 grey = unchanged)
@export var outer_tex_saturation := 1.0
@export var outer_roughness := 0.35
@export var outer_normal := 0.6
@export var court_color := Color("5a32e0")
@export var court_detail := 0.15 ## how much texture shows through the court paint
@export var court_roughness := 0.18
@export var court_normal := 0.25
@export var court_half := Vector2(3.1, 6.0)
@export var line_color := Color.WHITE
@export var line_width := 0.05
@export var line_emission := 0.0
@export var border_color := Color("ffcf3f")
@export var border_width := 0.0
@export var border_emission := 0.0
## 0 solid border, 1 checkerboard border (border_color / border_color_2), 2 diagonal stripes.
@export var border_mode := 0
@export var border_color_2 := Color.BLACK
## 0 plain, 1 arcade-carpet confetti on the surround, 2 wet patches (puddle reflections).
@export var outer_pattern := 0
## Court emblem (no text): 0 none, 1 rings, 2 sunburst, 3 snowflake, 4 neon grid, 5 pixel checker.
@export var emblem_mode := 0
@export var emblem_color := Color.WHITE
@export var emblem_strength := 0.12
@export var emblem_emission := 0.0
@export var vignette := 0.55 ## surround brightness far from the court (1 = no falloff)
## Floor plane extent (x, z, width, depth) in metres. Outdoor venues end at the roof / deck edge.
@export var floor_rect := Rect2(-30, -30, 60, 60)

@export_group("Sky and environment")
@export var hdri := "" ## res://assets/hdri/... (sky + reflections)
@export var outdoor := false ## true: the HDRI is the visible background
@export var sky_exposure := 1.0
@export var sky_saturation := 1.0
@export var sky_tint := Color.WHITE
@export var sky_horizon_tint := Color.WHITE
@export var sky_rotation := 0.0
@export var sky_stars := 0.0
## Ambient/reflection light from the sky, relative to the visible sky (and a cap on its HDR peaks).
@export var sky_radiance_scale := 1.0
@export var sky_radiance_clamp := 64.0
@export var background_color := Color("05030c")
@export var ambient_color := Color("2a2450")
@export var ambient_energy := 0.6
@export var ambient_sky_contribution := 0.4
@export var reflection_energy := 1.0
@export var fog_color := Color("120a2a")
@export var fog_density := 0.006
@export var tonemap_exposure := 1.0
@export var tonemap_white := 6.0

@export_group("Lights")
@export var key_color := Color("fff4e6")
@export var key_energy := 9.0
@export var key_height := 7.5
@export var key_angle := 34.0
@export var fill_color := Color("b8c4ff")
@export var fill_energy := 0.25
@export var rim_left_color := Color("6a3cff")
@export var rim_right_color := Color("ffcf3f")
@export var rim_energy := 3.0

@export_group("Crowd")
@export_range(0.0, 1.0) var crowd_density := 0.8
@export var crowd_shirts: PackedColorArray = PackedColorArray([Color("6a3cff"), Color("ffcf3f")])
@export var crowd_excitement := 0.25

@export_group("Banners")
@export var banner_texture := "" ## res://assets/textures/venues/banners_<id>.png
@export var banner_energy := 1.6
