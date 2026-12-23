import 'package:artisan_quote/data/capture_device.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('report speech languages installed on this emulator', (
    tester,
  ) async {
    final device = PhoneCaptureDevice();
    final languages = await device.availableSpeechLanguages();
    // Language codes are public device capabilities; no user data is logged.
    // ignore: avoid_print
    print('TTS_LANGUAGES=${languages.join(',')}');
    expect(languages, isNotEmpty);
    await device.dispose();
  });
}
