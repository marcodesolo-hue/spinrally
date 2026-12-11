extends SceneTree
## T010 final contact sheet: docs/inspection/T010/final_sheet.png, 3 x 2 tiles at half size
## (720 x 450 each, 8 px navy gutters). Row 1: title, quick match, results. Row 2: live-rally
## play view in Neon Rooftop, Snow Lodge, Grand Dome. Sources are this task's captures:
## ui/*_after.png (t009_walkthrough re-run) and framing/T012_<venue>_play_t010.png (t012_capture
## re-run).
##   Godot --headless --path godot -s res://tests/visual/t010_sheet.gd

const UiPalette := preload("res://scripts/ui/ui_palette.gd")
const DIR := "res://../docs/inspection/T010/"
const TILES := [
	"ui/title_after.png", "ui/quick_match_after.png", "ui/results_after.png",
	"framing/T012_neon_rooftop_play_t010.png", "framing/T012_snow_lodge_play_t010.png",
	"framing/T012_grand_dome_play_t010.png",
]
const TW := 720
const TH := 450
const G := 8


func _initialize() -> void:
	var sheet := Image.create(3 * TW + 4 * G, 2 * TH + 3 * G, false, Image.FORMAT_RGB8)
	sheet.fill(UiPalette.BG)
	var missing := 0
	for i in TILES.size():
		var path := ProjectSettings.globalize_path(DIR + TILES[i])
		var img := Image.load_from_file(path)
		if img == null or img.is_empty():
			print("missing %s" % path)
			missing += 1
			continue
		img.convert(Image.FORMAT_RGB8)
		img.resize(TW, TH, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(img, Rect2i(0, 0, TW, TH), Vector2i(G + (i % 3) * (TW + G), G + (i / 3) * (TH + G)))
	var out := ProjectSettings.globalize_path(DIR + "final_sheet.png")
	sheet.save_png(out)
	print("final sheet -> %s (%dx%d, %d missing)" % [out, sheet.get_width(), sheet.get_height(), missing])
	quit(0 if missing == 0 else 1)
