import 'package:artisan_quote/data/app_version.dart';
import 'package:artisan_quote/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _FakeVersionGateway implements AppVersionGateway {
  _FakeVersionGateway(this.notice);
  final AppUpdateNotice? notice;
  Uri? opened;

  @override
  Future<AppUpdateNotice?> check() async => notice;

  @override
  Future<bool> open(Uri url) async {
    opened = url;
    return true;
  }

  @override
  void dispose() {}
}

void main() {
  test('version comparison includes Android build number', () {
    expect(compareAppVersions('0.1.0+2', '0.1.0+1'), greaterThan(0));
    expect(compareAppVersions('0.2.0+1', '0.1.9+99'), greaterThan(0));
    expect(compareAppVersions('0.1.0+1', '0.1.0+1'), 0);
    expect(() => compareAppVersions('bad', '0.1.0+1'), throwsFormatException);
  });

  test(
    'server chooses optional or required update, and failures do not block',
    () async {
      var status = 200;
      final client = MockClient(
        (_) async => http.Response(
          status == 200
              ? '{"latest_version":"0.2.0+3","minimum_version":"0.1.0+2",'
                    '"apk_url":"https://example.invalid/app.apk"}'
              : '{}',
          status,
        ),
      );
      var current = '0.1.0+2';
      final gateway = HttpAppVersionGateway(
        baseUri: Uri.parse('https://example.invalid'),
        client: client,
        installedVersion: () async => current,
      );
      expect((await gateway.check())?.required, isFalse);
      current = '0.1.0+1';
      expect((await gateway.check())?.required, isTrue);
      current = '0.2.0+3';
      expect(await gateway.check(), isNull);
      status = 503;
      expect(await gateway.check(), isNull);
      gateway.dispose();
    },
  );

  testWidgets('optional prompt opens link and can be dismissed', (
    tester,
  ) async {
    final gateway = _FakeVersionGateway(
      AppUpdateNotice(
        latestVersion: '0.2.0+3',
        apkUrl: Uri.parse('https://example.invalid/app.apk'),
        required: false,
      ),
    );
    await tester.pumpWidget(
      ArtisanQuoteApp(
        onboarded: true,
        saveOnboarding: () async {},
        versionGateway: gateway,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Update Artisan Quote'), findsOneWidget);
    expect(find.text('Later'), findsOneWidget);
    await tester.tap(find.text('Update'));
    await tester.pump();
    expect(gateway.opened.toString(), 'https://example.invalid/app.apk');
    await tester.pump(const Duration(milliseconds: 1200));
  });

  testWidgets('forced prompt cannot be dismissed by backdrop', (tester) async {
    final gateway = _FakeVersionGateway(
      AppUpdateNotice(
        latestVersion: '0.2.0+3',
        apkUrl: Uri.parse('https://example.invalid/app.apk'),
        required: true,
      ),
    );
    await tester.pumpWidget(
      ArtisanQuoteApp(
        onboarded: true,
        saveOnboarding: () async {},
        versionGateway: gateway,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Update Artisan Quote'), findsOneWidget);
    expect(find.text('Later'), findsNothing);
    await tester.tapAt(const Offset(5, 5));
    await tester.pump(const Duration(milliseconds: 1200));
    expect(find.text('Update Artisan Quote'), findsOneWidget);
  });

  testWidgets('failed update check leaves the app usable', (tester) async {
    await tester.pumpWidget(
      ArtisanQuoteApp(
        onboarded: true,
        saveOnboarding: () async {},
        versionGateway: _FakeVersionGateway(null),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1200));
    expect(find.text('Talk the job'), findsOneWidget);
    expect(find.text('Update Artisan Quote'), findsNothing);
  });
}
