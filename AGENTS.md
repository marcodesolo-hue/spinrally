# AGENTS.md — SpinRally

Adapted from SnowGame's workflow. Every agent reads this first.

## Roles
- **Lead** (the interactive Claude session the user started): plans, writes briefs in `docs/briefs/`, launches one fresh `game-developer` agent per task, reviews evidence, accepts or rejects, commits accepted work.
- **Developer** (`game-developer`, Opus): implements exactly one brief, touches only the files it lists, tests, returns the six-part report. Never commits.

## Rules
1. One task, one agent, one brief. Rejections become narrow correction tasks `T###a`.
2. Every task ends with tests the agent runs itself, with real output pasted. "It works" is not evidence.
3. Headless logic tests: `/Applications/Godot.app/Contents/MacOS/Godot --headless --path godot -s res://tests/run_all.gd` must exit 0.
4. Windowed tests that need screenshots call `TestWindow.prepare(self)` first (minimizes the window, off the user's screen) and capture with `TestWindow.capture(get_viewport())`. Screenshots go to `docs/inspection/T###/`.
5. Visual work is judged against `ART_BIBLE.md` and, for framing only, `references/`. Agents look at their own screenshots and iterate at least 3 times before reporting.
6. Blender: headless only (`/Applications/Blender.app/Contents/MacOS/Blender --background --python ...`), on files under `assets/blender/`. Never touch the user's open Blender window, nor SnowGame/other projects' files.
7. Tripo: no paid calls (none approved).
8. External assets: CC0 only (Poly Haven, ambientCG, Kenney); fonts may be SIL OFL (licence file shipped next to the font). Record source URL and licence in `assets/CREDITS.md`.
9. Do not edit `project.godot` with the Godot editor open; do not open the editor.
10. Reports end with: Task completed / Files created or modified / Implementation details / Tests performed and actual results / Remaining problems / Suggested next steps.
11. **User decision (2026-12-10): no characters anywhere. Both sides are floating bats only: no body, arm, hand or avatar.** Do not model, import or animate any figure or arm.
