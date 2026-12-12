extends SceneTree
## T015 table details (net, top edge, base): windowed captures of the table in a venue.
## Saves to docs/inspection/T015/ (or --out=<dir>):
##   <venue>_play.png         the play camera, idle
##   <venue>_close_end.png    the player's end from a low three-quarter view: top edge, name
##                            panel, legs, feet
##   <venue>_close_net.png    the net from the player's side: mesh, tape, post and clamp
##   <venue>_close_side.png   low side view: the open underside
## and prints, per venue, how much of the top's colour survives through the net mesh.
##   Godot --path godot -s res://tests/visual/t015_table_capture.gd [-- --venues=id[,id]] [--tag=v2] [--show]

const TestWindow := preload("res://tests/test_window.gd")
const TS := preload("res://scripts/sim/table_spec.gd")
const ALL := ["neon_rooftop", "sunset_boardwalk", "snow_lodge", "grand_dome", "arcade_hall"]
const DT := 1.0 / 60.0
const SHOTS := {
	"close_end": [Vector3(1.55, 1.12, 3.05), Vector3(0.05, 0.52, 1.25), 30.0],
	"close_net": [Vector3(0.62, 1.22, 1.5), Vector3(0.62, 0.8, 0.0), 30.0],
	"close_side": [Vector3(3.3, 0.75, 1.9), Vector3(0.0, 0.42, 0.25), 34.0],
}

var _tag := ""
var _out := "res://../docs/inspection/T015/"
var main


func _initialize() -> void:
	create_timer(600.0, true, false, true).timeout.connect(func() -> void:
		print("T015_CAPTURE FAIL watchdog")
		quit(2))
	_run.call_deferred()


func _arg(name: String, def: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % name):
			return a.trim_prefix("--%s=" % name)
	return def


func _save(img: Image, name: String) -> void:
	var path := ProjectSettings.globalize_path(_out + name + _tag + ".png")
	img.save_png(path)
	print("saved %s" % path)


func _settle(frames: int) -> void:
	for i in frames:
		RenderingServer.force_draw(false, DT)
		await process_frame


func _run() -> void:
	TestWindow.prepare(root)
	_out = _arg("out", _out)
	if not _out.ends_with("/"):
		_out += "/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	_tag = _arg("tag", "")
	if _tag != "":
		_tag = "_" + _tag
	for id in Array(_arg("venues", ",".join(ALL)).split(",")):
		await _venue(id)
	print("T015_CAPTURE DONE")
	quit(0)


func _venue(id: String) -> void:
	main = load("res://scenes/main.tscn").instantiate()
	main.mode = "match"
	main.autoplay = false
	main.capture_mouse = false
	main.venue_id = id
	main.ai_level = 1
	main.ai_style = "allround"
	main.machine_seed = 21
	main.intro = false
	main.sound = false
	root.add_child(main)
	await _settle(24)
	var play: Camera3D = main.play_camera
	_save(TestWindow.capture(root.get_viewport()), "%s_play" % id)

	# How see-through the net is: the top's colour straight through the mesh, next to the same
	# spot of the top just in front of the net.
	var vp_img := TestWindow.capture(root.get_viewport())
	var through := play.unproject_position(Vector3(-0.38, TS.TOP_Y + 0.07, 0.0))
	var bare := play.unproject_position(Vector3(-0.38, TS.TOP_Y, 0.18))
	var c_net := _mean(vp_img, through, 5)
	var c_top := _mean(vp_img, bare, 5)
	print("NET_SEE_THROUGH %s: through the mesh %s, bare top %s, colour distance %.3f" % [
			id, c_net.to_html(false), c_top.to_html(false),
			Vector3(c_net.r - c_top.r, c_net.g - c_top.g, c_net.b - c_top.b).length()])

	var cam := Camera3D.new()
	cam.near = 0.05
	cam.far = 200.0
	main.add_child(cam)
	for shot in SHOTS:
		var s: Array = SHOTS[shot]
		cam.fov = s[2]
		cam.look_at_from_position(s[0], s[1], Vector3.UP)
		cam.make_current()
		for n in main.find_children("*", "CanvasLayer", true, false):
			n.visible = false
		if main.get("bat") != null and main.bat is Node3D:
			main.bat.visible = false
		await _settle(6)
		_save(TestWindow.capture(root.get_viewport()), "%s_%s" % [id, shot])
	main.queue_free()
	await process_frame
	await process_frame


func _mean(img: Image, at: Vector2, r: int) -> Color:
	var acc := Vector3.ZERO
	var n := 0
	for y in range(int(at.y) - r, int(at.y) + r + 1):
		for x in range(int(at.x) - r, int(at.x) + r + 1):
			if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
				var c := img.get_pixel(x, y)
				acc += Vector3(c.r, c.g, c.b)
				n += 1
	acc /= maxf(1.0, float(n))
	return Color(acc.x, acc.y, acc.z)
