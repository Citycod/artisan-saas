# Android releases and updates

The Android application ID is `com.citycod.artisanquote`. Keep using the existing
ignored `app/android/artisanquote-release.jks` and `app/android/key.properties`.
Back up both privately. Never commit their contents. The current signed local
candidate is `0.1.0+8`; the public tester download still points to `0.1.0+6`.
Increase the build number before the next release. A `flutter build apk` build
is not Shorebird-enabled.

## One-time Shorebird setup

Install the [Shorebird CLI](https://docs.shorebird.dev/getting-started/) on the
release computer, then run these commands in PowerShell:

```powershell
shorebird --version
shorebird doctor
shorebird login
cd C:\Users\user\Downloads\artisan-quote\artisan-quote\app
shorebird init
```

`shorebird login` needs the owner's Google or Microsoft browser sign-in.
`shorebird init` needs that authenticated account and creates `app/shorebird.yaml`
with a real Shorebird app ID. Commit that file and its `pubspec.yaml` asset entry.
Do not invent an app ID or run `shorebird init --force` later: that would detach
installed releases from their patches. `shorebird release`, `shorebird patch`,
and `shorebird preview` also need the owner's Shorebird login. `shorebird doctor`
does not need account access. Check `shorebird auth status` before publishing.

The Android release Gradle configuration already uses the existing signing key.
Check the package and signer on every APK with the Android SDK tools:

```powershell
$buildTools = Get-ChildItem "$env:ANDROID_HOME\build-tools" -Directory |
    Sort-Object Name -Descending | Select-Object -First 1
& "$($buildTools.FullName)\aapt.exe" dump badging .\build\app\outputs\flutter-apk\app-release.apk |
    Select-String '^(package:|application-label:)'
& "$($buildTools.FullName)\apksigner.bat" verify --print-certs .\build\app\outputs\flutter-apk\app-release.apk
```

## Ship a new tester APK

Run from `app/`, after `shorebird init` and login:

```powershell
shorebird release android --artifact apk --dart-define=API_BASE_URL=https://artisan-saas-n2og.onrender.com
```

Distribute **only the APK path printed by this command**. Shorebird patches do
not apply to an APK built separately with `flutter build apk`. Install that APK
on a phone and check sign-in, capture, PDF sharing, and the update prompt before
sending it to testers. Keep the same signing key for every new APK. Hosted
sign-in needs a working OTP sender: configure BulkSMS Nigeria for phone OTP.
Render Free blocks Gmail SMTP.

Put the published APK at an HTTPS download URL, then set these on the Render web
service and select **Save and deploy**:

```text
APP_LATEST_VERSION=0.1.0+6
APP_MINIMUM_VERSION=0.1.0+2
APP_APK_URL=https://github.com/Citycod/artisanpage/releases/download/v0.1.0-build6/app-release.apk
```

Until all three values are valid, `GET /app-version` returns 503 and the app
continues normally. With a newer APK, set `APP_LATEST_VERSION` to its version
and leave `APP_MINIMUM_VERSION` at the previous supported version for an
optional prompt. Raise the minimum only after the new APK works on real phones
and the older version can no longer use the API safely. A failed version check
never blocks the app. Shorebird patches do not change the APK version number.

## Patch an existing Shorebird release

Patch Dart-only changes that do not require new native code or permissions:

```powershell
cd C:\Users\user\Downloads\artisan-quote\artisan-quote\app
shorebird patch android --release-version=0.1.0+8 --track=staging --dart-define=API_BASE_URL=https://artisan-saas-n2og.onrender.com
shorebird preview --release-version=0.1.0+8 --track=staging
# After checking it on a real phone, replace 1 with the printed patch number:
shorebird patches set-track --release-version=0.1.0+8 --patch-number=<printed-patch-number> --track=stable
```

Use the same `--dart-define` as the release. Test the patch before promoting it
to stable. `shorebird preview` reinstalls the app and clears its local data;
use a disposable emulator or a device whose data you have backed up. A patch
downloads on one launch and runs on the next. A change to
Kotlin, Android permissions or resources, a native plugin, a new font family,
or the Flutter version needs a **new APK**: increase `version` in
`app/pubspec.yaml`, run `shorebird release android --artifact apk` again, and
update the server's version values. Shorebird's [release](https://docs.shorebird.dev/code-push/release/)
and [patch](https://docs.shorebird.dev/code-push/patch/) guides describe these
boundaries.

Before any Google Play release, review the APK download prompt and its link
against Play's current update and distribution rules. A Play build should use
the appropriate store update flow rather than assume a sideloaded APK link is
acceptable.
