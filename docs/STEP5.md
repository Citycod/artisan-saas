# Step 5: quotes and sharing

## Part A

The A5 ReportLab quotation and invoice layout follows `docs/design/screens/invoice-template.png`. Only stored quote, version, customer and artisan values appear. Empty blocks are hidden; materials and finish is a separate block. The backend calculates amount in words. Until Step 6, blank artisan business name and phone fields use `DEV_BUSINESS_NAME` and `DEV_BUSINESS_PHONE` from `backend/.env`. Fictional review documents are in `backend/samples/`.

## Part B

Home loads two recent quotes from `GET /quotes`. My quotes loads, searches and retries the real list. Quote view, version history, revision drafts, invoice creation and PDF downloads use the existing backend routes. The version history and review screen show the backend's old/new field diff. The backend supplies line totals, so the app does no money arithmetic. A newly confirmed version resets the quote's Sent status to Ready.

`share_plus` is the only new direct package. It opens Android's native share sheet with the downloaded PDF. The app asks whether the artisan sent it after the sheet closes; only an explicit Yes calls `PATCH /quotes/{id}/status`. The share sheet cannot prove WhatsApp delivery. Existing `http` downloads the PDF; no key or customer data is logged.

## Part C

Pending.
