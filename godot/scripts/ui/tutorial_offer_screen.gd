extends "res://scripts/ui/menu_screen.gd"
## First-launch tutorial offer (T009): take the five-step tutorial (after calibrating the
## swing), or skip it; either way the swing calibration comes next, then the title. The
## tutorial can be replayed from Practice.

var yes_button: Button
var no_button: Button


func _build() -> void:
	var v := centered_panel(760)
	var logo := UiKit.hbox(v, 0)
	UiKit.label(logo, "SPIN", &"LogoPlayer")
	UiKit.label(logo, "RALLY", &"LogoOpponent")
	heading(v, "Welcome", "First time at the table?")
	UiKit.paragraph(v, "A one-minute tutorial shows you how to move the bat, block, swipe through the ball, add topspin and backspin, and serve. You can replay it any time from Practice.", &"BodyLabel").custom_minimum_size.x = 680
	var foot := UiKit.hbox(v, 2)
	no_button = UiKit.button(foot, "SKIP TUTORIAL", func() -> void: app.tutorial_offer_chosen(false))
	UiKit.spacer(foot, 1, true)
	yes_button = UiKit.button(foot, "TAKE THE TUTORIAL", func() -> void: app.tutorial_offer_chosen(true), true)
	first_focus = yes_button


func back() -> void:
	app.tutorial_offer_chosen(false)
