import 'dart:io';

import 'package:artisan_quote/data/shared_input.dart';
import 'package:artisan_quote/main.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('shared input accepts audio and images and rejects incomplete data', () {
    expect(
      SharedInput.fromMap({'path': 'note.ogg', 'kind': 'audio'}).kind,
      SharedKind.audio,
    );
    expect(
      SharedInput.fromMap({'path': 'screen.png', 'kind': 'image'}).kind,
      SharedKind.image,
    );
    expect(
      SharedInput.fromMap({'path': 'file.pdf', 'kind': 'other'}).error,
      isNotNull,
    );
  });

  testWidgets('cold-start share waits for Home then opens recorded capture', (
    tester,
  ) async {
    const channel = MethodChannel('test/shared_input');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'getInitialSharedFile');
      return {'path': 'recording.ogg', 'kind': 'audio'};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final inbox = ShareInbox(channel: channel);
    await tester.pumpWidget(
      ArtisanQuoteApp(
        onboarded: true,
        saveOnboarding: () async {},
        shareInbox: inbox,
      ),
    );
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.text('Send am'),
      findsOneWidget,
      reason:
          '${tester.widgetList<Text>(find.byType(Text)).map((e) => e.data).toList()}',
    );
    await inbox.dispose();
  });

  testWidgets('cold-start screenshot opens existing Snap capture', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync(
      'artisan-share-test-',
    );
    final image = File('${directory.path}/screen.png');
    image.writeAsBytesSync(
      File('screenshots/partb-snap.png').readAsBytesSync(),
    );
    addTearDown(() {
      if (image.existsSync()) image.deleteSync();
      directory.deleteSync();
    });
    const channel = MethodChannel('test/shared_image');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => {'path': image.path, 'kind': 'image'},
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final inbox = ShareInbox(channel: channel);
    await tester.pumpWidget(
      ArtisanQuoteApp(
        onboarded: true,
        saveOnboarding: () async {},
        shareInbox: inbox,
      ),
    );
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Snap your price list'), findsOneWidget);
    expect(find.text('Make quote'), findsOneWidget);
    await inbox.dispose();
  });
}
