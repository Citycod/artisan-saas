# Step 7: deployment and tester build

## Services and cost

The selected stack is Render in Ohio for the FastAPI service, with the existing Neon PostgreSQL and private object storage. Render's `0.5c-512mb` paid web plan is about US$7/month; the daily media purge cron has a US$1/month minimum. Neon, Gemini, traffic beyond included allowances, and BulkSMS Nigeria if enabled cost extra. Confirm prices before purchasing: [Render pricing](https://render.com/pricing), [cron billing](https://render.com/docs/cronjobs), [Neon plans](https://neon.com/docs/introduction/plans).

## Render configuration

`render.yaml` defines the web service and daily purge job. For the existing manually created service use Root Directory `backend`, Build `pip install -r requirements.txt`, Pre-deploy `alembic upgrade head`, Start `uvicorn draft_api.main:app --host 0.0.0.0 --port $PORT --no-access-log`, and Health Check `/health`. The release app uses HTTPS at `https://artisan-saas-n2og.onrender.com`.

Set `DATABASE_URL` to the Neon pooler URL, `MIGRATION_DATABASE_URL` to the direct URL, and configure `GEMINI_API_KEY`, `AUTH_SECRET`, `PUBLIC_BASE_URL=https://artisan-saas-n2og.onrender.com`, an email sender, `AWS_ENDPOINT_URL_S3`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_REGION=us-east-2`, and `AWS_S3_BUCKET`. `PUBLIC_BASE_URL` is used for password-reset links; set it in the existing manually created Render service's Environment, since `render.yaml` alone does not update that service. For Render Free email delivery use `EMAIL_DELIVERY_PROVIDER=mailjet`, `MAILJET_API_KEY`, `MAILJET_SECRET_KEY`, and a verified `MAILJET_FROM_EMAIL`; Gmail SMTP settings (`EMAIL_DELIVERY_PROVIDER=smtp`, `SMTP_USERNAME`, `SMTP_APP_PASSWORD`) work locally but Render Free blocks SMTP. Keep `APP_ENV=production`, `MAX_AI_CALLS_PER_DAY=40`, and `MAX_UPLOAD_BYTES_PER_DAY=157286400`. For phone OTP, add `BULKSMS_NIGERIA_API_TOKEN`, an approved `BULKSMS_NIGERIA_SENDER_ID` (maximum 11 characters), `SMS_DAILY_CAP_KOBO=20000` and `SMS_MAX_COST_KOBO=5000`, then set `PHONE_OTP_ENABLED=true`. These caps reserve at most ₦200 daily and ₦50 per SMS in the app; actual wallet charges follow the provider. Email registration remains available without a phone. Configure the `artisan-media-purge` cron at `0 3 * * *` UTC. Never put secrets in Dart defines or Git.

The previously shared Neon and object-storage credentials should be rotated before testers use the service. Render email delivery needs Mailjet API credentials and a verified sender address in Render Environment; the local `.env` is not uploaded. Production refuses to start without a real OTP sender.

## Privacy and limits

The artisan agrees before submitting any quote input. The app explains that voice notes, photos, typed words and customer details go to the server and Google Gemini. Uploaded audio and images are deleted after 30 days by default; the artisan may choose to keep them until manual deletion and can change this in Profile. Confirmed quotes remain after source media is deleted. Source links expire after five minutes and require the signed-in artisan. Support and deletion contact: `uplix28@gmail.com`.

The backend caps AI calls at 40 and uploaded input at 150 MiB per artisan per UTC day by default. It records usage before the external AI call, including attempts that may incur a charge despite failure.

## Backups

Neon's Free plan has a six-hour instant-restore history and no scheduled backups. Launch supports scheduled snapshots and up to seven days of history. Upgrade and enable daily snapshots before tester release, then restore a snapshot into a separate Neon branch to verify recovery. A fresh local PostgreSQL database migrated to `0007_media_and_limits`; a dump was restored into a second database and the revision, 15 public tables, and sample artisan matched. The separate Neon-branch restore remains pending.

## Android tester build

App name: **Artisan Quote**. Permanent application ID: `com.citycod.artisanquote`. The three onboarding photos and launcher icon are original project assets; the prior development photos were removed. Release signing uses ignored `app/android/key.properties` and `app/android/artisanquote-release.jks`. Back up both securely; losing the signing key prevents updates to installed APKs.

For the next tester APK, increase the build number in `app/pubspec.yaml`, sign in to Shorebird, then from
`app/` build with:

```powershell
shorebird release android --artifact apk --dart-define=API_BASE_URL=https://artisan-saas-n2og.onrender.com
```

Distribute only the APK path printed by Shorebird; a separate Flutter build cannot receive its patches. See `docs/RELEASING.md` for signing, version values and patch commands. Transfer it privately to an Android phone, allow installation from that source when prompted, then open Artisan Quote. Check sign-in, consent, recording, image picking, background stop, quote correction, PDF sharing to WhatsApp, and sharing audio or images back into the app. Check source review and deletion. These phone checks remain open.

## Tester download, 28 Dec 2026

The signed tester release is `0.1.0+6`. Its APK is published as a GitHub prerelease asset at `https://github.com/Citycod/artisanpage/releases/download/v0.1.0-build6/app-release.apk`, and the landing page points to it. Android reports package `com.citycod.artisanquote`, version code 6, and one valid signer. Real-phone validation remains pending.

## Local signed candidate, 29 Dec 2026

Shorebird `0.1.0+7` includes the missing-answer and business setup corrections. Its signed APK is at `app/build/app/outputs/flutter-apk/app-release.apk`. It installed over the emulator's prior signed app without clearing data and launched as version code 7. The landing page remains on version 6 while the new voice and sign-up flows await a real-phone check.

## Update and OTP verification, 27 Dec 2026

- `shorebird doctor`: no issues. Shorebird release `0.1.0+2` published successfully with Flutter 3.50.4 and the existing signing setup. The APK is at `app/build/app/outputs/flutter-apk/app-release.apk` (63.0 MB).
- Release `0.1.0+3` includes white labels on primary green actions and dark-screen choices. The signed APK installed over `0.1.0+2` on the emulator with data preserved, and the profile contrast was checked visually. Shorebird patch 2 was stable but the emulator returned no update, so the new APK was used.
- Release `0.1.0+4` adds 30 work choices on sign-up and stores a custom profession when Another work is selected. Flutter analysis reported no issues; 76 widget tests passed, including the 360×640, 1.3× text check.
- Release `0.1.0+5` also uses the saved business name on Home; long names truncate safely. A signed-in profile integration test confirms the greeting. Flutter analysis reported no issues; 78 widget tests passed. The signed APK installed over the emulator app with `versionCode=5`; the emulator showed email sign-in after restart, so a signed-in visual check of Home is pending.
- For the prior `0.1.0+2` release, Android SDK `aapt` reported package `com.citycod.artisanquote`, version code 2, version name `0.1.0`, and label `Artisan Quote`. `apksigner verify --verbose` reported one signer and valid v2 signing. The emulator package reports version code 3 after installing the new signed APK.
- Contrast fix checks: Flutter analysis reported `No issues found!`; the full suite passed 73 tests before the extra profile action assertions, and the updated auth suite passed 10 tests. The profile screen was visually checked on the emulator after installing version code 3.
- Backend: `80 passed, 2 warnings`; Flutter: `No issues found!` and `70 tests passed`. The BulkSMS sender test uses the documented top-level `status` field and bearer token.
- Phone OTP stays disabled until the account token and approved sender ID are saved in the server environment; the local `.env` has placeholders only. Email sign-up does not require a phone. A real SMS, an HTTPS APK download link, and real-phone checks remain.
- Flutter 3.50.4 warns that existing `flutter_image_compress_common` and `flutter_tts` plugins apply the Kotlin Gradle Plugin; review their updates before a future Flutter upgrade.

## Verification, 24 Dec 2026

- Backend SQLite suite: `79 passed, 2 warnings in 15.42s` after the Step 7 merge.
- Fresh local PostgreSQL migration to `0007_media_and_limits`, backend suite: `79 passed, 2 warnings in 19.89s`. A dump/restore check matched `0007_media_and_limits|15|1` in source and restored databases. Use `backend/scripts/verify_local_restore.py` to repeat this on disposable Docker PostgreSQL databases.
- Flutter analysis and widget suite passed after the merge: `No issues found!` and `65 tests passed`. The signed release APK built successfully at `app/build/app/outputs/flutter-apk/app-release.apk` (59.8 MB). Android reports `com.citycod.artisanquote` and `Artisan Quote`; `apksigner` verifies one v2 signer.
- Neon object storage was previously checked with a harmless private put, five-minute signed GET, and delete.
- After explicit user approval, the Neon migration to `0007_media_and_limits` succeeded; `alembic current` reports `0007_media_and_limits (head)`. Render `/health` responds successfully. Gmail OTP was verified from the laptop, including receipt of the email, but Render Free blocks outbound SMTP, so hosted sign-in remains unavailable. The Neon snapshot restore and real-phone flow have not been verified.
