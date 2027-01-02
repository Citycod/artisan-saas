import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:artisan_quote/data/capture_device.dart';
import 'package:artisan_quote/data/draft_api.dart';
import 'package:artisan_quote/navigation/capture_route_observer.dart';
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
  List<DraftItem> items = const [item],
  List<DraftQuestion> questions = const [],
  List<DraftQuestion> suggestions = const [],
  bool ready = true,
  int? statedTotal = 50000,
  List<String> unclear = const [],
}) => DraftData(
  id: 'draft-1',
  customerName: 'Ada',
  items: items,
  workmanship: null,
  transport: null,
  statedTotal: statedTotal,
  total: 50000,
  materialsAndFinish: const [],
  unclear: unclear,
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
  bool failAnswer = false;
  String? answeredField;
  Completer<int>? waitForConfirm;
  bool failCreate = false;
  UploadFailure? createFailure;
  Completer<DraftData>? waitForCreate;
  Map<String, dynamic>? lastPatch;
  @override
  Future<DraftData> createText(String text) async {
    creates++;
    if (createFailure != null) throw createFailure!;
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
  Future<DraftData> answerText(
    String id,
    String text, [
    String? questionField,
  ]) async {
    answers++;
    answeredField = questionField;
    if (failAnswer) throw const UnresolvedAnswer();
    return result;
  }

  @override
  Future<DraftData> answerFile(
    String id,
    String path, [
    String? questionField,
  ]) async {
    answeredField = questionField;
    if (failAnswer) throw const UnresolvedAnswer();
    return result;
  }

  @override
  Future<int> confirm(String id) async {
    confirms++;
    return waitForConfirm?.future ?? 42;
  }

  @override
  Future<QuoteConfirmation> confirmWithDetails(String id) async =>
      QuoteConfirmation(number: await confirm(id));
}

class FakeDevice implements CaptureDevice {
  final Stream<double> levels = const Stream<double>.empty();
  int starts = 0;
  int stops = 0;
  bool denyMic = false;
  String? lastPlayed;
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
  Future<void> play(String path) async {
    lastPlayed = path;
  }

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
    debugShowCheckedModeBanner: false,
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
  testWidgets('Check edits address, project title and item detail', (
    tester,
  ) async {
    final gateway = FakeGateway();
    await tester.pumpWidget(
      host(CheckScreen(draft: draft(), gateway: gateway, device: FakeDevice())),
    );
    await tester.ensureVisible(find.text('Customer address'));
    await tester.tap(find.text('Customer address'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '18 Cedar Lane, Enugu');
    await tester.ensureVisible(find.text('Save change'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save change'));
    await tester.pumpAndSettle();
    expect(gateway.lastPatch?['customer_address'], '18 Cedar Lane, Enugu');
    await tester.ensureVisible(find.text('Project title'));
    await tester.tap(find.text('Project title'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Study room furniture');
    await tester.ensureVisible(find.text('Save change'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save change'));
    await tester.pumpAndSettle();
    expect(gateway.lastPatch?['project_title'], 'Study room furniture');
    await tester.ensureVisible(find.text('Cabinet'));
    await tester.tap(find.text('Cabinet'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Item detail (optional)'),
      'Oak veneer with smooth corners',
    );
    await tester.ensureVisible(find.text('Save change'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save change'));
    await tester.pumpAndSettle();
    final items = gateway.lastPatch?['items'] as List;
    expect(items.single['detail'], 'Oak veneer with smooth corners');
  });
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

  testWidgets('failed Talk again keeps the saved recording', (tester) async {
    final device = FakeDevice()..denyMic = true;
    await tester.pumpWidget(
      host(
        HomeScreen(
          initialState: HomeVisualState.recorded,
          initialRecordingPath: 'saved.m4a',
          gateway: FakeGateway(),
          device: device,
        ),
      ),
    );
    await tester.tap(find.text('Talk again'));
    await tester.pump();
    expect(find.text('Send am'), findsOneWidget);
    expect(find.text('Hear am'), findsOneWidget);
    expect(find.textContaining('permission was refused'), findsOneWidget);
  });

  testWidgets('background and hidden route stop an active recording', (
    tester,
  ) async {
    final device = FakeDevice();
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        navigatorKey: navigator,
        navigatorObservers: [captureRouteObserver],
        home: HomeScreen(gateway: FakeGateway(), device: device),
      ),
    );
    await tester.tap(find.text('Tap to talk'));
    await advance(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await advance(tester);
    expect(device.stops, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await advance(tester);
    await tester.tap(find.text('Talk again'));
    await advance(tester);
    expect(device.starts, 2);
    expect(find.text('I dey hear you…'), findsOneWidget);
    navigator.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const Scaffold()),
    );
    await advance(tester);
    expect(device.stops, 2);
  });

  testWidgets('Check voice recording stops when app backgrounds', (
    tester,
  ) async {
    final device = FakeDevice();
    await tester.pumpWidget(
      host(CheckScreen(draft: draft(), gateway: FakeGateway(), device: device)),
    );
    await tester.ensureVisible(find.text('Change by voice'));
    await tester.tap(find.text('Change by voice'));
    await advance(tester);
    expect(device.starts, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await advance(tester);
    expect(device.stops, 1);
    expect(find.text('Retry voice change'), findsOneWidget);
  });

  testWidgets('Missing voice answer stops when app backgrounds', (
    tester,
  ) async {
    final device = FakeDevice();
    await tester.pumpWidget(
      host(
        MissingScreen(
          draft: draft(
            ready: false,
            questions: const [
              DraftQuestion(field: 'items', message: 'What work?'),
            ],
          ),
          gateway: FakeGateway(),
          device: device,
        ),
      ),
    );
    await tester.ensureVisible(find.text('Talk the answer'));
    await tester.tap(find.text('Talk the answer'));
    await advance(tester);
    expect(device.starts, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await advance(tester);
    expect(device.stops, 1);
    expect(find.text('Retry voice answer'), findsOneWidget);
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

  testWidgets('computed line total appears when extracted amount is null', (
    tester,
  ) async {
    const computed = DraftItem(
      description: 'Cabinet',
      quantity: '2',
      unit: 'piece',
      unitPrice: 25000,
      amount: null,
      lineTotal: 50000,
    );
    final data = draft(items: const [computed]);
    final gateway = FakeGateway();
    final device = FakeDevice();
    await tester.pumpWidget(
      host(HomeResultScreen(draft: data, gateway: gateway, device: device)),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('₦50,000'), findsWidgets);
    await tester.pumpWidget(
      host(CheckScreen(draft: data, gateway: gateway, device: device)),
    );
    expect(find.text('₦50,000'), findsWidgets);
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
    await tester.tap(find.text('Use calculated total'));
    await advance(tester);
    expect(gateway.lastPatch, {'stated_total': 50000});
    expect(gateway.confirms, 0);
  });

  testWidgets('mismatch asks for a choice without an unrelated answer form', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        MissingScreen(
          draft: draft(
            questions: const [
              DraftQuestion(field: 'stated_total', message: 'Totals differ'),
            ],
            ready: false,
            statedTotal: 60000,
          ),
          gateway: FakeGateway(),
          device: FakeDevice(),
        ),
      ),
    );
    expect(find.text('Use calculated total'), findsOneWidget);
    expect(find.text('Fix a price'), findsOneWidget);
    expect(find.textContaining('You said ₦60,000'), findsOneWidget);
    expect(find.textContaining('₦50,000'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Talk the answer'), findsNothing);
  });

  testWidgets('success offers the confirmed quote directly', (tester) async {
    await tester.pumpWidget(
      host(SuccessScreen(number: 42, quoteId: 'q-123', device: FakeDevice())),
    );
    expect(find.text('View and share quote'), findsOneWidget);
    expect(find.text('Quote #42'), findsOneWidget);
  });

  testWidgets('Fix a price chooses the second line', (tester) async {
    const second = DraftItem(
      description: 'Fittings',
      quantity: '1',
      unit: 'set',
      unitPrice: 10000,
      amount: 10000,
    );
    final gateway = FakeGateway();
    final data = draft(
      items: const [item, second],
      statedTotal: 60000,
      questions: const [
        DraftQuestion(field: 'stated_total', message: 'Totals differ'),
      ],
      ready: false,
    );
    await tester.pumpWidget(
      host(MissingScreen(draft: data, gateway: gateway, device: FakeDevice())),
    );
    await tester.tap(find.text('Fix a price'));
    await advance(tester);
    await tester.tap(find.text('Fittings'));
    await advance(tester);
    await tester.enterText(
      find.widgetWithText(TextField, 'Unit price'),
      '12 000',
    );
    await tester.tap(find.text('Save change'));
    await advance(tester);
    final items = gateway.lastPatch!['items'] as List;
    expect(items[0]['unit_price'], 50000);
    expect(items[1]['unit_price'], 12000);
    expect(items[1]['amount'], 10000);
  });

  testWidgets('money editor accepts grouping and rejects invalid input', (
    tester,
  ) async {
    final gateway = FakeGateway();
    await tester.pumpWidget(
      host(CheckScreen(draft: draft(), gateway: gateway, device: FakeDevice())),
    );
    await tester.tap(find.text('Workmanship'));
    await advance(tester);
    await tester.enterText(find.byType(TextField).last, '400.50');
    await tester.tap(find.text('Save change'));
    await tester.pump();
    expect(find.textContaining('whole-naira'), findsOneWidget);
    expect(gateway.lastPatch, isNull);
    await tester.enterText(find.byType(TextField).last, '400.000');
    await tester.tap(find.text('Save change'));
    await advance(tester);
    expect(gateway.lastPatch, {'workmanship': 400000});
  });

  testWidgets('Check shows quantity but hides raw extraction fields', (
    tester,
  ) async {
    final data = draft(
      items: const [
        DraftItem(
          description: 'Cabinet',
          quantity: '2',
          unit: 'pieces',
          unitPrice: 25000,
          amount: null,
          lineTotal: 50000,
        ),
      ],
    );
    await tester.pumpWidget(
      host(
        CheckScreen(draft: data, gateway: FakeGateway(), device: FakeDevice()),
      ),
    );
    expect(find.text('2 pieces'), findsOneWidget);
    expect(find.text('Original words'), findsNothing);
    expect(find.text('Unclear notes'), findsNothing);
    expect(find.text('Stated total'), findsNothing);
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
    expect(gateway.answers, 0);
    expect(gateway.lastPatch, {'customer_name': 'Ada'});
    expect(
      find.text('Check am well'),
      findsOneWidget,
      reason:
          '${tester.widgetList<Text>(find.byType(Text)).map((e) => e.data).toList()}',
    );
  });

  testWidgets('Missing job item sends text for the specific question', (
    tester,
  ) async {
    final gateway = FakeGateway();
    await tester.pumpWidget(
      host(
        MissingScreen(
          draft: draft(
            items: const [],
            questions: const [
              DraftQuestion(field: 'items', message: 'What is the work?'),
            ],
            ready: false,
          ),
          gateway: gateway,
          device: FakeDevice(),
        ),
      ),
    );
    await tester.enterText(
      find.byType(TextField),
      'Two wardrobes at fifty thousand each',
    );
    await tester.pump();
    await tester.ensureVisible(find.text('Save answer'));
    await tester.tap(find.text('Save answer'));
    await advance(tester);
    expect(gateway.answeredField, 'items');
    expect(find.text('Check am well'), findsOneWidget);
  });

  testWidgets('Missing customer explains that business name is separate', (
    tester,
  ) async {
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
    expect(
      find.textContaining('Your business name is saved separately'),
      findsOneWidget,
    );
    await tester.enterText(
      find.byType(TextField),
      'My business name is Ada Works',
    );
    await tester.pump();
    await tester.ensureVisible(find.text('Save answer'));
    await tester.tap(find.text('Save answer'));
    await advance(tester);
    expect(gateway.lastPatch, isNull);
    expect(find.text('My business name is Ada Works'), findsOneWidget);
    expect(
      find.textContaining('I could not place that answer'),
      findsOneWidget,
    );
  });

  testWidgets('a full job answer is not saved as a customer name', (
    tester,
  ) async {
    final gateway = FakeGateway();
    await tester.pumpWidget(
      host(
        MissingScreen(
          draft: draft(
            questions: const [
              DraftQuestion(field: 'customer_name', message: 'Customer name?'),
              DraftQuestion(field: 'items', message: 'What is the job?'),
            ],
            ready: false,
          ),
          gateway: gateway,
          device: FakeDevice(),
        ),
      ),
    );
    expect(find.text('2 answers left'), findsOneWidget);
    await tester.enterText(
      find.byType(TextField),
      'Build a website for Mr Bayo for 200000 naira',
    );
    await tester.pump();
    await tester.ensureVisible(find.text('Save answer'));
    await tester.tap(find.text('Save answer'));
    await advance(tester);
    expect(gateway.lastPatch, isNull);
    expect(gateway.answeredField, 'customer_name');
  });

  testWidgets('Typed missing price saves a grouped naira amount directly', (
    tester,
  ) async {
    final gateway = FakeGateway();
    await tester.pumpWidget(
      host(
        MissingScreen(
          draft: draft(
            questions: const [
              DraftQuestion(
                field: 'items.0.amount',
                message: 'How much is this item?',
              ),
            ],
            ready: false,
          ),
          gateway: gateway,
          device: FakeDevice(),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), '50 000');
    await tester.pump();
    await tester.ensureVisible(find.text('Save answer'));
    await tester.tap(find.text('Save answer'));
    await advance(tester);
    expect(gateway.answers, 0);
    expect((gateway.lastPatch!['items'] as List).first['amount'], 50000);
    expect(find.text('Check am well'), findsOneWidget);
  });

  testWidgets('Unrecognized answer stays visible and offers manual entry', (
    tester,
  ) async {
    final gateway = FakeGateway()..failAnswer = true;
    await tester.pumpWidget(
      host(
        MissingScreen(
          draft: draft(
            items: const [],
            questions: const [
              DraftQuestion(field: 'items', message: 'What is the work?'),
            ],
            ready: false,
          ),
          gateway: gateway,
          device: FakeDevice(),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'I sell furniture');
    await tester.pump();
    await tester.ensureVisible(find.text('Save answer'));
    await tester.tap(find.text('Save answer'));
    await advance(tester);
    expect(find.text('I sell furniture'), findsOneWidget);
    expect(
      find.text(
        'I could not place that answer. Try again or tap Fill am myself.',
      ),
      findsOneWidget,
    );
    expect(find.text('Fill am myself'), findsOneWidget);
  });

  testWidgets(
    'answered unclear note advances when next note takes same index',
    (tester) async {
      final gateway = FakeGateway()
        ..result = draft(
          questions: const [
            DraftQuestion(field: 'unclear.0', message: 'Clarify hosting cost'),
          ],
          unclear: const ['hosting cost'],
          ready: false,
        );
      await tester.pumpWidget(
        host(
          MissingScreen(
            draft: draft(
              questions: const [
                DraftQuestion(
                  field: 'unclear.0',
                  message: 'Clarify website work',
                ),
                DraftQuestion(
                  field: 'unclear.1',
                  message: 'Clarify hosting cost',
                ),
              ],
              unclear: const ['website work', 'hosting cost'],
              ready: false,
            ),
            gateway: gateway,
            device: FakeDevice(),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'Website costs 200000');
      await tester.pump();
      await tester.ensureVisible(find.text('Save answer'));
      await tester.tap(find.text('Save answer'));
      await advance(tester);
      expect(find.text('Clarify hosting cost'), findsOneWidget);
      expect(find.text('Website costs 200000'), findsNothing);
      expect(find.textContaining('I still need this answer'), findsNothing);
    },
  );

  testWidgets('Fill am myself adds an item when extraction found none', (
    tester,
  ) async {
    final gateway = FakeGateway();
    final data = draft(
      items: const [],
      questions: const [
        DraftQuestion(field: 'items', message: 'What is the work?'),
      ],
      ready: false,
    );
    await tester.pumpWidget(
      host(MissingScreen(draft: data, gateway: gateway, device: FakeDevice())),
    );
    await tester.tap(find.text('Fill am myself'));
    await advance(tester);
    await tester.enterText(
      find.widgetWithText(TextField, 'Description'),
      'Cabinet',
    );
    await tester.enterText(find.widgetWithText(TextField, 'Amount'), '50 000');
    await tester.tap(find.text('Save change'));
    await advance(tester);
    final items = gateway.lastPatch!['items'] as List;
    expect(items.single['description'], 'Cabinet');
    expect(items.single['amount'], 50000);
  });

  testWidgets('Fill am myself maps an unclear note to a field', (tester) async {
    final gateway = FakeGateway();
    final data = draft(
      unclear: const ['oak finish'],
      questions: const [
        DraftQuestion(field: 'unclear.0', message: 'Clarify oak finish'),
      ],
      ready: false,
    );
    await tester.pumpWidget(
      host(MissingScreen(draft: data, gateway: gateway, device: FakeDevice())),
    );
    await tester.tap(find.text('Fill am myself'));
    await advance(tester);
    await tester.drag(find.byType(ListView).last, const Offset(0, -260));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Materials and finish'));
    await advance(tester);
    await tester.enterText(find.byType(TextField).last, 'Oak finish');
    await tester.tap(find.text('Save change'));
    await advance(tester);
    expect(gateway.lastPatch!['unclear'], isEmpty);
    expect(gateway.lastPatch!['materials_and_finish'], ['Oak finish']);
  });

  testWidgets('Upload failed keeps retry job and retries', (tester) async {
    final gateway = FakeGateway()..failCreate = true;
    await tester.pumpWidget(
      host(
        UploadScreen(
          job: const UploadJob.file(
            'recording.m4a',
            deleteAfterSuccess: true,
            source: UploadSource.voice,
          ),
          gateway: gateway,
          device: FakeDevice(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Upload failed'), findsOneWidget);
    expect(find.text('Your recording is safe. Try again.'), findsOneWidget);
    gateway.failCreate = false;
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(gateway.creates, 2);
  });

  testWidgets('typed job failure keeps words and has no manual-entry promise', (
    tester,
  ) async {
    final gateway = FakeGateway()
      ..createFailure = const UploadFailure('extraction_bad_response');
    await tester.pumpWidget(
      host(
        UploadScreen(
          job: const UploadJob.text('Fictional plumbing job'),
          gateway: gateway,
          device: FakeDevice(),
        ),
      ),
    );
    await advance(tester);
    expect(find.text('Could not read the job'), findsOneWidget);
    expect(find.text('Your words are safe. Try again.'), findsOneWidget);
    expect(find.text('Fill am myself'), findsNothing);
    await tester.tap(find.text('Later'));
    await advance(tester);
    expect(find.byType(TypeScreen), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Fictional plumbing job',
    );
  });

  testWidgets('failure subtitle names recording or photo by source', (
    tester,
  ) async {
    final gateway = FakeGateway()
      ..createFailure = const UploadFailure('extraction_busy');
    await tester.pumpWidget(
      host(
        UploadScreen(
          key: const ValueKey('voice-failure'),
          job: const UploadJob.file(
            'fictional.m4a',
            source: UploadSource.voice,
          ),
          gateway: gateway,
          device: FakeDevice(),
        ),
      ),
    );
    await advance(tester);
    expect(find.text('Service busy'), findsOneWidget);
    expect(find.text('Your recording is safe. Try again.'), findsOneWidget);
    gateway.createFailure = const UploadFailure('extraction_configuration');
    await tester.pumpWidget(
      host(
        UploadScreen(
          key: const ValueKey('photo-failure'),
          job: const UploadJob.file('fictional.jpg'),
          gateway: gateway,
          device: FakeDevice(),
        ),
      ),
    );
    await advance(tester);
    expect(find.text('Quote service unavailable'), findsOneWidget);
    expect(find.text('Your photo is safe. Try again later.'), findsOneWidget);
    gateway.createFailure = const UploadFailure('daily_limit');
    await tester.pumpWidget(
      host(
        UploadScreen(
          key: const ValueKey('daily-failure'),
          job: const UploadJob.text('Fictional job'),
          gateway: gateway,
          device: FakeDevice(),
        ),
      ),
    );
    await advance(tester);
    expect(find.text('Daily limit reached. Try tomorrow.'), findsOneWidget);
    expect(find.text('Your words are safe.'), findsOneWidget);
  });

  testWidgets('voice with no extracted items keeps audio and offers recovery', (
    tester,
  ) async {
    final file = File(
      '${Directory.systemTemp.path}/artisan-voice-${DateTime.now().microsecondsSinceEpoch}.m4a',
    )..writeAsBytesSync([1, 2, 3]);
    addTearDown(() {
      if (file.existsSync()) file.deleteSync();
    });
    final gateway = FakeGateway()
      ..result = draft(
        items: const [],
        questions: const [
          DraftQuestion(
            field: 'items',
            message: 'Wetin be the work and the items?',
          ),
        ],
        ready: false,
      );
    final device = FakeDevice();
    var uploaded = false;
    await tester.pumpWidget(
      host(
        UploadScreen(
          job: UploadJob.file(
            file.path,
            deleteAfterSuccess: true,
            source: UploadSource.voice,
          ),
          gateway: gateway,
          device: device,
          onUploaded: () => uploaded = true,
        ),
      ),
    );
    await advance(tester);
    expect(find.text('Could not hear the job'), findsOneWidget);
    expect(find.byType(MissingScreen), findsNothing);
    expect(uploaded, isFalse);
    expect(file.existsSync(), isTrue);
    await tester.tap(find.text('Hear am'));
    await advance(tester);
    expect(device.lastPlayed, file.path);
    await tester.tap(find.text('Fill am myself'));
    await tester.runAsync(() async {
      for (var i = 0; i < 20 && file.existsSync(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await tester.pumpAndSettle();
    expect(uploaded, isTrue);
    expect(file.existsSync(), isFalse);
    expect(find.byType(MissingScreen), findsOneWidget);
  });

  testWidgets('Later after failure restores typed words and chosen photo', (
    tester,
  ) async {
    final gateway = FakeGateway()..failCreate = true;
    final device = FakeDevice();
    await tester.pumpWidget(
      host(
        UploadScreen(
          job: const UploadJob.text('Cabinet for Ada'),
          gateway: gateway,
          device: device,
        ),
      ),
    );
    await advance(tester);
    await tester.tap(find.text('Later'));
    await advance(tester);
    expect(find.byType(TypeScreen), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Cabinet for Ada',
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      host(
        UploadScreen(
          key: const ValueKey('photo-upload'),
          job: const UploadJob.file('screenshots/partb-snap.png'),
          gateway: gateway,
          device: device,
        ),
      ),
    );
    await advance(tester);
    await tester.tap(find.text('Later'));
    await advance(tester);
    expect(find.byType(SnapScreen), findsOneWidget);
    expect(find.text('Choose another'), findsOneWidget);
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
    final suggestedDraft = draft(
      suggestions: const [
        DraftQuestion(
          field: 'items',
          message: 'You can break down the lump sum.',
        ),
      ],
    );
    await capture(
      'check',
      CheckScreen(draft: suggestedDraft, gateway: gateway, device: device),
    );
    await tester.tap(find.text('Cabinet'));
    await advance(tester);
    await shot(tester, 'fix-line');
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    await capture(
      'check-suggestions',
      CheckScreen(
        key: const ValueKey('suggestions-capture'),
        draft: suggestedDraft,
        gateway: gateway,
        device: device,
      ),
    );
    await tester.drag(find.byType(ListView).first, const Offset(0, -300));
    await tester.pumpAndSettle();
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
    await capture(
      'success',
      SuccessScreen(number: 42, quoteId: 'q-123', device: device),
    );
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
