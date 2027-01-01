# Progress

| Step | Status | Notes |
| --- | --- | --- |
| 1 Draft API | Complete | Real Gemini text extraction succeeded using local model override; language and media accuracy still need real samples |
| 2 Quotes and revisions | Complete | Revision context, non-blocking lump-sum suggestion, indexed answer resolution, charge removal, base-version diffs verified. Both migrations and 47 backend tests passed on isolated compose PostgreSQL; Alembic reports no schema drift. Live Gemini revision checks passed with invented data, and a real phone note was processed without sufficient quote facts. |
| 3 PDF | Complete; A4 v2 applied | Quotations and version-bound invoices render as A4 PDFs with embedded Noto Sans, following `docs/design/screens/quotation-v2.png`. Optional customer address, project title and item detail are kept in each version; migration 0009 adds the customer address column and has been applied to Neon. Long text, optional blocks and multiple pages are tested. |
| 4 Flutter: capture and confirm | Part A approved; Part B implemented and corrected | Talk, Type, Snap and Screenshot capture; upload and retry with retained source; manual Missing entry; backend line totals; Check matching design 14; price line selection; speech total and idempotent quote confirmation. Recording stops when hidden or backgrounded. Widget captures are in `app/screenshots/`. Step 5 quote display and sharing remain out of scope. |
| 5 Flutter: quotes and sharing | Parts A, B and C implemented; phone validation pending | A4 ReportLab documents follow `docs/design/screens/quotation-v2.png`; fictional samples are in `backend/samples/`. Home recent quotes, My quotes, quote view, history, voice/text revisions, invoice creation and Android PDF sharing use live backend data. Android share intents route audio/images into capture on cold start or while running. Wrong-quote text feedback is saved only after explicit agreement. WhatsApp formats and share-sheet behavior need a real-phone check. |
| 6 Sign-up and access control | Four-digit PIN flow implemented; live verification pending | Email OTP verifies registration once, followed by a four-digit PIN. Returning email users sign in with it; old-password users can sign in once and set a PIN. PINs use server-keyed, salted scrypt hashes and per-email/IP attempt limits. One-use 30-minute reset links revoke existing sessions. Phone OTP remains optional. The app retains tokens during temporary network failures. Neon migration `0008_password_auth` is applied; no new migration was needed for PINs. `PUBLIC_BASE_URL` must be set on the existing Render service for reset links; real-device sign-in and email reset delivery remain to be checked. |
| 7 Deploy and tester build | Shorebird signed candidate built; phone verification pending | Render API and Neon storage are connected. Shorebird release `0.1.0+7` is signed locally and installed over the emulator's existing app with data preserved. The public landing page still points to `0.1.0+6` until the new flow is checked on a real phone. See `docs/STEP7.md` and `docs/RELEASING.md`. |

## 29 December 2026: quote answer and sign-up corrections

- A missing job item can now be supplied by text or voice. The revision extractor receives the exact open question, and the backend rejects an answer that leaves it unchanged instead of saving another unclear note. An answer can also map an unclear note to a new item; subsequent notes advance correctly.
- The Missing screen keeps a failed typed answer or recording for retry, offers manual entry, distinguishes the customer's name from the saved business name, and shows what a voice upload transcribed.
- Saving a PIN or business details advances using the successful save response, without a second profile request that could fail and repeat the form. Optional logo or email setup does not undo the saved business.
- Backend: 96 tests passed. Flutter analyze: no issues. Flutter: 95 tests passed. No new dependencies or migrations.
- A live Gemini text extraction of the supplied website example returned a `stated_total` mismatch: it identified domain/hosting as 50,000 and workmanship as 250,000, giving a calculated 300,000 against a stated 200,000. The app must ask the artisan to resolve that ambiguity; it must not invent the intended total. A real audio note for this example has not been tested.
- A second live Gemini text check answered an `items` question with a made-up website job; it produced a website item at 200,000 and the draft became ready. This confirms the fixed revision schema and answer path with the configured model.
- Shorebird release `0.1.0+7` was published and its 66,222,924-byte signed APK is at `app/build/app/outputs/flutter-apk/app-release.apk`. Android reported `com.citycod.artisanquote`, version code 7 and the existing signer. `adb install -r` succeeded over the emulator app, which launched afterward. The public landing page was not changed; real-phone voice and sign-up checks remain.

## 30 December 2026: usability pass

- Confirm now carries the returned quote ID to a success screen with a direct View and share action. A mismatch screen offers only Use calculated total and Fix a price. The Missing screen shows how many answers remain and sends a full job sentence to extraction instead of storing it as the customer's name.
- Home keeps a previously saved voice note if Talk again cannot start. The first-launch product name now reads Artisan Quote. No new dependencies or backend changes were needed.
- The source is version `0.1.0+8` for a new signed tester build. A full real-phone pass through registration, recording, quote correction, PDF sharing and returning to the app is still needed before calling the app production ready.
- Backend tests: `96 passed, 2 warnings`. Flutter analysis: `No issues found!`. Flutter tests: `100 passed`. New captures: `app/screenshots/partb-missing.png`, `partb-missing-mismatch.png`, and `partb-success.png`.
- Shorebird `0.1.0+8` signed release was published; Android verified `com.citycod.artisanquote`, version code 8, and the same signing certificate as v7. `adb install -r` succeeded over v7, the app launched, and the hosted `/health` endpoint returned HTTP 200. The public download remains v6 pending real-phone checks.

## 1 January 2027: v8 tester distribution

- The signed v8 APK is available as a separate GitHub prerelease at `https://github.com/Citycod/artisanpage/releases/download/v0.1.0-build8/app-release.apk` (66,222,924 bytes; SHA-256 `1F605DC9D6E8B3159A876894F032EB46F2C4A41E6DC078BD02707E187AA18327`). The landing page remains on v6.
- `adb install -r` succeeded and Android reports version code 8. The app is foregrounded on the emulator. Real-phone sign-in, capture, correction, PDF sharing and share-into-app remain to be checked by the tester.
- The emulator screen was inspected after relaunch: it shows `Welcome back`, email, 4-digit PIN and `Sign in`, rather than the registration form. Its registration link was shortened in source to `New here? Create account` to remove confusion. Flutter analysis found no issues and the 19 auth widget tests passed. This copy change is not in the signed v8 APK yet.

## 1 January 2027: hosted PIN route mismatch

- After a tester received a registration email code, the installed APK reported a connection error while saving a four-digit PIN. The hosted API returned HTTP 200 from `/health` but HTTP 404 from `/auth/pin/set`; `/auth/pin/login` is also absent from its OpenAPI contract. Both routes exist in GitHub main. The Render service needs a manual deployment of the latest backend commit before v8 registration can finish.
- Flutter now reports that the sign-in service is updating when a PIN endpoint returns 404, rather than blaming the network. Flutter analysis found no issues, and the six focused auth session tests passed. This message change is not in the signed v8 APK.
