Read AGENTS.md and docs/PRD.md. Build STEP 2 ONLY: saving quotes and revisions.

- PostgreSQL, SQLAlchemy 2, Alembic migrations. Tables as in the PRD's "Main data".
- `POST /drafts` now stores the draft. `PATCH /drafts/{id}` corrects it and
  recalculates totals and questions.
- `PATCH /drafts/{id}` also accepts a voice or text answer (for example the
  missing transport price), handled like a revision: only that change.
- Quote status: draft, ready (confirmed), sent (set by the app on share).
- `POST /quotes` confirms a draft. Refuse while questions remain.
- `POST /quotes/{id}/revisions` takes voice or text ("make workmanship 400k")
  and returns a draft holding ONLY the requested change. Show old vs new. An
  unclear instruction becomes a question. Confirming creates the next version.
- `GET /quotes` and `GET /quotes/{id}` with version history.
- Quote numbers are unique per artisan, even with concurrent requests.
- Until step 6, use one development artisan behind a single function, so real
  sign-in replaces it in one place. Do not deploy before then.
- Tests: confirm blocked, revision changes nothing else, old version unchanged,
  totals, numbering, one artisan cannot read another's quote.
