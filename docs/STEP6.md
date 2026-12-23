# Step 6: sign-up and access control

Termii is the selected SMS provider. The backend calls its DND SMS endpoint; it does not put the Termii key or the code in the Flutter app. An account, API key, and approved sender ID are needed for a live SMS test. Termii's current SMS rate must be obtained from its rate card.

## Backend

- `POST /auth/otp` accepts a Nigerian mobile number and sends a six-digit code. Codes live for five minutes and are stored only as keyed hashes. Sends are limited to one per minute, five per number per hour, and twenty per IP per hour. PostgreSQL advisory locks serialize concurrent requests.
- `POST /auth/verify` allows five attempts on the latest code, consumes it once, and returns a random revocable bearer token. Sessions expire after 30 days.
- `POST /auth/logout` revokes a session. `/profile` owns business name and trade. `/profile/logo` accepts only validated PNG/JPEG images up to 256 KB; logo bytes are private in PostgreSQL and used in PDFs.
- Every draft, quote, invoice, revision, report and PDF request now requires a bearer token. Data queries remain scoped by artisan ID. The development artisan dependency and PDF development identity have been removed.
- Set `AUTH_SECRET` to at least 32 random characters, `TERMII_API_KEY`, `TERMII_SENDER_ID`, and optionally `TERMII_BASE_URL` on the server. Never put these in a Dart define or Git.

## Android

Screens 05–07 follow the deep green design. The user can edit the business profile and logo from Home, and can log out. The token is in Android encrypted storage; Android backup is disabled to avoid restoring an unusable encrypted token. `flutter_secure_storage` is the only new Flutter package. Pillow is now a direct backend requirement for image validation; it was previously installed transitively by ReportLab.

## Verification

On 23 Dec 2026, migration 0004 ran on the local compose PostgreSQL service. Backend tests: `62 passed, 2 warnings in 15.43s` on PostgreSQL. Flutter analyze: `No issues found!`. Flutter tests: `+60: All tests passed!`.

The warnings are from FastAPI TestClient's `httpx` integration and `google-genai` on the current Python version. No Termii SMS was sent because live Termii credentials and sender ID have not been supplied. Real-device OTP delivery, Android secure storage persistence, and logo picking still need a phone check. The three bundled development photos must be replaced before any tester build.
