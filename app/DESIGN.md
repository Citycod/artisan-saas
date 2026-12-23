# Mobile app design

The approved visual rules and screen references are in `../docs/DESIGN.md`.
The HTML files in `../ui/` are additional visual references. Use the shared
colours in `lib/theme/app_colors.dart` and the roles in
`../docs/COLOR_PALETTE.md`. Bundle Manrope and Noto Sans for the app.
Use large touch targets, short Pidgin labels,
and visible keyboard focus. Keep the app usable without relying on colour alone.

## Main journey

1. Onboard with phone number, code, and business details.
2. Home presents Talk, Snap, and My quotes. Type and shared media are alternate
   ways to start a draft.
3. Capture audio, text, or an image. Keep a recording locally after an upload
   failure so the artisan can retry.
4. Show extracted details and questions on Check. Every field is editable. A
   missing answer blocks confirmation. The backend owns arithmetic.
5. After confirmation, display the branded quotation and share its PDF through
   the Android share sheet. Revisions show old and new values before confirmation.

## Screen references

`1`–`4` show the product introduction; `5`–`7` sign-up; `8` Home; `9` Type;
`10` Snap; `11` processing; `12` retry; `13` missing price; `14` Check; `15`
line edit; `16` quotation; `17` My quotes; `18` versions; `19` voice revision.
The two Home exports represent the same design. Their quote figures are demo
content, not defaults for the application.

Flutter capture and screens are scheduled for steps 4–5. This document guides
those steps; it does not imply that those screens are implemented yet.
