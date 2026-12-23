# Step 6: FastAPI authentication and artisan profile

Read `AGENTS.md`, `docs/PRD.md`, and `docs/DESIGN.md`. Build Step 6 only. Use FastAPI and Neon PostgreSQL; do not use Neon Auth.

- Screens 05–07: one phone OTP flow for sign-up and login. New users then enter required business name and trade and may add an email and logo.
- Phone code: secure six-digit random value stored only as keyed hash, expires in five minutes, single-use, three attempts, 60-second resend wait, five sends per number and 20 per IP per hour. Reserve `SMS_MAX_COST_KOBO` per send against `SMS_DAILY_CAP_KOBO`.
- SMS sender interface: in-memory fake for explicit local development only; BulkSMS Nigeria v2 `POST /api/v2/sms` using the OTP gateway in production. Production startup fails if credentials or budget are missing.
- Optional email at sign-up or Profile: Resend HTML and plain-text verification mail; the same expiry, attempts, resend, destination and IP limits. No email is trusted until verified.
- Short-lived access token and rotating, hashed refresh token. Secure storage on Android; logout revokes both. Every protected route uses the signed-in artisan and is tested against cross-artisan access.
- Profile: business name, trade, optional verified email, optional complete bank details, private PNG/JPEG logo, logout. Use provider with `ChangeNotifier` for session and profile. Keep unrelated screens unchanged.
- Never log codes, tokens, phone numbers, emails, names, prices, audio or images. Secrets stay in server environment variables.
- Explain any new packages, add tests, run backend tests, Flutter analysis and Flutter tests, commit and push. Report passed, failed and skipped work.
