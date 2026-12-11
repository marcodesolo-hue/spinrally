extends Control
## Flat line icons (T009, ART_BIBLE 6 "Icons": simple flat line icons in `text` colour, 2 px
## stroke; no emoji, no clip-art). Drawn with _draw, so they stay crisp at any size.
##   icon: "trophy" | "lock" | "check" | "play" | "target" | "allround" | "attacker" |
##         "defender" | "star"
##   tone: "text" | "muted" | "gold" | "good" | "player" | "opponent" (UiPalette tokens)
## Style icons stand for the opponent's play style (tour opponents are names and icons only,
## never faces: AGENTS.md rule 11).
## Preload it: const LineIcon := preload("res://scripts/ui/line_icon.gd")

const UiPalette := preload("res://scripts/ui/ui_palette.gd")
const STROKE := 2.0

@export var icon := "check":
	set(v):
		icon = v
		queue_redraw()
@export var tone := "text":
	set(v):
		tone = v
		queue_redraw()


static func make(p_icon: String, size_px: int = 24, p_tone: String = "text") -> Control:
	var c = load("res://scripts/ui/line_icon.gd").new()
	c.icon = p_icon
	c.tone = p_tone
	c.custom_minimum_size = Vector2(size_px, size_px)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return c


func color() -> Color:
	match tone:
		"muted":
			return UiPalette.TEXT_MUTED
		"gold":
			return UiPalette.GOLD
		"good":
			return UiPalette.GOOD
		"player":
			return UiPalette.PLAYER
		"opponent":
			return UiPalette.OPPONENT
	return UiPalette.TEXT


func _draw() -> void:
	var s := minf(size.x, size.y)
	var o := (size - Vector2(s, s)) * 0.5
	var c := color()
	var w := STROKE * maxf(1.0, s / 32.0)
	var P := func(x: float, y: float) -> Vector2: return o + Vector2(x, y) * s
	match icon:
		"trophy":
			# Cup, handles, stem, base.
			draw_polyline(PackedVector2Array([P.call(0.28, 0.16), P.call(0.72, 0.16), P.call(0.70, 0.40),
					P.call(0.62, 0.52), P.call(0.5, 0.56), P.call(0.38, 0.52), P.call(0.30, 0.40), P.call(0.28, 0.16)]), c, w, true)
			draw_arc(P.call(0.24, 0.30), s * 0.08, PI * 0.5, PI * 1.5, 12, c, w, true)
			draw_arc(P.call(0.76, 0.30), s * 0.08, -PI * 0.5, PI * 0.5, 12, c, w, true)
			draw_line(P.call(0.5, 0.56), P.call(0.5, 0.74), c, w, true)
			draw_polyline(PackedVector2Array([P.call(0.34, 0.86), P.call(0.36, 0.76), P.call(0.64, 0.76),
					P.call(0.66, 0.86), P.call(0.34, 0.86)]), c, w, true)
		"lock":
			draw_rect(Rect2(P.call(0.26, 0.44), Vector2(0.48, 0.40) * s), c, false, w, true)
			draw_arc(P.call(0.5, 0.44), s * 0.15, PI, TAU, 16, c, w, true)
			draw_line(P.call(0.35, 0.44), P.call(0.35, 0.40), c, w, true)
			draw_line(P.call(0.65, 0.44), P.call(0.65, 0.40), c, w, true)
			draw_line(P.call(0.5, 0.58), P.call(0.5, 0.70), c, w, true)
		"check":
			draw_polyline(PackedVector2Array([P.call(0.2, 0.52), P.call(0.42, 0.72), P.call(0.80, 0.30)]), c, w * 1.2, true)
		"play":
			draw_polyline(PackedVector2Array([P.call(0.32, 0.2), P.call(0.78, 0.5), P.call(0.32, 0.8), P.call(0.32, 0.2)]), c, w, true)
		"target":
			draw_arc(P.call(0.5, 0.5), s * 0.36, 0, TAU, 32, c, w, true)
			draw_arc(P.call(0.5, 0.5), s * 0.2, 0, TAU, 24, c, w, true)
			draw_circle(P.call(0.5, 0.5), s * 0.05, c)
		"allround":
			# A ball with a swing arc round it.
			draw_arc(P.call(0.5, 0.5), s * 0.16, 0, TAU, 20, c, w, true)
			draw_arc(P.call(0.5, 0.5), s * 0.34, -PI * 0.85, PI * 0.35, 24, c, w, true)
			draw_arc(P.call(0.5, 0.5), s * 0.34, PI * 0.15, PI * 0.65, 12, c, w, true)
		"attacker":
			# A forward strike: lightning bolt.
			draw_polyline(PackedVector2Array([P.call(0.58, 0.12), P.call(0.30, 0.54), P.call(0.52, 0.54),
					P.call(0.42, 0.88), P.call(0.72, 0.42), P.call(0.50, 0.42), P.call(0.58, 0.12)]), c, w, true)
		"defender":
			# A shield.
			draw_polyline(PackedVector2Array([P.call(0.5, 0.12), P.call(0.80, 0.24), P.call(0.76, 0.56),
					P.call(0.5, 0.88), P.call(0.24, 0.56), P.call(0.20, 0.24), P.call(0.5, 0.12)]), c, w, true)
		"star":
			var pts := PackedVector2Array()
			for i in 11:
				var a := -PI * 0.5 + i * PI / 5.0
				var r := 0.40 if i % 2 == 0 else 0.17
				pts.append(P.call(0.5 + cos(a) * r, 0.53 + sin(a) * r))
			draw_polyline(pts, c, w, true)
