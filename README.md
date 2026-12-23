# Artisan quotation app (name to be decided)

Voice note, text or photo in; a professional quotation out.

    app/       Flutter app (Android first)
    backend/   Python FastAPI
    docs/      PRD, step prompts, review checklist, progress
    AGENTS.md  Rules Codex follows

## Workflow
1. Give Codex one prompt from `docs/prompts/`, in order.
2. Send its report and code for review (`docs/REVIEW_CHECKLIST.md`).
3. Fix, merge, then start the next step.

## Step 1: draft extraction API

From `backend/`, use Python 3.12:

```bash
python -m venv .venv
# Activate .venv for your shell, then:
python -m pip install -r requirements-dev.txt
python -m pytest -q
```

Set `GEMINI_API_KEY` in `backend/.env` or your environment and optionally
`GEMINI_MODEL` (`gemini-3.8-flash` by default). Keep the real key out of
`.env.example`. The local live check succeeded with
`GEMINI_MODEL=gemini-3.5-flash-lite`; structured output on the default model
timed out during this check. Then run:

```bash
python -m uvicorn draft_api.main:app --reload
curl -X POST http://127.0.0.1:8000/drafts -F "text=Mr A needs two cabinets at one million naira each, workmanship 400k, transport 100k"
curl -X POST http://127.0.0.1:8000/drafts -F "file=@sample.ogg"
```

The endpoint accepts one `text` field or one file. It returns extracted facts,
a calculated `total`, questions, and `ready`. A ready draft is still not a
confirmed quotation. The API accepts OGG, Opus, M4A, MP3, WAV, AAC, JPEG,
PNG, and WebP when the contents match the extension. No conversion is needed
for the provider's documented MIME types, but real WhatsApp Opus samples
still need device testing. The maximum is 15 MB per file or 5,000 text
characters.

## Step 2: quotes and revisions

Set `DATABASE_URL` in `backend/.env` to a PostgreSQL URL such as
`postgresql+psycopg://user:password@localhost:5432/artisan_quote`. Run
`python -m alembic upgrade head` from `backend/` before starting the API.
This step uses one development artisan; do not deploy it before Step 6 sign-in.

For local development, `backend/compose.yaml` starts PostgreSQL 17 on
`127.0.0.1:5433`. Set `POSTGRES_PASSWORD` in the ignored `backend/.env` and set
`DATABASE_URL` to
`postgresql+psycopg://artisan:YOUR_PASSWORD@127.0.0.1:5433/artisan_quote`.
Then run from `backend/`:

```bash
docker compose up -d db
python -m alembic upgrade head
python -m uvicorn draft_api.main:app --reload
```

`docker compose stop db` stops the database; `docker compose up -d db` starts
it again with the same data. Keep `backend/.env` private. The local database
is for development data only until sign-in is built.

For Neon, put the pooled PostgreSQL URL in `DATABASE_URL` and the direct URL
in `MIGRATION_DATABASE_URL`, both in the ignored `backend/.env`. The backend
uses the pooled connection for requests; Alembic uses the direct connection.
Keep both URLs server-side, never in Flutter. The local Docker URL can be kept
as `LOCAL_DATABASE_URL` for switching back. The current Neon database has
the project migrations through `0002_invoices`.

Neon Object Storage settings can also live in `backend/.env` as
`AWS_ENDPOINT_URL_S3`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, and
`AWS_REGION`. Storage is not used by the app yet. A read-only check found no
buckets at the configured endpoint, so a private bucket and its name still
need to be set up before uploads are implemented.

`POST /drafts` now stores a draft and returns its `id`. Correct it with
`PATCH /drafts/{id}` using JSON fields, or send one `text` or `file` form
field to answer a question by voice or text. Each form answer changes one
field and returns an old/new diff. Confirmation is explicit:

```bash
curl -X POST http://127.0.0.1:8000/quotes -H "Content-Type: application/json" -d '{"draft_id":"DRAFT_ID"}'
curl http://127.0.0.1:8000/quotes
curl http://127.0.0.1:8000/quotes/QUOTE_ID
curl -X POST http://127.0.0.1:8000/quotes/QUOTE_ID/revisions -F "text=make workmanship 400k"
curl -X POST http://127.0.0.1:8000/quotes/QUOTE_ID/revisions/REVISION_DRAFT_ID/confirm
curl -X PATCH http://127.0.0.1:8000/drafts/DRAFT_ID -F "text=Transport na 100k"
curl -X PATCH http://127.0.0.1:8000/quotes/QUOTE_ID/status -H "Content-Type: application/json" -d '{"status":"sent"}'
```

The revision response includes the requested field's old and new values. The
old quote version remains available. Questions block confirmation. Draft
responses have status `draft`; a confirmed quote has status `ready`. The app
sets `sent` when it opens the share sheet, which does not prove delivery.

## Step 3: PDF documents

After confirming a quote, download its current PDF at
`GET /quotes/{id}/pdf`, or a historical version at
`GET /quotes/{id}/versions/{version_id}/pdf`. Create an invoice with
`POST /quotes/{id}/invoice`; its response includes a `pdf_url`. Repeating the
POST for the same version returns the existing invoice. Invoices have no
payment link and stay tied to their source version.

The PDF includes business details from the artisan record. Until the profile
screen is built, the development artisan's business name and phone can be
entered directly in the database. To add a logo, set `logo_url` to a PNG or
JPEG path beneath `backend/assets/logos/` (for example,
`assets/logos/my-logo.png`). Missing or invalid logos are omitted.

ReportLab was chosen for its embedded TrueType support and tables that flow
onto new pages. Noto Sans is supplied by `fontpkg-noto-sans` under the SIL Open
Font License and embedded in each PDF. `pypdf` is used only by tests to inspect
the output. All PDF endpoints require the same development-artisan scope as
the quote routes; do not deploy before Step 6 sign-in.

For private evaluation samples, put each JSON and optional media file in a
folder outside version control, following `backend/samples/example.json`, then
run `python -m scripts.evaluate path/to/folder` from `backend/`. It prints
price and quantity capture rates by language without printing source content.

Dependencies: FastAPI serves multipart requests; Pydantic validates structured
output; `python-multipart` parses uploads; `google-genai` calls Gemini;
`python-dotenv` reads the ignored local key file; uvicorn
runs the service; pytest and httpx run the fake-extractor tests. See
`app/DESIGN.md`, `backend/DESIGN.md`, and `docs/COLOR_PALETTE.md` for design
notes. SQLAlchemy maps the database, Alembic runs schema migrations, and
psycopg connects to PostgreSQL. Tests use SQLite in memory and need no
database server.
