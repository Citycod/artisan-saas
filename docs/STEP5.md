# Step 5: quotes and sharing

## Part A

The A5 ReportLab quotation and invoice layout follows `docs/design/screens/invoice-template.png`. Only stored quote, version, customer and artisan values appear. Empty blocks are hidden; materials and finish is a separate block. The backend calculates amount in words. Until Step 6, blank artisan business name and phone fields use `DEV_BUSINESS_NAME` and `DEV_BUSINESS_PHONE` from `backend/.env`. Fictional review documents are in `backend/samples/`.

## Part B

Home loads two recent quotes from `GET /quotes`. My quotes loads, searches and retries the real list. Quote view, version history, revision drafts, invoice creation and PDF downloads use the existing backend routes. The version history and review screen show the backend's old/new field diff. The backend supplies line totals, so the app does no money arithmetic. A newly confirmed version resets the quote's Sent status to Ready.

`share_plus` is the only new direct package. It opens Android's native share sheet with the downloaded PDF. The app asks whether the artisan sent it after the sheet closes; only an explicit Yes calls `PATCH /quotes/{id}/status`. The share sheet cannot prove WhatsApp delivery. Existing `http` downloads the PDF; no key or customer data is logged.

## Part C

Android `ACTION_SEND` accepts one audio file, image or screenshot shared into the app, including a cold start. The native activity copies the granted URI into private cache, caps it at 15 MB, and sends only its cache path and kind to Flutter. Accepted extensions are JPEG, PNG, WebP, OGG, OPUS, M4A, MP3, WAV and AAC; the backend also checks file signatures. Audio opens the existing recorded Home state; images open Snap with the selected image. A successful upload deletes the cache copy. Cold-start Flutter tests cover audio and screenshot routing, and a debug APK compiles the Kotlin receiver. WhatsApp MIME variants and foreground delivery still require a real phone check.

"Report wrong quote" asks the artisan to enter or check the original words and the correct version. The report screen requires a consent checkbox and a final confirmation; the backend rejects any request without agreement. It stores only the submitted text and correction after that agreement. The original audio or photo is not retained by this feedback tool, so a photo-based report requires the artisan to describe the original input in the form.
