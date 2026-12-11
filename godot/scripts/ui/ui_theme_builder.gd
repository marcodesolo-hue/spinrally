extends SceneTree
## Builds the shared UI theme (ART_BIBLE.md section 6) from UiPalette and saves it to
## res://ui/theme.tres. Re-run after changing a token:
##   Godot --headless --path godot -s res://scripts/ui/ui_theme_builder.gd
## T010: the small captions moved from the 14 px step to 18 px: Oswald capitals at 14 px are
## only 11 px tall on screen (measured in docs/inspection/T009/quick_match.png), below the
## ART_BIBLE section 6 14 px minimum; at 18 px they are 14 px tall.
## Type variations (set a Control's theme_type_variation to use one):
##   Label:          HeadingLabel (Oswald 32), TitleLabel (Oswald 48), CaptionLabel (Oswald 18
##                   muted), BodyLabel (Inter 18), MutedLabel (Inter 18 muted), HintLabel
##                   (Inter 18 on a pill), TagLabel (Oswald 18 navy, for gold pills),
##                   ScoreNamePlayer / ScoreNameOpponent (Oswald 24 on the side's fill),
##                   ScoreNumberPlayer / ScoreNumberOpponent (Oswald 48 on the side's fill),
##                   StatNumber (Oswald 48), CalloutLabel (Oswald 72 with a navy outline),
##                   CalloutSub (Oswald 24 muted with a navy outline)
##   PanelContainer: (default) bg panel 90 %, radius 14, 2 px line, soft shadow;
##                   ScoreBarPanel (the same, tighter margins), PlayerBlock / OpponentBlock
##                   (side fills; radius 10 inside the radius-14 bar), GoldPill, HintPill,
##                   CardPanel (bg_raised, radius 10)
##   Panel:          ServeDot (gold circle), PipPlayer / PipOpponent (won game), PipEmpty
##   Button:         (default) secondary: bg_raised + line, radius 10, Oswald 24;
##                   PrimaryButton: player fill, white Oswald. Hover +8 %, focus 3 px cyan ring.
## T009 (menus) adds:
##   Label:          LogoPlayer / LogoOpponent (Oswald 72, coral / cyan: the two halves of the
##                   SPINRALLY wordmark), DisplayLabel (Oswald 72), SubheadingLabel (Oswald 24),
##                   StatPlayer / StatOpponent (Oswald 32 in the side colours), GoldHeading
##                   (Oswald 32 gold: records, trophies), GoodCaption (Oswald 18 `good`),
##                   VsNamePlayer / VsNameOpponent (Oswald 48 on the side's fill),
##                   BannerWin / BannerLose (Oswald 72 gold / cyan: the results banner)
##   Button:         ChoiceButton (toggle; selected = `opponent` fill, navy text),
##                   CardButton (toggle card; selected = 3 px `opponent` outline),
##                   SmallButton (secondary, Oswald 18)
##   PanelContainer: CardPanel unchanged; SelectedCardPanel (3 px `opponent` outline),
##                   GoodPill / MutedPill (tags)
##   HSlider:        bg_raised track with a line outline, `opponent` fill, `text` grabber
## Preload for build() only: const UiThemeBuilder := preload("res://scripts/ui/ui_theme_builder.gd")

const UiPalette := preload("res://scripts/ui/ui_palette.gd")
const OUT := "res://ui/theme.tres"


func _initialize() -> void:
	var t := build()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://ui"))
	var err := ResourceSaver.save(t, OUT)
	print("theme -> %s: %s" % [OUT, error_string(err)])
	quit(0 if err == OK else 1)


static func _font(path: String) -> Font:
	var f = load(path)
	if f is Font:
		return f
	push_error("font not imported: " + path)
	return null


static func box(fill: Color, radius: int, outline: Color = Color(0, 0, 0, 0), outline_w: int = 0,
		shadow: bool = false, margins: Vector4 = Vector4(16, 8, 16, 8)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 12
	sb.anti_aliasing = true
	if outline_w > 0:
		sb.set_border_width_all(outline_w)
		sb.border_color = outline
	if shadow:
		sb.shadow_color = UiPalette.SHADOW_COLOR
		sb.shadow_size = UiPalette.SHADOW_SIZE
		sb.shadow_offset = UiPalette.SHADOW_OFFSET
	sb.content_margin_left = margins.x
	sb.content_margin_top = margins.y
	sb.content_margin_right = margins.z
	sb.content_margin_bottom = margins.w
	return sb


static func _label(t: Theme, name: String, font: Font, size: int, color: Color,
		outline_size: int = 0, outline_color: Color = UiPalette.BG) -> void:
	t.add_type(name)
	t.set_type_variation(name, "Label")
	t.set_font("font", name, font)
	t.set_font_size("font_size", name, size)
	t.set_color("font_color", name, color)
	if outline_size > 0:
		t.set_constant("outline_size", name, outline_size)
		t.set_color("font_outline_color", name, outline_color)
		t.set_color("font_shadow_color", name, UiPalette.SHADOW_COLOR)
		t.set_constant("shadow_offset_x", name, 0)
		t.set_constant("shadow_offset_y", name, 4)


static func _panel_var(t: Theme, name: String, base: String, sb: StyleBox) -> void:
	t.add_type(name)
	t.set_type_variation(name, base)
	t.set_stylebox("panel", name, sb)


static func build() -> Theme:
	var P := UiPalette
	var oswald := _font(P.FONT_HEADING)
	var inter := _font(P.FONT_BODY)
	var t := Theme.new()
	t.default_font = inter
	t.default_font_size = P.SIZE_S
	# Labels.
	t.set_color("font_color", "Label", P.TEXT)
	t.set_font("font", "Label", inter)
	t.set_font_size("font_size", "Label", P.SIZE_S)
	_label(t, "HeadingLabel", oswald, P.SIZE_L, P.TEXT)
	_label(t, "TitleLabel", oswald, P.SIZE_XL, P.TEXT)
	_label(t, "CaptionLabel", oswald, P.SIZE_S, P.TEXT_MUTED)
	_label(t, "BodyLabel", inter, P.SIZE_S, P.TEXT)
	_label(t, "MutedLabel", inter, P.SIZE_S, P.TEXT_MUTED)
	_label(t, "HintLabel", inter, P.SIZE_S, P.TEXT)
	_label(t, "TagLabel", oswald, P.SIZE_S, P.ON_LIGHT)
	_label(t, "ScoreNamePlayer", oswald, P.SIZE_M, P.ON_PLAYER)
	_label(t, "ScoreNameOpponent", oswald, P.SIZE_M, P.ON_LIGHT)
	_label(t, "ScoreNumberPlayer", oswald, P.SIZE_XL, P.ON_PLAYER)
	_label(t, "ScoreNumberOpponent", oswald, P.SIZE_XL, P.ON_LIGHT)
	_label(t, "StatNumber", oswald, P.SIZE_XL, P.TEXT)
	_label(t, "CalloutLabel", oswald, P.SIZE_XXL, P.TEXT, 12)
	_label(t, "CalloutSub", oswald, P.SIZE_M, P.TEXT, 8)
	# Panels.
	t.set_stylebox("panel", "PanelContainer", box(P.BG_PANEL, P.RADIUS_PANEL, P.LINE, P.OUTLINE, true, Vector4(16, 16, 16, 16)))
	t.set_stylebox("panel", "Panel", box(P.BG_PANEL, P.RADIUS_PANEL, P.LINE, P.OUTLINE, true))
	_panel_var(t, "ScoreBarPanel", "PanelContainer", box(P.BG_PANEL, P.RADIUS_PANEL, P.LINE, P.OUTLINE, true, Vector4(8, 8, 8, 4)))
	_panel_var(t, "PlayerBlock", "PanelContainer", box(P.PLAYER, P.RADIUS_BUTTON, Color(1, 1, 1, 0.22), P.OUTLINE, false, Vector4(16, 0, 16, 0)))
	_panel_var(t, "OpponentBlock", "PanelContainer", box(P.OPPONENT, P.RADIUS_BUTTON, Color(1, 1, 1, 0.3), P.OUTLINE, false, Vector4(16, 0, 16, 0)))
	_panel_var(t, "GoldPill", "PanelContainer", box(P.GOLD, P.RADIUS_PILL, Color(0, 0, 0, 0), 0, true, Vector4(16, 4, 16, 4)))
	_panel_var(t, "HintPill", "PanelContainer", box(P.BG_PANEL, P.RADIUS_PILL, P.LINE, P.OUTLINE, true, Vector4(24, 6, 24, 6)))
	_panel_var(t, "CardPanel", "PanelContainer", box(P.BG_RAISED, P.RADIUS_BUTTON, P.LINE, P.OUTLINE, false, Vector4(16, 8, 16, 8)))
	_panel_var(t, "ServeDot", "Panel", box(P.GOLD, P.RADIUS_PILL))
	_panel_var(t, "PipPlayer", "Panel", box(P.PLAYER, P.RADIUS_PILL, P.TEXT, P.OUTLINE))
	_panel_var(t, "PipOpponent", "Panel", box(P.OPPONENT, P.RADIUS_PILL, P.TEXT, P.OUTLINE))
	_panel_var(t, "PipEmpty", "Panel", box(Color(0, 0, 0, 0), P.RADIUS_PILL, P.TEXT_MUTED, P.OUTLINE))
	# Buttons: secondary by default, PrimaryButton variation.
	_buttons(t, "Button", P.BG_RAISED, P.TEXT, true, oswald)
	t.add_type("PrimaryButton")
	t.set_type_variation("PrimaryButton", "Button")
	_buttons(t, "PrimaryButton", P.PLAYER, P.ON_PLAYER, false, oswald)
	_t009(t, oswald)
	return t


## T009 menu variations (see the header).
static func _t009(t: Theme, oswald: Font) -> void:
	var P := UiPalette
	_label(t, "LogoPlayer", oswald, P.SIZE_XXL, P.PLAYER)
	_label(t, "LogoOpponent", oswald, P.SIZE_XXL, P.OPPONENT)
	_label(t, "DisplayLabel", oswald, P.SIZE_XXL, P.TEXT)
	_label(t, "SubheadingLabel", oswald, P.SIZE_M, P.TEXT)
	_label(t, "StatPlayer", oswald, P.SIZE_L, P.PLAYER)
	_label(t, "StatOpponent", oswald, P.SIZE_L, P.OPPONENT)
	_label(t, "GoldHeading", oswald, P.SIZE_L, P.GOLD)
	_label(t, "GoodCaption", oswald, P.SIZE_S, P.GOOD)
	_label(t, "VsNamePlayer", oswald, P.SIZE_XL, P.ON_PLAYER)
	_label(t, "BannerWin", oswald, P.SIZE_XXL, P.GOLD)
	_label(t, "BannerLose", oswald, P.SIZE_XXL, P.OPPONENT)
	_label(t, "VsNameOpponent", oswald, P.SIZE_XL, P.ON_LIGHT)
	_panel_var(t, "SelectedCardPanel", "PanelContainer", box(P.BG_RAISED, P.RADIUS_BUTTON, P.OPPONENT, P.FOCUS_RING, false, Vector4(16, 8, 16, 8)))
	_panel_var(t, "GoodPill", "PanelContainer", box(P.GOOD, P.RADIUS_PILL, Color(0, 0, 0, 0), 0, false, Vector4(12, 2, 12, 2)))
	_panel_var(t, "MutedPill", "PanelContainer", box(P.BG_RAISED, P.RADIUS_PILL, P.LINE, P.OUTLINE, false, Vector4(12, 2, 12, 2)))
	# ChoiceButton: a toggle in a row of options; the selected one is filled `opponent`.
	t.add_type("ChoiceButton")
	t.set_type_variation("ChoiceButton", "Button")
	_buttons(t, "ChoiceButton", P.BG_RAISED, P.TEXT, true, oswald)
	var m := Vector4(16, 6, 16, 6)
	for st in ["normal", "hover", "pressed", "disabled"]:
		var sb: StyleBoxFlat = t.get_stylebox(st, "ChoiceButton").duplicate()
		_margins(sb, m)
		sb.shadow_size = 0
		t.set_stylebox(st, "ChoiceButton", sb)
	t.set_stylebox("pressed", "ChoiceButton", box(P.OPPONENT, P.RADIUS_BUTTON, P.LINE, P.OUTLINE, false, m))
	t.set_stylebox("hover_pressed", "ChoiceButton", box(P.hover(P.OPPONENT), P.RADIUS_BUTTON, P.LINE, P.OUTLINE, false, m))
	t.set_font_size("font_size", "ChoiceButton", P.SIZE_S)
	t.set_color("font_pressed_color", "ChoiceButton", P.ON_LIGHT)
	t.set_color("font_hover_pressed_color", "ChoiceButton", P.ON_LIGHT)
	# CardButton: a selectable card (venue, cup); selected = 3 px `opponent` outline.
	t.add_type("CardButton")
	t.set_type_variation("CardButton", "Button")
	_buttons(t, "CardButton", P.BG_RAISED, P.TEXT, true, oswald)
	var cm := Vector4(8, 8, 8, 8)
	for st in ["normal", "hover", "disabled"]:
		var sb2: StyleBoxFlat = t.get_stylebox(st, "CardButton").duplicate()
		_margins(sb2, cm)
		t.set_stylebox(st, "CardButton", sb2)
	t.set_stylebox("pressed", "CardButton", box(P.BG_RAISED, P.RADIUS_BUTTON, P.OPPONENT, P.FOCUS_RING, true, cm))
	t.set_stylebox("hover_pressed", "CardButton", box(P.hover(P.BG_RAISED), P.RADIUS_BUTTON, P.OPPONENT, P.FOCUS_RING, true, cm))
	t.set_font_size("font_size", "CardButton", P.SIZE_S)
	# SmallButton: a secondary button in Oswald 18.
	t.add_type("SmallButton")
	t.set_type_variation("SmallButton", "Button")
	_buttons(t, "SmallButton", P.BG_RAISED, P.TEXT, true, oswald)
	t.set_font_size("font_size", "SmallButton", P.SIZE_S)
	# HSlider.
	var track := box(P.BG_RAISED, P.RADIUS_PILL, P.LINE, P.OUTLINE, false, Vector4(0, 4, 0, 4))
	var fill := box(P.OPPONENT, P.RADIUS_PILL, Color(0, 0, 0, 0), 0, false, Vector4(0, 4, 0, 4))
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", box(P.hover(P.OPPONENT), P.RADIUS_PILL, Color(0, 0, 0, 0), 0, false, Vector4(0, 4, 0, 4)))
	var ring := box(Color(0, 0, 0, 0), P.RADIUS_PILL, P.OPPONENT, P.FOCUS_RING, false, Vector4(0, 0, 0, 0))
	ring.draw_center = false
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		ring.set_expand_margin(side, 4)
	t.set_stylebox("focus", "HSlider", ring)
	t.set_icon("grabber", "HSlider", _dot(22, P.TEXT))
	t.set_icon("grabber_highlight", "HSlider", _dot(22, P.hover(P.TEXT)))
	t.set_icon("grabber_disabled", "HSlider", _dot(22, P.TEXT_MUTED))
	t.set_constant("center_grabber", "HSlider", 1)


static func _margins(sb: StyleBoxFlat, m: Vector4) -> void:
	sb.content_margin_left = m.x
	sb.content_margin_top = m.y
	sb.content_margin_right = m.z
	sb.content_margin_bottom = m.w


## A filled anti-aliased disc icon (slider grabber).
static func _dot(size: int, c: Color) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var r := size * 0.5
	for y in size:
		for x in size:
			var d := Vector2(x + 0.5 - r, y + 0.5 - r).length()
			var a := clampf(r - 1.0 - d + 0.5, 0.0, 1.0)
			img.set_pixel(x, y, Color(c, a))
	return ImageTexture.create_from_image(img)


static func _buttons(t: Theme, type: String, fill: Color, text: Color, outlined: bool, font: Font) -> void:
	var P := UiPalette
	var ow := P.OUTLINE if outlined else 0
	var m := Vector4(24, 8, 24, 8)
	t.set_stylebox("normal", type, box(fill, P.RADIUS_BUTTON, P.LINE, ow, true, m))
	t.set_stylebox("hover", type, box(P.hover(fill), P.RADIUS_BUTTON, P.LINE, ow, true, m))
	t.set_stylebox("pressed", type, box(fill.darkened(0.06), P.RADIUS_BUTTON, P.LINE, ow, false, m))
	t.set_stylebox("disabled", type, box(Color(fill, 0.45), P.RADIUS_BUTTON, P.LINE, ow, false, m))
	var focus := box(Color(0, 0, 0, 0), P.RADIUS_BUTTON + 2, P.OPPONENT, P.FOCUS_RING, false, m)
	focus.draw_center = false
	focus.expand_margin_left = 2
	focus.expand_margin_right = 2
	focus.expand_margin_top = 2
	focus.expand_margin_bottom = 2
	t.set_stylebox("focus", type, focus)
	t.set_font("font", type, font)
	t.set_font_size("font_size", type, P.SIZE_M)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		t.set_color(c, type, text)
	t.set_color("font_disabled_color", type, Color(text, 0.5))
