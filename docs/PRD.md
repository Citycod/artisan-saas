# Artisan Quotation App PRD

Dec 21, 2026 · @Edudje wisdom

## Summary

We propose a mobile app that turns an artisan’s voice note or photo into a professional quotation or invoice, ready to send on WhatsApp. It serves artisans of every trade in Nigeria, with or without formal education. This document is a proposal for approval before building starts.

## Problem

Skilled artisans can lose jobs because their quotes look less serious than a competitor’s. In our example, a client asks two carpenters for a kitchen and wardrobe quote:

- **Carpenter A** sends a written ₦7 million quote with a clear breakdown of cost, workmanship and transport.
- **Carpenter B** sends a rough ₦5 million figure. His spoken explanation shows he would do better work, but it arrives only as voice notes.

The app gives Carpenter B a quotation that shows the quality of his work.

## Users and core flows

The main user is the artisan; his client only receives documents and links.

**Create a quote**

1. The artisan records a voice note, types, or uploads a photo or screenshot. He can mix English with Yoruba, Pidgin or another local language.
2. The app picks out the customer, items, quantities, unit costs, workmanship, transport and material details.
3. It asks about anything missing or unclear.
4. The artisan checks the quote and hears the total read back.
5. He shares the PDF from his own WhatsApp.

**Revise a quote**

The artisan says, for example, “Mr A cannot pay 500k workmanship, make it 400k.” The app creates a new version and keeps the old one.

**After the client agrees**

The quote becomes an invoice with a payment link. The artisan uploads progress photos, and the client views them through a private link.

## Features by phase

The first release covers quoting and revising; payments and progress tracking follow. The phasing is a proposal.

| Feature | Phase |
| --- | --- |
| Phone number and OTP sign-up | 1 (MVP) |
| Home: big Talk button, Snap, Type, Screenshot, recent quotes | 1 (MVP) |
| Voice, text, photo and screenshot input | 1 (MVP) |
| Sharing into the app from WhatsApp | 1 (MVP) |
| Confirmation screen with spoken total | 1 (MVP) |
| Branded PDF quotation and invoice | 1 (MVP) |
| Revisions with version history | 1 (MVP) |
| Payment link | 2 |
| Client progress page | 2 |
| Plans, quotas and top-ups | 2 |
| iOS app | 3 |

**Rules for every phase**

- The AI never invents a price; it asks.
- The app’s code calculates all totals.
- Nothing is sent until the artisan confirms it.
- Each quote can describe materials and finish, so quality is visible.

## Architecture, data and API

The proposed build is a Flutter app (Android first) with all AI processing on our server. This lets us change speech models without releasing an app update.

Authentication runs in FastAPI with Neon PostgreSQL, without Neon Auth. Email OTP verifies a new account once; the artisan then creates a four-digit PIN for subsequent sign-ins. Existing email accounts without a credential can verify once more to create a PIN. Users with an old password can sign in once and replace it with a PIN. Email-only registration does not require a phone number. A forgotten PIN uses a one-use 30-minute email reset link and revokes existing sessions. Phone OTP remains optional when configured. Gmail SMTP delivers email locally; Mailjet HTTPS can deliver it from hosts where SMTP is blocked, after verifying a sender address. BulkSMS Nigeria delivers phone codes when configured. OTP codes are six digits, stored as keyed hashes, expire after five minutes, permit three attempts, and are single-use. A 60-second resend wait, per-number or email and IP limits, and a daily SMS budget protect delivery. PIN login is limited per account and IP; PINs use a server-keyed digest followed by salted scrypt. Access tokens live for 15 minutes; rotating refresh tokens live for 30 days and are stored hashed. Logout revokes the session. The Android app keeps tokens in secure storage and uses provider `ChangeNotifier` for session and profile state. Protected records are scoped to the signed-in artisan. Business name and trade are required for new artisans; bank details and logo are optional. Phone-created accounts may optionally verify an email in Profile.

| Part | Proposal |
| --- | --- |
| Mobile app | Flutter |
| Backend | REST API and PostgreSQL |
| Speech to text | Chosen after testing Intron, Spitch, Gemini and Tok234 |
| Extraction | A language model for text and photos, returning fixed fields |
| Files | Object storage for audio, photos and PDFs |
| Payments | Paystack, paying the artisan directly |

**Main data**

| Record | Key fields |
| --- | --- |
| Artisan | email or phone sign-in, business name, trade, optional logo and bank details, plan; a phone number is not required for email sign-up |
| Customer | name, optional address and phone, artisan |
| Quote | number, customer, status, current version |
| Quote version | optional project title and per-item detail, line items, workmanship, transport, notes, total; optional customer address is snapshotted in version data |
| Source file | type, file link, transcript |
| Progress update | quote, photo, note, date |

**Main API calls**

| Call | Purpose |
| --- | --- |
| `POST /auth/otp` and `/auth/verify` | One phone sign-up and login flow |
| `POST /auth/email/otp` and `/auth/email/verify` | Verify email at registration, including one-time enrollment for existing accounts without a credential |
| `POST /auth/pin/set` and `/auth/pin/login` | Create a four-digit PIN and sign in without a code |
| `POST /auth/password/forgot` and `GET/POST /auth/password/reset` | One-use email reset link and PIN update; legacy route names remain for installed APKs |
| `POST /auth/refresh` and `/auth/logout` | Rotate refresh credentials and revoke sessions |
| `POST /profile/email/otp` and `/profile/email/verify` | Verify an optional email address |
| `POST /drafts` | Turn voice, text or photo into a draft |
| `PATCH /drafts/{id}` | Correct a draft |
| `POST /quotes` | Confirm a draft and create the PDF |
| `POST /quotes/{id}/revisions` | Draft a new version from an instruction |
| `POST /quotes/{id}/invoice` | Convert to invoice (payment link in phase 2) |
| `POST /quotes/{id}/updates` | Add progress (phase 2) |
| `GET /track/{token}` | Client’s private page (phase 2) |

## Pricing

We propose charging per quote, so artisans who prefer voice don’t pay more than those who upload photos. The prices are untested.

| Plan | Price | Quotes |
| --- | --- | --- |
| Trial | Free | 3 |
| Top-up | ₦2,000 | 5 |
| Monthly | ₦5,000 per month | 20 |
| Pro | ₦10,000 per month | 50 |

The original idea was ₦5,000 for photo uploads and ₦10,000 per month for voice, with a quota of about 10. Which model to use is an open decision.

## Competitors

Similar tools already exist, so we must win on ease of use, local languages and reach. [Kwota](https://github.com/cipoklean/kwota) turns Pidgin voice notes into quotes. [VoiceInvoice](https://github.com/Uche-chiwa/Voiceinvoice) does voice invoicing for people who sell goods. We have not checked how many users either has.

## Timeline

The proposed target is a public MVP launch in February 2027, assuming approval this week.

| When | Work |
| --- | --- |
| Dec 21–27, 2026 | Collect 30 real voice notes and photos; test speech models |
| Dec 28, 2026 – Jan 17, 2027 | Build the MVP |
| Jan 18–31, 2027 | Pilot with 10 artisans in 3 trades |
| February 2027 | Launch |

## Success measures

- At least 5 of the 10 pilot artisans pay. The test charges them by bank transfer, since in-app billing comes in phase 2.
- At least 9 in 10 prices and quantities are captured correctly before editing.
- An artisan creates his first quote in under 3 minutes without help.

## Risks

| Risk | Response |
| --- | --- |
| Speech models mishear local languages, especially Yoruba ([one benchmark](https://raw.githubusercontent.com/Vikky-Ajayi/Kare/main/docs/Kare_Benchmark_Report.pdf)) | Test before building; confirm every figure |
| Artisans don’t install or keep using the app | Onboard in person; keep three buttons |
| Artisans won’t pay monthly | Offer top-ups; test prices in the pilot |
| Voice notes and client details are personal data | Get consent; restrict access; check Nigerian data protection duties |

## Decisions needed

- [x] Approve the MVP scope
- [x] Choose the pricing model
- [x] Set the budget (not yet estimated)
- [x] Agree who builds and who recruits pilot artisans
- [x] Choose a product name
