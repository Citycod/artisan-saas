Read AGENTS.md, docs/PRD.md and docs/DESIGN.md, and look at every picture in
docs/design/screens/. Build STEP 4 ONLY, in two parts. Android first.

## Part A: look and shell (stop and report when done)
- Theme file with the colours, type and button styles. Bundle the fonts.
- Splash, the three story screens (first launch only, with Skip) and Home
  with all four states and its animations.
- Shared widgets: receipt card, main button, talk circle with sound bars.
- Send me screenshots from a real phone or emulator next to the design.

## Part B: capture and check (only after I approve part A)
- Talk: record, stop, play back, redo, send. Sound bars follow the mic level.
- Type and Snap (camera or gallery). Screenshot opens the image picker.
  Compress images without losing readable figures.
- Working, Upload failed, Missing information, Check and Fix a line screens,
  following the flow in DESIGN.md.
- Every field editable; totals come from the backend; confirm stays disabled
  while questions remain.
- Read the total aloud with on-device text-to-speech. Tell me which languages
  are really available; do not assume Yoruba or Pidgin voices exist.
- Keep the recording if upload fails, so he can retry without speaking again.
- "See all" and quote cards can be placeholders until step 5.

## Tests
Widget tests for Home states, Check, Missing information and error states, and
one at 360x640 with 1.3x text for overflow.
