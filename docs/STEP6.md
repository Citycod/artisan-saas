# Step 6: phone sign-in, email verification and artisan profile

FastAPI owns authentication in Neon PostgreSQL. Neon Auth is not used. Migration `0005_auth_hardening` adds optional verified email, optional bank details, hashed refresh tokens, email challenges and SMS budget entries.

## Server configuration

Set `APP_ENV=production`, `AUTH_SECRET` (at least 32 random characters), `BULKSMS_NIGERIA_API_TOKEN`, `BULKSMS_NIGERIA_SENDER_ID` (at most 11 characters), `RESEND_API_KEY`, `RESEND_FROM_EMAIL` (a verified sending domain), `SMS_DAILY_CAP_KOBO`, and `SMS_MAX_COST_KOBO`. The latter must be a conservative upper bound for one OTP SMS including provider charges. The cap reserves that maximum for each send. Production startup fails if these values are absent. For local development only, `APP_ENV=development` uses in-memory fake senders; they do not print codes. Tests inject sender instances and inspect them directly. Never commit secrets or put them in Dart defines.

BulkSMS Nigeria's published v2 API accepts `POST https://www.bulksmsnigeria.com/api/v2/sms` with `api_token`, `from`, `to`, `body` and `gateway=otp`. Resend uses `POST https://api.resend.com/emails` with a Bearer API key and `from`, `to`, `subject`, `html`, `text`.

## Limits and sessions

Both phone and email codes are six random digits stored only as keyed HMAC hashes. They expire in five minutes, are single-use, and allow three verification attempts. Requests wait 60 seconds between sends and are limited to five per destination and 20 per IP per hour. Phone sends also reserve budget in PostgreSQL; transaction locks serialize concurrent requests. Access tokens expire in 15 minutes. Refresh tokens expire in 30 days, are stored hashed and rotate on every use. Logout revokes the entire session. Flutter stores access and refresh tokens in `flutter_secure_storage`, proactively refreshes before expiry, and shares session/profile through `provider` `ChangeNotifier`.

Email is optional. The verification mail has white and green HTML plus plain text. Open [the local preview](../backend/samples/email-verification-preview.html) to inspect it; its code is fictional. Profile bank details are all-or-none. All quote and draft routes require the artisan's access token and query using their ID.

Live BulkSMS Nigeria and Resend sends require the owner's service credentials and were not exercised by automated tests. The owner's BulkSMS Nigeria account currently requires a ₦5,000 recharge before API use. Real-device secure storage and OTP delivery still need a phone check.

Verification on 23 Dec 2026: all 70 backend tests passed against local PostgreSQL, all 14 authentication tests passed against Neon with transaction rollback, Flutter analysis reported no issues, and all 62 Flutter tests passed. Neon reports revision `0005_auth_hardening` with both new Step 6 tables.
