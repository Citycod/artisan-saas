# Step 6: FastAPI authentication and artisan profile

Read `AGENTS.md`, `docs/PRD.md`, and `docs/DESIGN.md`. Build Step 6 only. Use FastAPI and Neon PostgreSQL; do not use Neon Auth.

- Screens 05–07: email OTP verifies registration once, followed by password creation. Returning email users sign in with a password and their saved session refreshes automatically. Existing email users without a password may verify once more to set it. Phone OTP remains optional. Email registration never requires a phone number. New users then enter required business name and trade and may add a logo. Phone-created users may verify an optional email at sign-up or in Profile.
- Phone code: secure six-digit random value stored only as keyed hash, expires in five minutes, single-use, three attempts, 60-second resend wait, five sends per number and 20 per IP per hour. Reserve `SMS_MAX_COST_KOBO` per send against `SMS_DAILY_CAP_KOBO`.
- SMS sender interface: in-memory fake for explicit local development only; BulkSMS Nigeria v2 `POST /api/v2/sms` using the OTP gateway when configured. SMS requires a daily budget.
- Email registration and optional profile email verification: Gmail SMTP with an app password for local delivery or Mailjet HTTPS with a verified sender address on hosts that block SMTP. Use white-and-green HTML and plain-text mail; the same expiry, attempts, resend, destination and IP limits. Production startup requires at least one real sender.
- Passwords use salted scrypt hashes, at least 15 characters, and per-email/IP login limits. Forgot password sends a one-use 30-minute reset link to verified email. The public HTTPS API origin comes from `PUBLIC_BASE_URL`. Completing a reset revokes existing sessions.
- Short-lived access token and rotating, hashed refresh token. Secure storage on Android; logout revokes both. Every protected route uses the signed-in artisan and is tested against cross-artisan access.
- Profile: business name, trade, optional verified email, optional complete bank details, private PNG/JPEG logo, logout. Use provider with `ChangeNotifier` for session and profile. Keep unrelated screens unchanged.
- Never log codes, tokens, phone numbers, emails, names, prices, audio or images. Secrets stay in server environment variables.
- Explain any new packages, add tests, run backend tests, Flutter analysis and Flutter tests, commit and push. Report passed, failed and skipped work.
