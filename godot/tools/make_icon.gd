extends SceneTree
## SpinRally app icon (T010): a coral bat and a cyan ball with a short cyan streak on a navy
## rounded square (ART_BIBLE section 6 palette, UiPalette constants). Drawn with signed-distance
## shapes, 4x4 supersampled, into res://assets/ui/icon.png (1024 x 1024, RGBA, transparent
## outside the rounded square, as macOS icons are).
##   Godot --headless --path godot -s res://tools/make_icon.gd
## Excluded from the export (export_presets.cfg exclude_filter "tools/*").

const UiPalette := preload("res://scripts/ui/ui_palette.gd")
const N := 1024
const SS := 4
const OUT := "res://assets/ui/icon.png"


func _initialize() -> void:
	var t0 := Time.get_ticks_msec()
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	var inv := 1.0 / float(SS * SS)
	for y in N:
		for x in N:
			var acc := Color(0, 0, 0, 0)
			for sy in SS:
				for sx in SS:
					var p := Vector2(x + (sx + 0.5) / SS, y + (sy + 0.5) / SS)
					var c := _shade(p)
					acc.r += c.r * c.a
					acc.g += c.g * c.a
					acc.b += c.b * c.a
					acc.a += c.a
			if acc.a > 0.0:
				img.set_pixel(x, y, Color(acc.r / acc.a, acc.g / acc.a, acc.b / acc.a, acc.a * inv))
	var err := img.save_png(ProjectSettings.globalize_path(OUT))
	print("icon -> %s: %s (%d ms)" % [OUT, "OK" if err == OK else "error %d" % err, Time.get_ticks_msec() - t0])
	quit(0 if err == OK else 1)


static func _rounded_box(p: Vector2, c: Vector2, half: Vector2, r: float) -> float:
	var q := (p - c).abs() - half + Vector2(r, r)
	return Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0) - r


static func _segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var pa := p - a
	var ba := b - a
	var h := clampf(pa.dot(ba) / ba.dot(ba), 0.0, 1.0)
	return (pa - ba * h).length()


## Colour of one sample (alpha 0 = outside the icon). Layers painted back to front.
static func _shade(p: Vector2) -> Color:
	# Background: navy rounded square (macOS grid: 824 px body, 100 px margin, radius 185).
	var d_bg := _rounded_box(p, Vector2(512, 512), Vector2(412, 412), 185.0)
	if d_bg > 0.0:
		return Color(0, 0, 0, 0)
	var k := clampf((p - Vector2(430, 380)).length() / 620.0, 0.0, 1.0)
	var col: Color = UiPalette.BG_RAISED.lerp(UiPalette.BG, k)
	# Inner 2 px-equivalent line just inside the edge (ART_BIBLE `line`).
	if d_bg > -10.0:
		col = col.lerp(Color(1, 1, 1), 0.10)
	# Ball streak: a curved, tapering cyan arc behind the ball (it came in from the lower left
	# and curls: spin). Arc of a circle centred below the ball.
	var ball := Vector2(712, 318)
	var arc_c := Vector2(470, 960)
	var arc_r := (ball - arc_c).length()
	var ang := (p - arc_c).angle()
	var a_ball := (ball - arc_c).angle()
	var a_from := a_ball - 0.78
	var t := (ang - a_from) / (a_ball - a_from)
	if t > 0.0 and t < 1.0:
		var w := lerpf(4.0, 40.0, t * t)
		if absf((p - arc_c).length() - arc_r) < w:
			col = col.lerp(UiPalette.OPPONENT, 0.12 + 0.55 * t * t)
	# Bat: tilted, slightly oval blade (rubber coral, thin dark wood edge), flared neck and a
	# short thick handle pointing down-right.
	var blade := Vector2(420, 560)
	var rot := deg_to_rad(-45.0)
	var q := (p - blade).rotated(-rot)
	var e := Vector2(q.x / 218.0, q.y / 238.0).length() # 1 at the blade edge (taller than wide)
	var dir := Vector2(0, 1).rotated(rot) # blade -> handle
	var neck_a := blade + dir * 210.0
	var hand_b := blade + dir * 370.0
	var dh := _segment(p, neck_a, hand_b)
	var along_h := clampf((p - neck_a).dot(dir) / 180.0, 0.0, 1.0)
	var hw := lerpf(64.0, 42.0, minf(1.0, along_h * 2.5))
	var wood: Color = UiPalette.PLAYER.darkened(0.62)
	if dh < hw:
		col = wood
		if dh < hw - 14.0:
			col = UiPalette.PLAYER.darkened(0.38)
	if e < 1.0:
		col = wood
		if e < 0.94:
			col = UiPalette.PLAYER
			var hl := clampf(1.0 - (p - (blade + Vector2(-70, -80))).length() / 250.0, 0.0, 1.0)
			col = col.lerp(Color(1, 1, 1), 0.2 * hl * hl)
	# Ball: cyan with a white highlight and a thin dark outline so it reads on the streak.
	var dball := (p - ball).length()
	if dball < 90.0:
		col = UiPalette.BG
		if dball < 82.0:
			col = UiPalette.OPPONENT
			var bh := clampf(1.0 - (p - (ball + Vector2(-28, -30))).length() / 58.0, 0.0, 1.0)
			col = col.lerp(Color(1, 1, 1), 0.85 * bh * bh)
	return Color(col.r, col.g, col.b, 1.0)
