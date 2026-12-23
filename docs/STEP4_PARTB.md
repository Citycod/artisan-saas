# Step 4 Part B: capture and check

## Run

From `app/`, run `flutter pub get` and `flutter run -d emulator-5554 --dart-define=API_BASE_URL=http://10.0.2.2:8000`. The default API URL for the Android emulator is the same, so the define can be omitted locally. Use an HTTPS API URL for profile and release builds. Android cleartext traffic is enabled only by the debug manifest. Start the backend separately on port 8000.

## Capture flow

Talk records AAC in a temporary `.m4a` file, shows mic amplitude in the orb, then offers playback, redo, or Send. Type sends text. Snap asks for camera permission when Camera is selected; Gallery and Screenshot open the system picker. Images are compressed to JPEG at up to 1800 pixels with quality 88 and EXIF removed. Working posts to `/drafts` and automatically opens Missing information or a receipt result. A failed upload shows **Upload failed** and retains the recording for retry. The recording is deleted after a successful draft upload.

The result receipt and Check screen use the backend's `total`. Check displays questions and suggestions separately. Questions disable **E correct**; suggestions do not. A stated total mismatch offers a patch to use the calculated total or an item price correction. **E correct** posts `{"draft_id": ...}` to `/quotes` and shows the returned quote number. There is no quote display or sharing screen in this step.

## New dependencies

| Package | Why |
| --- | --- |
| `record` | Record AAC audio and provide mic amplitude samples. |
| `audioplayers` | Play the local recording before upload. |
| `image_picker` | Open the system camera and gallery picker. |
| `flutter_image_compress` | Prepare readable JPEG uploads at a practical size without EXIF. |
| `permission_handler` | Request microphone and camera permissions only when tapped and handle refusal. |
| `path_provider` | Store capture files in the app temporary directory. |
| `http` | Send multipart and JSON requests to the existing backend API. |
| `flutter_tts` | Read the backend total through installed on-device voices. |
| `integration_test` (dev) | Check the actual TTS language list on the Android emulator. |

## Assumptions and limits

- The current backend is the contract: `/drafts`, `PATCH /drafts/{id}`, and `POST /quotes`; the app does no arithmetic and has no Gemini key.
- The backend is reachable from the emulator at `10.0.2.2`. A physical phone on the laptop's Wi-Fi can use the laptop's LAN IPv4 in a debug build through `--dart-define`; profile and release builds require HTTPS.
- The existing backend has no authentication yet. Sign-up and access control belong to Step 6.
- Quote display, My quotes, WhatsApp sharing and share into app belong to Step 5.
- Home's quotes panel is an empty state until Step 5. It contains no fake customer or price.
- Unit prices and amounts are editable. Money input accepts whole-naira grouping with spaces, commas or dots and shows an error for invalid input. Existing amounts are never cleared silently; the user can explicitly remove one. The backend returns each calculated `line_total` and the overall total.
- A text-to-speech voice is selected from the languages actually reported by the device, with English Nigeria preferred, then English UK, then English US. No Yoruba or Pidgin voice is assumed.

On the `Medium_Phone_API_37.0` emulator, the on-device integration test reported `en-NG`, `en-GB`, and `en-US`; it did not report a Yoruba or Pidgin locale. The full list is printed by `flutter test integration_test/tts_languages_test.dart -d emulator-5554 --reporter expanded`.

## Verification

Run `flutter test --reporter expanded` from `app/`. Captures from the widget test fixtures are linked in `app/screenshots/README.md`.
