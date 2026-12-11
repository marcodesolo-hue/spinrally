extends RefCounted
## SpinRally UI tokens (ART_BIBLE.md section 6, "UI style guide"). The only UI colours, fonts,
## sizes, radii, outlines, shadows and motion timings allowed in HUD, menus and popups. The
## shared theme res://ui/theme.tres is generated from these by ui_theme_builder.gd; scenes use
## the theme (and its type variations) and never hard-code colours or fonts. Scripts that need
## a token at run time (e.g. a callout colour) read it from here.
## Preload it: const UiPalette := preload("res://scripts/ui/ui_palette.gd")

# ---------------------------------------------------------------- palette (ART_BIBLE 6)
const BG := Color("0e1430") ## panel fill
const BG_PANEL := Color(0.0549, 0.0784, 0.1882, 0.9) ## bg at 90 % opacity over the game
const BG_RAISED := Color("1a2350") ## buttons, cards, list rows
const LINE := Color(1.0, 1.0, 1.0, 0.14) ## 2 px outlines, dividers
const TEXT := Color("f5f7ff") ## main text
const TEXT_MUTED := Color("a7b0d6") ## labels, secondary text
const PLAYER := Color("ff4d5e") ## coral: the player's side, primary buttons
const OPPONENT := Color("2ec8ff") ## cyan: the opponent's side, focus rings, selection
const GOLD := Color("ffc83d") ## trophies, "Perfect", match/game point, records
const GOOD := Color("3ddc84") ## success, unlocked, "In"
## White Oswald text on `player` fills (primary buttons).
const ON_PLAYER := Color(1, 1, 1)
## Text on light fills (opponent cyan, gold pills, good): the `bg` navy.
const ON_LIGHT := BG

# ---------------------------------------------------------------- type (ART_BIBLE 6)
const FONT_HEADING := "res://assets/fonts/Oswald-Bold.ttf" ## headings, scores, numbers, buttons
const FONT_BODY := "res://assets/fonts/Inter-Regular.ttf" ## body, settings, descriptions
const FONT_BODY_STRONG := "res://assets/fonts/Inter-SemiBold.ttf" ## emphasis inside body text
## Size scale at 1440x900 (px).
const SIZE_XS := 14
const SIZE_S := 18
const SIZE_M := 24
const SIZE_L := 32
const SIZE_XL := 48
const SIZE_XXL := 72
const SIZES := [14, 18, 24, 32, 48, 72]

# ---------------------------------------------------------------- shapes (ART_BIBLE 6)
const RADIUS_PANEL := 14
const RADIUS_BUTTON := 10
const RADIUS_PILL := 999 ## fully rounded tags
const OUTLINE := 2
const FOCUS_RING := 3
const SHADOW_OFFSET := Vector2(0, 6)
const SHADOW_SIZE := 18
const SHADOW_COLOR := Color(0, 0, 0, 0.4)
const GRID := 8 ## spacing unit (px)

# ---------------------------------------------------------------- buttons and motion
const HOVER_LIGHTEN := 0.08
const PRESSED_SCALE := 0.97
const MOTION_FAST := 0.15 ## s, ease-out slides/fades: 150-250 ms
const MOTION_SLOW := 0.25
const POP_SCALE := 1.15 ## score numbers pop 1.0 -> 1.15 -> 1.0


## Hover colour for a fill (lightens by HOVER_LIGHTEN).
static func hover(c: Color) -> Color:
	return c.lightened(HOVER_LIGHTEN)


## Colour of a side: 0 = player (coral), 1 = opponent (cyan).
static func side_color(side: int) -> Color:
	return PLAYER if side == 0 else OPPONENT


## Readable text colour on a side's fill.
static func on_side(side: int) -> Color:
	return ON_PLAYER if side == 0 else ON_LIGHT
