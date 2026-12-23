# Backend design

## Step 1: draft extraction

`POST /drafts` accepts exactly one multipart field, `text` or `file`. Validate
size and file signatures before sending input to the extractor. The extractor
interface returns a schema-validated draft. Gemini is the first provider; a
fake extractor is used in tests. Raw source text and files are treated only as
data. The server returns extracted fields, a Python-calculated total, plain
Pidgin questions, and `ready`.

No draft is persisted in step 1. A `ready` response is still unconfirmed and
must never be treated as a quotation. Step 2 adds persistence and confirmation.

## Trust and arithmetic

Names and numbers come only from the source. Unknown values remain null. Keep
stated line amounts and stated totals separate from calculated values. Any
disagreement creates a question and blocks readiness. Whole naira values are
integers, and quantity multiplication uses `Decimal`. A missing or disputed
line amount makes the computed total null.

Do not log source content, transcripts, customer names, phone numbers, or model
responses. Secrets come from environment variables. The response may contain a
transcript because the artisan needs to review it; clients must handle it as
private data.

## Later steps

## Step 2: persistence and revisions

Drafts and their calculated questions are stored in PostgreSQL. An explicit
`POST /quotes` confirms a ready draft; the first version is then immutable.
`PATCH /drafts/{id}` accepts JSON corrections or one text/audio answer and
applies only the requested answer. A draft reports status `draft`; confirmation
creates a quote with status `ready`, and the app marks it `sent` when the share
sheet opens.
`POST /quotes/{id}/revisions` interprets one voice or text change and returns a
new draft with an old/new diff. The extractor receives indexed current items,
charges, stated total, and open questions as reference data, without phone
numbers. A single lump sum can be confirmed; a breakdown request appears in
non-blocking `suggestions`. A successful answer clears only the unclear entry
it resolves. Voice may remove transport or workmanship by setting it to null.
The old spoken total is cleared when a revision changes money, because it
belongs to the earlier version. A later PATCH recomputes the complete diff
against the immutable base version. Confirmation creates the
next version only if the quote has not changed since the revision was drafted.

Voice item insertion and deletion are deferred: they need an operation schema,
item identity and index handling, arithmetic review, and base-version diff tests.
The unused AWS storage placeholders have been removed from `.env.example`;
private object storage is not wired into this backend yet.

The development artisan comes from one replaceable dependency and is unsafe
for deployment until Step 6 adds sign-in. Quote numbers are allocated by an
atomic update of the artisan row and guarded by a database uniqueness rule.

## Step 3: documents

ReportLab renders A5 quotation and invoice PDFs from immutable confirmed
versions. Noto Sans is embedded for naira and local language text. Invoices
refer to the exact quote version used when created. Logos are read only from
local `backend/assets/logos/` paths until private storage is added later.

Step 6 adds sign-in and access control before deployment.
See `../AGENTS.md` and `../docs/prompts/` for the step boundaries.
