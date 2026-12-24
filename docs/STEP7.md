# Step 7: deployment and tester build

## Services and cost

The selected stack is Render in Ohio for the FastAPI service, with the existing Neon PostgreSQL and private object storage. Render's `0.5c-512mb` paid web plan is about US$7/month; the daily media purge cron has a US$1/month minimum. Neon, Gemini, traffic beyond included allowances, and BulkSMS Nigeria if enabled cost extra. Confirm prices before purchasing: [Render pricing](https://render.com/pricing), [cron billing](https://render.com/docs/cronjobs), [Neon plans](https://neon.com/docs/introduction/plans).

## Render configuration

`render.yaml` defines the web service and daily purge job. For the existing manually created service use Root Directory `backend`, Build `pip install -r requirements.txt`, Pre-deploy `alembic upgrade head`, Start `uvicorn draft_api.main:app --host 0.0.0.0 --port $PORT --no-access-log`, and Health Check `/health`. The release app uses HTTPS at `https://artisan-saas-n2og.onrender.com`.

Set `DATABASE_URL` to the Neon pooler URL, `MIGRATION_DATABASE_URL` to the direct URL, and configure `GEMINI_API_KEY`, `AUTH_SECRET`, `SMTP_USERNAME`, `SMTP_APP_PASSWORD`, `AWS_ENDPOINT_URL_S3`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_REGION=us-east-2`, and `AWS_S3_BUCKET`. Keep `APP_ENV=production`, `PHONE_OTP_ENABLED=false`, `MAX_AI_CALLS_PER_DAY=40`, and `MAX_UPLOAD_BYTES_PER_DAY=157286400`. After funding BulkSMS Nigeria, add its token, sender ID and SMS budget, then set `PHONE_OTP_ENABLED=true`. Configure the `artisan-media-purge` cron at `0 3 * * *` UTC. Never put secrets in Dart defines or Git.

The previously shared Neon and object-storage credentials should be rotated before testers use the service. Gmail delivery needs a Google app password in Render Environment; the local `.env` is not uploaded. Production refuses to start without a real OTP sender.

## Privacy and limits

The artisan agrees before submitting any quote input. The app explains that voice notes, photos, typed words and customer details go to the server and Google Gemini. Uploaded audio and images are deleted after 30 days by default; the artisan may choose to keep them until manual deletion and can change this in Profile. Confirmed quotes remain after source media is deleted. Source links expire after five minutes and require the signed-in artisan. Support and deletion contact: `uplix28@gmail.com`.

The backend caps AI calls at 40 and uploaded input at 150 MiB per artisan per UTC day by default. It records usage before the external AI call, including attempts that may incur a charge despite failure.

## Backups

Neon's Free plan has a six-hour instant-restore history and no scheduled backups. Launch supports scheduled snapshots and up to seven days of history. Upgrade and enable daily snapshots before tester release, then restore a snapshot into a separate Neon branch to verify recovery. A fresh local PostgreSQL database migrated to `0007_media_and_limits`; a dump was restored into a second database and the revision, 15 public tables, and sample artisan matched. The separate Neon-branch restore remains pending.

## Android tester build

App name: **Artisan Quote**. Permanent application ID: `com.citycod.artisanquote`. The three onboarding photos and launcher icon are original project assets; the prior development photos were removed. Release signing uses ignored `app/android/key.properties` and `app/android/artisanquote-release.jks`. Back up both securely; losing the signing key prevents updates to installed APKs.

From `app/`, build with:

```powershell
& 'C:\Users\user\scoop\apps\flutter\current\bin\flutter.bat' build apk --release --dart-define=API_BASE_URL=https://artisan-saas-n2og.onrender.com
```

The output is `app/build/app/outputs/flutter-apk/app-release.apk`. Transfer it privately to an Android phone, allow installation from that source when prompted, then open Artisan Quote. Check Gmail OTP delivery after SMTP is configured, consent, recording, image picking, background stop, quote correction, PDF sharing to WhatsApp, and sharing audio or images back into the app. Check source review and deletion. These phone checks remain open.

## Verification, 24 Dec 2026

- Backend SQLite suite: `79 passed, 2 warnings in 15.42s` after the Step 7 merge.
- Fresh local PostgreSQL migration to `0007_media_and_limits`, backend suite: `79 passed, 2 warnings in 19.89s`. A dump/restore check matched `0007_media_and_limits|15|1` in source and restored databases. Use `backend/scripts/verify_local_restore.py` to repeat this on disposable Docker PostgreSQL databases.
- Flutter analysis and widget suite passed after the merge: `No issues found!` and `65 tests passed`. The signed release APK built successfully at `app/build/app/outputs/flutter-apk/app-release.apk` (59.8 MB). Android reports `com.citycod.artisanquote` and `Artisan Quote`; `apksigner` verifies one v2 signer.
- Neon object storage was previously checked with a harmless private put, five-minute signed GET, and delete.
- After explicit user approval, the Neon migration to `0007_media_and_limits` succeeded; `alembic current` reports `0007_media_and_limits (head)`. Live email OTP still needs `SMTP_APP_PASSWORD` in Render Environment. The Render deployment, Neon snapshot restore and real-phone flow have not been verified.
