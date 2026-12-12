# SpinRally — art bible

## 1. Mood
Bright arcade sport under stage lights. Saturated, clean, readable, never realistic-gritty. The lit court is the brightest thing on screen; the surroundings fall off into darker tones so the ball always reads.

## 2. Venues (our own, not city/flag courts)
Each venue has a name, a two-colour palette and a theme object set. Venue name appears on barrier banners and the table apron, not as a giant floor logo.
| Venue | Palette | Theme |
|---|---|---|
| **Neon Rooftop** | magenta #ff2e88 / cyan #2ee6ff, night sky | rooftop at night, skyline silhouettes, string lights |
| **Sunset Boardwalk** | coral #ff7a45 / teal #1fb5a8 | pier deck, sunset gradient sky, palm silhouettes |
| **Snow Lodge** | ice blue #7cc8ff / warm amber #ffb648 | timber hall, snowy windows, warm lamps |
| **Grand Dome** | royal violet #6a3cff / gold #ffcf3f | championship arena, tiered dark stands, spotlights |
| **Arcade Hall** | lime #b6ff3c / purple #8a2be2 | retro hall, cabinet glow, checker floor edge |

## 3. Court and table
- Floor: glossy, one saturated venue colour with a subtle pattern; court rectangle lighter than surroundings.
- Table (user decision 2026-12-12, T015): top in a deep venue-matched colour (never default blue in every venue), crisp white lines 2 cm. The edge reads as a solid slab: white line on top, thin venue-colour trim, then a thick dark edge (the top's colour, darkened). Open base: four separate white square legs on black feet with venue-colour brackets, and a venue-colour frame set back under the top; the end panels carry the venue name in big dark letters filling the panel. Nothing else underneath: the floor shows through.
- Net (T015): light blue-grey see-through mesh (the table shows through it), thick off-white top tape with a darker hem, chunky dark posts with angled venue-colour clamp brackets.

## 4. Ball and bat
- Ball: white (or orange option), slight emissive so it never disappears; thin trail at speed.
- Bat: big in the foreground, red and black rubbers, wood handle with a stripe. Swing trail = bright ribbon in the player's colour.

## 5. Characters
**User decision (2026-12-10): no characters anywhere. Both sides are floating bats only: no body, arm, hand or avatar.** The opponent is shown only by its bat, which moves and swings on its own.

## 6. UI style guide (all HUD, menus, popups — no exceptions)
One look everywhere. Venues recolour the 3D world only; **UI colours never change with the venue**. All UI uses the shared Godot theme `godot/ui/theme.tres` and the colour constants in `godot/scripts/ui/ui_palette.gd`; no hard-coded colours or fonts in individual scenes.

**Palette (the only UI colours allowed)**
| Token | Hex | Use |
|---|---|---|
| `bg` | #0E1430 | panel fill (at 90 % opacity over the game) |
| `bg_raised` | #1A2350 | buttons, cards, list rows |
| `line` | #FFFFFF @ 14 % | 2 px outlines, dividers |
| `text` | #F5F7FF | main text |
| `text_muted` | #A7B0D6 | labels, secondary text |
| `player` | #FF4D5E (coral) | the player's side: score block, bat ribbon, primary buttons |
| `opponent` | #2EC8FF (cyan) | the opponent's side, focus rings, selection |
| `gold` | #FFC83D | trophies, "Perfect", match/game point, records |
| `good` | #3DDC84 | success, unlocked, "In" |

**Type**: Oswald Bold (headings, scores, numbers, buttons, all caps for headings) + Inter (body, settings, descriptions). Only these two fonts; sizes from the scale 14 / 18 / 24 / 32 / 48 / 72 px at 1440×900.
**Shapes**: panels radius 14 px, buttons 10 px, tags fully rounded (pill); 2 px `line` outline; soft drop shadow (0, 6 px, 18 px, black 40 %). 8 px spacing grid.
**Buttons**: primary = `player` fill with white Oswald text; secondary = `bg_raised` fill with `line` outline; hover lightens 8 %; focus = 3 px `opponent` ring; pressed scales to 0.97.
**Motion**: 150–250 ms ease-out slides/fades; score numbers pop (scale 1.0 → 1.15 → 1.0); nothing bounces or spins for decoration.
**Icons**: simple flat line icons in `text` colour, 2 px stroke; no emoji, no clip-art.

**Score bar**: top-centre, two rounded blocks (`player` | `opponent`), names in Oswald, big point numbers, `gold` serve dot, games as pips under the bar, a pill tag for GAME POINT / MATCH POINT / DEUCE in `gold`.

**Rule for every task that adds UI**: screenshot it next to an existing UI screen and confirm the same palette, fonts and shapes before reporting.

## 7. Readability rules
1. Ball contrast vs table and background ≥ 3:1 in every venue.
2. The opponent's bat and the ball are never lost against crowd/background (darker stands).
3. Effects never cover the ball's path.
