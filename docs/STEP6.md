# Step 6: email and phone sign-in, artisan profile

FastAPI owns authentication in Neon PostgreSQL. Neon Auth is not used. Migration `0005_auth_hardening` adds verified email, optional bank details, hashed refresh tokens, profile email challenges and SMS budget entries. Migration `0006_email_signin` adds email sign-up and login challenges for people who do not yet have an account.

## Server configuration

Set `APP_ENV=production`, `AUTH_SECRET` (at least 32 random characters), `SMTP_USERNAME` (the Gmail address) and `SMTP_APP_PASSWORD` (a Google app password). Gmail requires two-step verification for app passwords. Production starts with this real email sender even when SMS is unavailable. To enable phone OTP later, also set `PHONE_OTP_ENABLED=true`, `BULKSMS_NIGERIA_API_TOKEN`, `BULKSMS_NIGERIA_SENDER_ID` (at most 11 characters), `SMS_DAILY_CAP_KOBO`, and `SMS_MAX_COST_KOBO`. The latter must be a conservative upper bound for one OTP SMS including provider charges. The cap reserves that maximum for each send. Production refuses to start without any real OTP sender. `GET /auth/methods` tells Flutter which sign-in options to show; email is first while SMS is disabled. For local development only, `APP_ENV=development` uses in-memory fake senders; they do not print codes. Tests inject sender instances and inspect them directly. Never commit secrets or put them in Dart defines.

Render Free blocks outbound SMTP. For hosted email OTP without a domain, verify an individual Gmail sender address in Mailjet, then set `EMAIL_DELIVERY_PROVIDER=mailjet`, `MAILJET_API_KEY`, `MAILJET_SECRET_KEY`, and `MAILJET_FROM_EMAIL` in Render Environment. Mailjet uses HTTPS and supports both the HTML and plain-text OTP messages. Leave `EMAIL_DELIVERY_PROVIDER=smtp` for local Gmail SMTP. A verification link would require the same email delivery setup. Mailjet may impose sender or account approval requirements; test a real delivery before inviting testers.

BulkSMS Nigeria's published v2 API accepts `POST https://www.bulksmsnigeria.com/api/v2/sms` with `api_token`, `from`, `to`, `body` and `gateway=otp`. Email uses Gmail SMTP over TLS on `smtp.gmail.com:465` with the Gmail address and app password from server environment variables. Python's standard library sends both HTML and plain text; no Node.js service or Nodemailer package is needed.

## Limits and sessions

Both phone and email codes are six random digits stored only as keyed HMAC hashes. They expire in five minutes, are single-use, and allow three verification attempts. Requests wait 60 seconds between sends and are limited to five per destination and 20 per IP per hour. Phone sends also reserve budget in PostgreSQL; transaction locks serialize concurrent requests. Access tokens expire in 15 minutes. Refresh tokens expire in 30 days, are stored hashed and rotate on every use. Logout revokes the entire session. Flutter stores access and refresh tokens in `flutter_secure_storage`, proactively refreshes before expiry, and shares session/profile through `provider` `ChangeNotifier`.

Email can sign up and log in. Phone-created users can also add and verify an optional email in Profile; their verified email then signs into the same artisan account. The email has white and green HTML plus plain text. Open [the local preview](../backend/samples/email-verification-preview.html) to inspect it; its code is fictional. Profile bank details are all-or-none. All quote and draft routes require the artisan's access token and query using their ID.

Live Gmail SMTP requires an app password in the server environment and has not yet been exercised. The owner's BulkSMS Nigeria account currently requires a ₦5,000 recharge before API use. Real-device secure storage and OTP delivery still need a phone check.

Verification on 23 Dec 2026: the backend and Flutter test results are recorded in `docs/PROGRESS.md`. Both migrations are explicit and covered by schema tests.
