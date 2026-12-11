extends Control
## Base of every menu screen (T009). A screen is a full-rect Control (scenes/ui/<name>.tscn,
## root script extends this) that the app (scripts/ui/app.gd) shows one at a time:
##   app.goto(name, data)  builds it: setup(app, data) -> _build() -> appear -> focus
##   Esc / ui_cancel        back() (default: app.back())
## The theme comes from the app's UI root (res://ui/theme.tres), so screens never set colours or
## fonts. Keyboard: focus starts on `first_focus`; arrows / Tab move, Enter presses.
## Preload it: const MenuScreen := preload("res://scripts/ui/menu_screen.gd")

const UiKit := preload("res://scripts/ui/ui_kit.gd")
const UiPalette := preload("res://scripts/ui/ui_palette.gd")
const LineIcon := preload("res://scripts/ui/line_icon.gd")

var app: Node
var data := {}
## The control that gets keyboard focus when the screen opens.
var first_focus: Control
## The main panel (fades / slides in).
var main_panel: Control


func setup(p_app: Node, p_data: Dictionary) -> void:
	app = p_app
	data = p_data


func _ready() -> void:
	UiKit.full_rect(self)
	mouse_filter = Control.MOUSE_FILTER_STOP if blocks_input() else Control.MOUSE_FILTER_IGNORE
	if dims_game():
		# Modal over a frozen game (pause, results): dim the game with the `bg` token.
		var dim := ColorRect.new()
		dim.color = Color(UiPalette.BG, 0.55)
		dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
		UiKit.full_rect(dim)
		add_child(dim)
	_build()
	if main_panel:
		UiKit.appear.call_deferred(main_panel)
	if first_focus:
		first_focus.grab_focus.call_deferred()


## Override: build the screen's controls.
func _build() -> void:
	pass


## Override: false for overlays that let the game see the mouse (tutorial hints).
func blocks_input() -> bool:
	return true


## Override: true for modal screens over the game (a `bg` dim layer behind the panel).
func dims_game() -> bool:
	return false


## Override: what Esc does.
func back() -> void:
	if app:
		app.back()


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_cancel") or (event is InputEventKey and event.pressed \
			and not event.echo and event.keycode == KEY_ESCAPE):
		get_viewport().set_input_as_handled()
		back()


## A centred panel of the given minimum width (and optional height) with a VBox inside.
func centered_panel(width: float, height: float = 0.0) -> VBoxContainer:
	var center := CenterContainer.new()
	UiKit.full_rect(center)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var p := UiKit.panel(center)
	p.custom_minimum_size = Vector2(width, height)
	main_panel = p
	var v := UiKit.vbox(p, 2)
	return v


## Screen heading: a caption line over an Oswald heading.
func heading(parent: Node, caption: String, title: String) -> void:
	var h := UiKit.vbox(parent, 0)
	if caption != "":
		UiKit.label(h, caption.to_upper(), &"CaptionLabel")
	UiKit.label(h, title.to_upper(), &"TitleLabel")


## A row: muted label on the left (fixed width), control(s) on the right.
func row(parent: Node, text: String, label_w: float = 220.0) -> HBoxContainer:
	var r := UiKit.hbox(parent, 2)
	var l := UiKit.label(r, text.to_upper(), &"CaptionLabel")
	l.custom_minimum_size.x = label_w
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.size_flags_vertical = Control.SIZE_FILL
	return r


## Footer with key hints (Inter 14 muted).
func key_hint(parent: Node, text: String) -> Label:
	return UiKit.label(parent, text, &"MutedLabel")
