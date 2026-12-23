Read AGENTS.md and docs/PRD.md. Build STEP 3 ONLY: quotation and invoice PDFs.

- PDF from a confirmed quote version: business name, logo if any, phone,
  customer, date, quote number and version, line items, workmanship, transport,
  total, materials and finish.
- `POST /quotes/{id}/invoice` creates an invoice from the current version.
  No payment link.
- The naira sign and Yoruba characters (ẹ, ọ, ṣ and tone marks) must render.
  Embed a font that supports them.
- Readable on a phone screen; long item lists continue onto new pages.
- Tell me which PDF library you chose and why.
- Tests: totals match the stored version, long list, Yoruba text, missing logo.
