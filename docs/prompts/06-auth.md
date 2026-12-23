Read AGENTS.md and docs/PRD.md. Build STEP 6 ONLY: sign-up and access control.

- First compare OTP SMS providers that deliver reliably in Nigeria (price,
  delivery, sandbox) and wait for my choice.
- Phone number + OTP: expiry, attempt limit, resend limit per number and IP.
- Store codes hashed. Secure token storage on the device, with logout.
- Replace the development artisan. Every query is scoped to the signed-in one.
- Screens 05 to 07 in docs/design/screens/, following docs/DESIGN.md.
- Profile: business name, trade, logo.
- Tests: wrong, expired and reused code; rate limits; cross-artisan access.
