extends SceneTree
## Venue thumbnails for the menus (T009): renders each venue's play view (main.tscn, the play
## camera, no HUD, no bats) in a minimized window and saves a 480 x 300 PNG to
## res://assets/ui/venue_thumbs/<id>.png. Run through tools/make_venue_thumbs.sh (which then
## imports the PNGs), or:
##   Godot --path godot -s res://scripts/ui/venue_thumb_tool.gd [-- --show]

const TestWindow := preload("res://tests/test_window.gd")
const VENUES := ["neon_rooftop", "sunset_boardwalk", "snow_lodge", "grand_dome", "arcade_hall"]
const OUT := "res://assets/ui/venue_thumbs/"
const SIZE := Vector2i(480, 300)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	TestWindow.prepare(root)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var fails := 0
	for id in VENUES:
		var m = load("res://scenes/main.tscn").instantiate()
		m.mode = "match"
		m.autoplay = false
		m.capture_mouse = false
		m.venue_id = id
		m.intro = false
		m.sound = false
		m.quality = "high"
		root.add_child(m)
		m.match_hud.visible = false
		m.bat.visible = false
		m.opp_bat.visible = false
		m.ball.visible = false
		for i in 24:
			RenderingServer.force_draw(false, 1.0 / 60.0)
			await process_frame
		var img := TestWindow.capture(root.get_viewport())
		img.resize(SIZE.x, SIZE.y, Image.INTERPOLATE_LANCZOS)
		var path := ProjectSettings.globalize_path(OUT + id + ".png")
		var err := img.save_png(path)
		if err != OK:
			fails += 1
		print("thumb %s -> %s (%s, %dx%d)" % [id, path, error_string(err), img.get_width(), img.get_height()])
		m.queue_free()
		await process_frame
		await process_frame
	quit(0 if fails == 0 else 1)
