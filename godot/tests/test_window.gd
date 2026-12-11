extends RefCounted
## Test-window helper (copied from SnowGame for SpinRally T001). Preload it; do not rely on class_name.
##   const TestWindow := preload("res://tests/test_window.gd")
##   TestWindow.prepare(self)                      # first line of _ready()
##   var img := TestWindow.capture(get_viewport())  # instead of awaiting frame_post_draw
##   await TestWindow.settle(self)                  # before injecting key presses (see below)
## Pass `-- --show` to keep the window visible for manual inspection.


## Minimizes the test window so it stays off the user's screen, unless `--show` is given.
static func prepare(_node: Node) -> void:
	if _skip():
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MINIMIZED)


## Waits until the minimize has settled. macOS may send the window a focus-out up to ~0.6 s
## after minimizing, and Godot then releases every pressed key, which would cancel a key press
## injected with Input.parse_input_event (seen in T014 as a 2-in-8 T012a flake). No-op with --show.
static func settle(node: Node, seconds: float = 1.0) -> void:
	if _skip():
		return
	await node.get_tree().create_timer(seconds, true, false, true).timeout


static func _skip() -> bool:
	return "--show" in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless"


## Renders a frame now (a minimized or occluded window does not draw on its own) and returns it.
static func capture(viewport: Viewport) -> Image:
	RenderingServer.force_draw()
	return viewport.get_texture().get_image()
