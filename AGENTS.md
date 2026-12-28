# Artisan Quote

## Product
A mobile app for Nigerian artisans of every trade, with or without formal
education. A voice note, typed text, photo or screenshot becomes a checked,
professional quotation or invoice that the artisan shares from his own WhatsApp.

## Stack
- Mobile: Flutter, Android first (`/app`)
- Backend: Python, FastAPI, Neon PostgreSQL (`/backend`)
- AI runs only on the backend. No AI keys in the app.
- Authentication is owned by FastAPI and PostgreSQL. Do not add Neon Auth.

## MVP scope
- Email OTP verifies registration once, then email and a four-digit PIN sign in returning users; phone is optional for email sign-up
- Home capture actions: Talk, Snap, Type and Screenshot; My quotes arrives in Step 5
- Voice, text, photo and screenshot input
- Sharing into the app from WhatsApp
- Confirm and edit screen, total read back aloud
- Branded PDF quotation and invoice
- Revisions with version history

## Not in the MVP
Payment links, plans and quotas, client progress page, iOS, WhatsApp API or
bot, admin dashboard. Do not add them, not even as stubs.

## Rules that never change
1. The AI never invents a price, quantity or customer name. Missing means null,
   and the artisan is asked.
2. Code does all arithmetic, never the AI.
3. Money is stored as whole naira integers.
4. Nothing becomes a quote or gets shared until the artisan confirms it.
5. A revision creates a new version. Old versions are never overwritten.
6. Never log audio, images, transcripts, names, phone numbers, emails, codes or tokens.
7. Secrets come from environment variables and are never committed.

## Build order
1. Draft extraction API (voice, text, photo)
2. Save quotes, confirm, revisions (database)
3. PDF generation
4. Flutter: Talk, Snap, confirm and edit
5. Flutter: My quotes, share to WhatsApp, share into app
6. OTP sign-up and per-artisan access control
7. Deploy and tester build

## Current Home and quotes
- Idle shows the Talk circle, Snap, Type and Screenshot. The quotes panel loads two recent confirmed quotes from `GET /quotes`; See all opens My quotes.
- Listening records microphone audio; tapping Done stops it. Hiding the screen or backgrounding the app also stops recording.
- Recorded offers Hear am, Send am and Talk again. A failed upload keeps the source for retry.
- A ready draft shows a result receipt using backend totals, then Check. Missing information opens the one-question screen first.
- Quote view shows stored versions, invoice creation and PDF sharing. A quote is marked Sent only after the artisan confirms sending it.
- Confirmed quotations and invoices use the A4 layout in `docs/design/screens/quotation-v2.png`. Address, project title and item detail are optional and stay with each version.
- The UI follows `docs/DESIGN.md` and `docs/design/screens/`.

## Step 6 authentication
- FastAPI sends six-digit email verification codes through Gmail SMTP or Mailjet HTTPS and phone codes through BulkSMS Nigeria when configured. Render Free blocks outbound SMTP, so hosted email needs Mailjet with a verified sender address. Email OTP verifies registration once; returning users sign in with a four-digit PIN. Existing users can sign in once with their old password and replace it with a PIN. Email sign-up does not require a phone number. Phone OTP remains available when configured. `GET /auth/methods` hides unavailable methods. A fake sender is allowed only with `APP_ENV=development`; production startup requires at least one real sender and an auth secret. SMS also requires a spending budget.
- PINs are keyed with the server auth secret, then salted and hashed with scrypt. Failed attempts are limited per account and IP. One-use 30-minute reset links go to verified email; using a link revokes existing sessions. `PUBLIC_BASE_URL` sets the public HTTPS origin in those links. Legacy password endpoints remain for installed older APKs during migration.
- Phone and email codes are keyed hashes, expire in five minutes, allow three attempts, and are single-use. Sending another code waits 60 seconds; per-destination and IP limits apply. SMS sends also reserve a maximum per-message cost against a daily cap.
- Access tokens expire in 15 minutes. A hashed refresh token rotates on use and expires after 30 days. Logout revokes the session. Flutter stores both tokens in secure storage and exposes session and profile through provider `ChangeNotifier`.
- All protected routes use the signed-in artisan. Profile holds business name, trade, optional verified email, optional complete bank details, and a private logo.

## How to work
- Do only the current step. If something is unclear or out of scope, ask.
- Explain any new dependency before adding it.
- Write tests with each feature and run them before saying you are done.
- End each step with: files changed, test output, how to run it, what is not
  done, and any assumption you made.

## Reference
- `docs/PRD.md`: product requirements. If it conflicts with this file, ask.
- `docs/DESIGN.md`: screen flow, visual rules and approved Step 4 references.
- `docs/prompts/`: one prompt per step.
- Update `docs/PROGRESS.md` at the end of every step.
