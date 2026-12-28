# Design rules

The approved screens are in `docs/design/screens/` (PNG). The HTML in
`docs/design/source/` gives exact sizes and positions. It is a reference only:
build native Flutter widgets, no web views. If this file and a picture differ,
this file wins. If something is not covered, ask.

## Colours
| Token | Hex | Use |
| --- | --- | --- |
| deep | #063D23 | Dark screen background; text on bright |
| surface | #0E5232 | Cards and pills on deep |
| primary | #0B7A3B | Buttons and totals on light |
| bright | #5BE08A | Talk circle and main button on deep |
| wave | #2FA562 | Sound bars (with highlight) |
| highlight | #B7F2C8 | Headline pill, "Sent" badge |
| mint | #E8F7EE | Light screen background |
| paper | #FFFFFF | Receipts, inputs, sheets |
| ink | #0E1F16 | Text on light |
| muted | #4B6355 | Secondary text on light |
| mutedOnDeep | #B9D8C6 | Secondary text on deep |
| line | #CBE8D7 | Dashed and card borders |
| outlineOnDeep | #3D7A58 | Outline buttons on deep |
| focus | #F4C542 | Focus ring, unanswered question |
| warning | #8A5300 | "Not saved yet", question label |
| danger | #A3271B | Delete |

Light theme only. Define the colours once in a theme file.

## Type
Manrope, with Noto Sans as fallback for Yoruba, Igbo and Hausa characters and
the naira sign. Bundle both in the app; do not download fonts at runtime.
Test ẹ ọ ṣ ị ụ ɗ with tone marks and ₦.

| Style | Size / weight |
| --- | --- |
| Total | 30–36 / 800 |
| Screen title | 28–30 / 800 |
| Main button | 18 / 800 |
| Body | 15–16 / 500–700 |
| Caption | 13–14 / 500 |

## Shape and layout
- Designed at 390×844. Must also work at 360×640: scroll, never overflow.
- Side padding 20–24. Main buttons 60 high, fully rounded. Secondary 52.
- Cards 16–24 radius. Every touch target at least 48×48.
- Main action sits at the bottom, within thumb reach.
- Quotes look like receipts: dashed dividers, torn zigzag bottom edge.
- Text must survive 1.3x system font size.

## Quotation and invoice PDF
- Use the attached `docs/design/screens/quotation-v2.png` as the A4 reference for both document types. This replaces the earlier A5 invoice template.
- Align header, customer/project block, item table, amount in words, payment block and footer to the same page margins. Keep the totals in the right-hand column.
- Bold item names and amounts. Show customer address, project title and item detail only when saved. Keep Materials and finish as its own optional block. Never copy the reference image's sample values.

## Motion
- Idle: sound bars breathe (2.8 s), two rings expand, the circle wobbles.
- Recording: bars follow the real microphone level.
- Result: receipt prints down from the slot (about 1.6 s, in steps).
- Respect the system "remove animations" setting.
- Stop animations when the screen is not visible (battery, cheap phones).

## Screens
| File | Screen | Step | Notes |
| --- | --- | --- | --- |
| 01 | Splash | 4 | Greeting cycles |
| 02–04 | Story | 4 | First launch only; add a Skip button |
| 05–06 | Email or phone, code | 6 | Email registration uses a 6-digit code and resend timer, then a 4-digit PIN. Returning email users enter the PIN. An old-password option appears for existing accounts during migration. Phone remains optional. |
| 07 | Your business | 6 | Name, trade, optional logo |
| 08 | Home: idle, recording, recorded, result | 4 | "See all" and cards go live in step 5 |
| 09 | Type | 4 | |
| 10 | Snap | 4 | Camera or gallery |
| 11 | Working | 4 | Moves on by itself; the button in the picture is prototype only |
| 12 | Upload failed | 4 | Keeps the recording or photo |
| 13 | Missing information | 4 | One question at a time |
| 14 | Check | 4 | Confirm disabled while questions remain |
| 15 | Fix a line | 4 | Bottom sheet |
| 16 | Quote | 5 | Shows the chosen version |
| 17 | My quotes | 5 | |
| 18 | Versions | 5 | |
| 19 | Check the change | 5 | Old vs new before a new version |

## Flow
Talk → record → stop → hear, redo or send → Working
- questions remain → Missing information → Check
- none → Home result (receipt, "Not saved yet") → Check

Type, Snap and Screenshot also go to Working. Screenshot opens the image picker.
Check → "E correct" → Quote → share.

## Rules for behaviour
- No live transcription. Words are never shown while the user is speaking.
- All totals come from the backend. The app never adds money itself.
- Missing price or name: show the question, never a zero or a guess.
- Status: Draft (not confirmed), Ready (confirmed), Sent (share sheet opened).
  The app cannot know if WhatsApp delivered it. Pictures show only Draft and Sent.
- "Send on WhatsApp" shares the PDF through the Android share sheet.
- Snap's moving line is decoration, not scanning.

## Words
- Copy is as drawn (Pidgin and simple English). Keep all strings in one
  localisation file.
- The language button on Home is NOT in the first build. Leave it out.
- Yoruba, Hausa and Igbo lines need a native speaker's check before release.
- "[APP NAME]", "Oga Musa", customer names and amounts are placeholders.

## Photos
Picture areas take bundled photos from `app/assets/photos/`. The owner requested
online photos for the current build; sources and licence terms are recorded in
`app/assets/photos/README.md`. Owner-supplied photos can replace them later.
