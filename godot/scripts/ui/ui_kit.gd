extends RefCounted
## Menu building blocks (T009). Every menu screen is assembled from these, so all screens share
## one look (ART_BIBLE.md section 6): only theme type variations from res://ui/theme.tres and
## tokens from UiPalette; no colour, font or size is chosen here or in the screens.
##   label(parent, text, variation)            Label with a theme variation
##   button(parent, text, on_press, primary)   secondary / PrimaryButton with hover + click
##                                             sounds (Sfx), pressed scale 0.97, focus ring
##   choices(parent, options, selected, cb)    a row of ChoiceButtons (one selected)
##   slider(parent, min, max, step, value, cb) themed HSlider
##   panel(parent, variation), vbox / hbox (8 px grid spacing), spacer
##   appear(control)                           150-250 ms ease-out fade + 16 px slide in
## Preload it: const UiKit := preload("res://scripts/ui/ui_kit.gd")

const UiPalette := preload("res://scripts/ui/ui_palette.gd")


static func _sfx() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null("Sfx") if tree else null


static func label(parent: Node, text: String, variation: StringName = &"BodyLabel") -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = variation
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if parent:
		parent.add_child(l)
	return l


## Body text that wraps at the parent's width.
static func paragraph(parent: Node, text: String, variation: StringName = &"BodyLabel") -> Label:
	var l := label(parent, text, variation)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 200
	return l


static func vbox(parent: Node, sep_units: int = 2) -> VBoxContainer:
	var b := VBoxContainer.new()
	b.add_theme_constant_override("separation", sep_units * UiPalette.GRID)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if parent:
		parent.add_child(b)
	return b


static func hbox(parent: Node, sep_units: int = 2) -> HBoxContainer:
	var b := HBoxContainer.new()
	b.add_theme_constant_override("separation", sep_units * UiPalette.GRID)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if parent:
		parent.add_child(b)
	return b


static func spacer(parent: Node, units: int = 1, expand: bool = false) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(units, units) * UiPalette.GRID
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if expand:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(c)
	return c


static func panel(parent: Node, variation: StringName = &"") -> PanelContainer:
	var p := PanelContainer.new()
	p.theme_type_variation = variation
	if parent:
		parent.add_child(p)
	return p


## A button with the UI sounds, the pressed scale and (optionally) a callback.
static func button(parent: Node, text: String, on_press: Callable = Callable(), primary: bool = false,
		variation: StringName = &"") -> Button:
	var b := Button.new()
	b.text = text
	if variation != &"":
		b.theme_type_variation = variation
	elif primary:
		b.theme_type_variation = &"PrimaryButton"
	b.focus_mode = Control.FOCUS_ALL
	wire(b)
	if on_press.is_valid():
		b.pressed.connect(on_press)
	if parent:
		parent.add_child(b)
	return b


## Hover / focus sound, click sound, pressed scale (ART_BIBLE 6: pressed scales to 0.97).
static func wire(b: BaseButton) -> void:
	b.mouse_entered.connect(func() -> void:
		var s := _sfx()
		if s and not b.disabled:
			s.ui_hover())
	b.focus_entered.connect(func() -> void:
		var s := _sfx()
		if s and not b.is_hovered():
			s.ui_hover())
	b.pressed.connect(func() -> void:
		var s := _sfx()
		if s:
			s.ui_click())
	b.button_down.connect(func() -> void:
		b.pivot_offset = b.size * 0.5
		b.scale = Vector2.ONE * UiPalette.PRESSED_SCALE)
	b.button_up.connect(func() -> void:
		b.scale = Vector2.ONE)


## A row of ChoiceButtons, one selected. options = [[id, text], ...]. cb.call(id) on change.
## Returns the HBoxContainer; its buttons carry their id in metadata "id".
static func choices(parent: Node, options: Array, selected, cb: Callable) -> HBoxContainer:
	var row := hbox(parent, 1)
	var group := ButtonGroup.new()
	for o in options:
		var b := Button.new()
		b.text = o[1]
		b.toggle_mode = true
		b.button_group = group
		b.theme_type_variation = &"ChoiceButton"
		b.set_meta("id", o[0])
		b.button_pressed = o[0] == selected
		b.focus_mode = Control.FOCUS_ALL
		wire(b)
		b.toggled.connect(func(on: bool) -> void:
			if on:
				cb.call(o[0]))
		row.add_child(b)
	return row


## Selects the option with this id in a choices() row (without calling its callback).
static func select_choice(row: HBoxContainer, id) -> void:
	for b in row.get_children():
		if b is Button:
			b.set_pressed_no_signal(b.get_meta("id") == id)


static func selected_choice(row: HBoxContainer):
	for b in row.get_children():
		if b is Button and b.button_pressed:
			return b.get_meta("id")
	return null


static func slider(parent: Node, lo: float, hi: float, step: float, value: float, cb: Callable) -> HSlider:
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.custom_minimum_size = Vector2(240, 24)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.focus_mode = Control.FOCUS_ALL
	s.value_changed.connect(cb)
	if parent:
		parent.add_child(s)
	return s


## Fade + 16 px slide in (ease-out, MOTION_SLOW).
static func appear(c: Control, delay: float = 0.0) -> void:
	c.modulate.a = 0.0
	var tw := c.create_tween().set_parallel(true)
	tw.tween_property(c, "modulate:a", 1.0, UiPalette.MOTION_SLOW).set_ease(Tween.EASE_OUT).set_delay(delay)
	var p := c.position
	c.position = p + Vector2(0, 2 * UiPalette.GRID)
	tw.tween_property(c, "position", p, UiPalette.MOTION_SLOW).set_ease(Tween.EASE_OUT) \
			.set_trans(Tween.TRANS_CUBIC).set_delay(delay)


## A Control anchored to fill its parent.
static func full_rect(c: Control) -> void:
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## Venue display name and tagline (res://venues/<id>.tres).
static func venue_name(id: String) -> String:
	var d = load("res://venues/%s.tres" % id) if ResourceLoader.exists("res://venues/%s.tres" % id) else null
	return d.display_name if d else id.capitalize()


## Thumbnail of a venue's play view (tools/make_venue_thumbs.sh), or null.
static func venue_thumb(id: String) -> Texture2D:
	var p := "res://assets/ui/venue_thumbs/%s.png" % id
	if ResourceLoader.exists(p):
		return load(p)
	if FileAccess.file_exists(p):
		var img := Image.load_from_file(ProjectSettings.globalize_path(p))
		if img:
			return ImageTexture.create_from_image(img)
	return null
