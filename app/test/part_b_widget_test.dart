import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:artisan_quote/data/capture_device.dart';
import 'package:artisan_quote/data/draft_api.dart';
import 'package:artisan_quote/screens/home_screen.dart';
import 'package:artisan_quote/screens/review_screens.dart';
import 'package:artisan_quote/screens/type_snap_screens.dart';
import 'package:artisan_quote/screens/upload_flow.dart';
import 'package:artisan_quote/widgets/talk_orb.dart';
import 'package:artisan_quote/widgets/app_button.dart';
import 'package:artisan_quote/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const item = DraftItem(
  description: 'Cabinet',
  quantity: '1',
  unit: 'job',
  unitPrice: 50000,
  amount: 50000,
);
DraftData draft({
  List<DraftQuestion> questions = const [],
  List<DraftQuestion> suggestions = const [],
  bool ready = true,
  int? statedTotal = 50000,
}) => DraftData(
  id: 'draft-1',
  customerName: 'Ada',
  items: const [item],
  workmanship: null,
  transport: null,
  statedTotal: statedTotal,
  total: 50000,
  materialsAndFinish: const [],
  unclear: const [],
  transcript: 'Cabinet for Ada',
  questions: questions,
  suggestions: suggestions,
  ready: ready,
);

class FakeGateway implements DraftGateway {
  DraftData result = draft();
  int creates = 0;
  int confirms = 0;
  int answers = 0;
  Completer<int>? waitForConfirm;
  bool failCreate = false;
  Completer<DraftData>? waitForCreate;
  Map<String, dynamic>? lastPatch;
  @override
  Future<DraftData> createText(String text) async {
    creates++;
    if (failCreate) throw const UploadFailure();
    return waitForCreate?.future ?? result;
  }

  @override
  Future<DraftData> createFile(String path) => createText(path);
  @override
  Future<DraftData> patch(String id, Map<String, dynamic> fields) async {
    lastPatch = fields;
    return result;
  }

  @override
  Future<DraftData> answerText(String id, String text) async {
    answers++;
    return result;
  }

  @override
  Future<DraftData> answerFile(String id, String path) async => result;
  @override
  Future<int> confirm(String id) async {
    confirms++;
    return waitForConfirm?.future ?? 42;
  }
}

class FakeDevice implements CaptureDevice {
  final Stream<double> levels = const Stream<double>.empty();
  int starts = 0;
  int stops = 0;
  bool denyMic = false;
  @override
  Stream<double> get microphoneLevel => levels;
  @override
  Future<void> startRecording() async {
    starts++;
    if (denyMic) throw const CapturePermissionDenied('microphone');
  }

  @override
  Future<String?> stopRecording() async {
    stops++;
    return 'recording.m4a';
  }

  @override
  Future<void> play(String path) async {}
  @override
  Future<void> stopPlayback() async {}
  @override
  Future<String?> pickCamera() async => null;
  @override
  Future<String?> pickGallery() async => null;
  @override
  Future<void> speakTotal(int total) async {}
  @override
  Future<List<String>> availableSpeechLanguages() async => ['en-US'];
  @override
  Future<void> dispose() async {}
}

const screenshotKey = Key('screen');
Widget host(Widget screen, {bool small = false}) => RepaintBoundary(
  key: screenshotKey,
  child: MaterialApp(
    theme: AppTheme.light,
    builder: (context, child) => small
        ? MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          )
        : child!,
    home: screen,
  ),
);

Future<void> shot(WidgetTester tester, String name) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(screenshotKey),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('screenshots/partb-$name.png')
        .writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  setUpAll(() async {
    final fonts = FontLoader('Manrope')
      ..addFont(rootBundle.load('assets/fonts/Manrope.ttf'));
    await fonts.load();
    final fallback = FontLoader('NotoSans')
      ..addFont(rootBundle.load('assets/fonts/NotoSans.ttf'));
    await fallback.load();
    final flutterRoot = Platform.environment['FLUTTER_ROOT'];
    if (flutterRoot != null) {
      final iconFile = File(
        '$flutterRoot/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
      );
      if (await iconFile.exists()) {
        final data = await iconFile.readAsBytes();
        final icons = FontLoader('MaterialIcons')
          ..addFont(Future.value(data.buffer.asByteData()));
        await icons.load();
      }
    }
  });
  Future<void> advance(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  testWidgets('Home records, stops, and Send opens Working once', (
    tester,
  ) async {
    final gateway = FakeGateway()..waitForCreate = Completer<DraftData>();
    final device = FakeDevice();
    await tester.pumpWidget(host(HomeScreen(gateway: gateway, device: device)));
    await tester.tap(find.text('Tap to talk'));
    await advance(tester);
    expect(device.starts, 1);
    expect(tester.widget<TalkOrb>(find.byType(TalkOrb)).onTap, isNotNull);
    await tester.tap(find.text('Done'));
    await advance(tester);
    expect(device.stops, 1);
    expect(
      find.text('Hear am'),
      findsOneWidget,
      reason:
          '${tester.widgetList<Text>(find.byType(Text)).map((e) => e.data).toList()}',
    );
    await tester.tap(find.text('Send am'));
    await advance(tester);
    expect(find.text('I dey arrange am...'), findsOneWidget);
    expect(gateway.creates, 1);
    gateway.waitForCreate!.complete(draft());
    await tester.pump();
  });

  testWidgets('permission refusal stays on Home', (tester) async {
    final device = FakeDevice()..denyMic = true;
    await tester.pumpWidget(
      host(HomeScreen(gateway: FakeGateway(), device: device)),
    );
    await tester.tap(find.text('Tap to talk'));
    await tester.pump();
    expect(find.text('Talk the job'), findsOneWidget);
    expect(find.textContaining('permission was refused'), findsOneWidget);
  });

  testWidgets('Check shows suggestions and can confirm despite them', (
    tester,
  ) async {
    final gateway = FakeGateway();
    final data = draft(
      suggestions: const [
        DraftQuestion(field: 'items', message: 'Break down if you can'),
      ],
    );
    await tester.pumpWidget(
      host(CheckScreen(draft: data, gateway: gateway, device: FakeDevice())),
    );
    await tester.scrollUntilVisible(
      find.text('Break down if you can'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Break down if you can'), findsOneWidget);
    await tester.tap(find.text('E correct'));
    await advance(tester);
    expect(gateway.confirms, 1);
    expect(find.text('Quote #42'), findsOneWidget);
  });

  testWidgets('ready draft receipt uses backend total before Check', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        HomeResultScreen(
          draft: draft(),
          gateway: FakeGateway(),
          device: FakeDevice(),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('₦50,000'), findsWidgets);
    expect(find.text('Not saved yet'), findsOneWidget);
    expect(find.text('Check am'), findsOneWidget);
  });

  testWidgets('E correct ignores a second tap while confirmation is pending', (
    tester,
  ) async {
    final gateway = FakeGateway()..waitForConfirm = Completer<int>();
    await tester.pumpWidget(
      host(CheckScreen(draft: draft(), gateway: gateway, device: FakeDevice())),
    );
    await tester.tap(find.text('E correct'));
    await tester.tap(find.text('E correct'));
    await tester.pump();
    expect(gateway.confirms, 1);
    gateway.waitForConfirm!.complete(42);
    await advance(tester);
    expect(find.text('Quote #42'), findsOneWidget);
  });

  testWidgets('questions block confirm; mismatch offers calculated total', (
    tester,
  ) async {
    final gateway = FakeGateway();
    final data = draft(
      questions: const [
        DraftQuestion(field: 'stated_total', message: 'Totals differ'),
      ],
      ready: false,
      statedTotal: 60000,
    );
    await tester.pumpWidget(
      host(CheckScreen(draft: data, gateway: gateway, device: FakeDevice())),
    );
    await tester.scrollUntilVisible(
      find.text('Use calculated total'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Fix a price'), findsOneWidget);
    await tester.tap(find.text('Use calculated total'));
    await advance(tester);
    expect(gateway.lastPatch, {'stated_total': 50000});
    expect(gateway.confirms, 0);
  });

  testWidgets('Missing submits answer and opens Check', (tester) async {
    final gateway = FakeGateway();
    await tester.pumpWidget(
      host(
        MissingScreen(
          draft: draft(
            questions: const [
              DraftQuestion(
                field: 'customer_name',
                message: 'Who is the customer?',
              ),
            ],
            ready: false,
          ),
          gateway: gateway,
          device: FakeDevice(),
        ),
      ),
    );
    expect(find.text('Who is the customer?'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Ada');
    await tester.pump();
    expect(
      tester
          .widget<AppButton>(find.widgetWithText(AppButton, 'Save answer'))
          .onPressed,
      isNotNull,
    );
    await tester.ensureVisible(find.text('Save answer'));
    await tester.tap(find.text('Save answer'));
    await advance(tester);
    expect(gateway.answers, 1);
    expect(
      find.text('Check am well'),
      findsOneWidget,
      reason:
          '${tester.widgetList<Text>(find.byType(Text)).map((e) => e.data).toList()}',
    );
  });

  testWidgets('Upload failed keeps retry job and retries', (tester) async {
    final gateway = FakeGateway()..failCreate = true;
    await tester.pumpWidget(
      host(
        UploadScreen(
          job: const UploadJob.file('recording.m4a', deleteAfterSuccess: true),
          gateway: gateway,
          device: FakeDevice(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Upload failed'), findsOneWidget);
    expect(find.textContaining('file dey safe'), findsOneWidget);
    gateway.failCreate = false;
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(gateway.creates, 2);
  });

  testWidgets('Part B screens fit 360x640 at 1.3x', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final gateway = FakeGateway();
    final device = FakeDevice();
    for (final screen in <Widget>[
      TypeScreen(gateway: gateway, device: device),
      SnapScreen(gateway: gateway, device: device),
      HomeResultScreen(draft: draft(), gateway: gateway, device: device),
      CheckScreen(draft: draft(), gateway: gateway, device: device),
      MissingScreen(
        draft: draft(
          questions: const [
            DraftQuestion(field: 'x', message: 'What is missing?'),
          ],
          ready: false,
        ),
        gateway: gateway,
        device: device,
      ),
      const SuccessScreen(number: 42),
    ]) {
      await tester.pumpWidget(host(screen, small: true));
      await tester.pump();
      expect(
        tester.takeException(),
        isNull,
        reason: '${screen.runtimeType} overflowed',
      );
    }
  });

  testWidgets('screenshots for every Part B screen', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final gateway = FakeGateway();
    final device = FakeDevice();
    Future<void> capture(String name, Widget screen) async {
      await tester.pumpWidget(host(screen));
      await tester.pump();
      await shot(tester, name);
    }

    await capture('home', HomeScreen(gateway: gateway, device: device));
    await capture(
      'home-listening',
      HomeScreen(
        key: const ValueKey('listening-capture'),
        initialState: HomeVisualState.listening,
        gateway: gateway,
        device: device,
      ),
    );
    await capture(
      'home-recorded',
      HomeScreen(
        key: const ValueKey('recorded-capture'),
        initialState: HomeVisualState.recorded,
        gateway: gateway,
        device: device,
      ),
    );
    await tester.pumpWidget(
      host(HomeResultScreen(draft: draft(), gateway: gateway, device: device)),
    );
    await tester.pump(const Duration(seconds: 2));
    await shot(tester, 'home-result');
    await capture('type', TypeScreen(gateway: gateway, device: device));
    await capture('snap', SnapScreen(gateway: gateway, device: device));
    await capture(
      'check',
      CheckScreen(
        draft: draft(
          suggestions: const [
            DraftQuestion(
              field: 'items',
              message: 'You can break down the lump sum.',
            ),
          ],
        ),
        gateway: gateway,
        device: device,
      ),
    );
    await tester.tap(find.text('Cabinet'));
    await advance(tester);
    await shot(tester, 'fix-line');
    await tester.tapAt(const Offset(5, 100));
    await advance(tester);
    await tester.scrollUntilVisible(
      find.text('You can break down the lump sum.'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await shot(tester, 'check-suggestions');
    await capture(
      'missing',
      MissingScreen(
        draft: draft(
          questions: const [
            DraftQuestion(
              field: 'customer_name',
              message: 'Who is the customer?',
            ),
          ],
          ready: false,
        ),
        gateway: gateway,
        device: device,
      ),
    );
    await capture(
      'missing-mismatch',
      MissingScreen(
        key: const ValueKey('mismatch-capture'),
        draft: draft(
          questions: const [
            DraftQuestion(
              field: 'stated_total',
              message: 'The totals differ. Which one is correct?',
            ),
          ],
          ready: false,
          statedTotal: 60000,
        ),
        gateway: gateway,
        device: device,
      ),
    );
    await capture('success', const SuccessScreen(number: 42));
    gateway.waitForCreate = Completer<DraftData>();
    await capture(
      'working',
      UploadScreen(
        job: const UploadJob.text('Job description'),
        gateway: gateway,
        device: device,
      ),
    );
    gateway.waitForCreate!.completeError(const UploadFailure());
    await tester.pump();
    await tester.pump();
    await shot(tester, 'upload-failed');
  });
}
