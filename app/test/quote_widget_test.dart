import 'dart:async';

import 'package:artisan_quote/data/draft_api.dart';
import 'package:artisan_quote/data/quote_api.dart';
import 'package:artisan_quote/screens/quote_screens.dart';
import 'package:artisan_quote/theme/app_colors.dart';
import 'package:artisan_quote/theme/app_theme.dart';
import 'package:artisan_quote/widgets/app_button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'part_b_widget_test.dart' show FakeDevice;
import 'quote_api_test.dart' show quoteJson;

class FakeQuotes extends QuoteGateway {
  QuoteData quote = QuoteData.fromJson(quoteJson());
  bool failList = false;
  bool emptyList = false;
  int marks = 0;
  int confirms = 0;
  int voiceRevisions = 0;
  int invoices = 0;
  int reports = 0;
  UploadFailure? revisionFailure;
  UploadFailure? answerFailure;
  Completer<QuoteData>? waitForConfirm;
  @override
  Future<List<QuoteData>> list() async {
    if (failList) throw const QuoteFailure();
    return emptyList ? [] : [quote];
  }

  @override
  Future<QuoteData> get(String id) async => quote;
  @override
  Future<QuoteData> markSent(String id) async {
    marks++;
    return quote = QuoteData.fromJson({...quoteJson(), 'status': 'sent'});
  }

  @override
  Future<List<int>> quotePdf(String id, {String? versionId}) async =>
      '%PDF-test'.codeUnits;
  @override
  Future<InvoiceData> makeInvoice(String id) async {
    invoices++;
    return const InvoiceData(number: 'INV-0012-V1', pdfUrl: '/invoice.pdf');
  }

  @override
  Future<List<int>> invoicePdf(String pdfUrl) async => '%PDF-invoice'.codeUnits;
  @override
  Future<DraftData> reviseFile(String id, String path) async {
    voiceRevisions++;
    if (revisionFailure != null) throw revisionFailure!;
    return const DraftData(
      id: 'draft-2',
      customerName: 'Amina',
      items: [],
      workmanship: 70000,
      transport: null,
      statedTotal: null,
      total: 570000,
      materialsAndFinish: [],
      unclear: [],
      transcript: null,
      questions: [],
      suggestions: [],
      ready: true,
      changes: [
        DraftChange(field: 'workmanship', oldValue: 80000, newValue: 70000),
      ],
    );
  }

  @override
  Future<DraftData> reviseText(String id, String text) =>
      reviseFile(id, 'typed instruction');

  @override
  Future<DraftData> answerRevisionText(String draftId, String text) async {
    if (answerFailure != null) throw answerFailure!;
    return reviseFile(draftId, text);
  }

  @override
  Future<QuoteData> confirmRevision(String id, String draftId) async {
    confirms++;
    return waitForConfirm?.future ?? quote;
  }

  @override
  Future<String> reportWrongQuote(
    String id,
    String input,
    String correction,
  ) async {
    reports++;
    return 'report-1';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeSharer implements PdfSharer {
  int shares = 0;
  @override
  Future<void> share(List<int> bytes, String filename) async {
    shares++;
    expect(bytes.take(4), '%PDF'.codeUnits);
    expect(filename, contains('.pdf'));
  }
}

Widget host(Widget child) => MaterialApp(theme: AppTheme.light, home: child);

void main() {
  testWidgets('My quotes loads real cards and opens quote', (tester) async {
    final api = FakeQuotes();
    await tester.pumpWidget(
      host(
        MyQuotesScreen(
          gateway: api,
          device: FakeDevice(),
          sharer: FakeSharer(),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Amina'), findsOneWidget);
    expect(find.text('₦580,000'), findsOneWidget);
    await tester.tap(find.text('Amina'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Quote Q-0012'), findsOneWidget);
    expect(find.text('Materials and finish: Oak finish'), findsOneWidget);
  });

  testWidgets('list error has retry and customer search filters', (
    tester,
  ) async {
    final api = FakeQuotes()..failList = true;
    await tester.pumpWidget(
      host(
        MyQuotesScreen(
          gateway: api,
          device: FakeDevice(),
          sharer: FakeSharer(),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Could not load quotes.'), findsOneWidget);
    api.failList = false;
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(find.text('Amina'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).style?.color,
      AppColors.ink,
    );
    await tester.enterText(find.byType(TextField), 'Nobody');
    await tester.pump();
    expect(find.text('No matching customer.'), findsOneWidget);
  });

  testWidgets('empty quote list has a clear empty state', (tester) async {
    final api = FakeQuotes()..emptyList = true;
    await tester.pumpWidget(
      host(
        MyQuotesScreen(
          gateway: api,
          device: FakeDevice(),
          sharer: FakeSharer(),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('No quotes yet.'), findsOneWidget);
  });

  testWidgets('share sheet alone never marks sent', (tester) async {
    final api = FakeQuotes();
    final sharer = FakeSharer();
    await tester.pumpWidget(
      host(
        QuoteScreen(
          quoteId: api.quote.id,
          gateway: api,
          device: FakeDevice(),
          sharer: sharer,
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Send on WhatsApp'));
    await tester.pump();
    expect(sharer.shares, 1);
    expect(api.marks, 0);
    await tester.tap(find.text('Not yet'));
    await tester.pump();
    expect(api.marks, 0);
    await tester.tap(find.text('Send on WhatsApp'));
    await tester.pump();
    await tester.tap(find.text('Yes, mark sent'));
    await tester.pump();
    expect(api.marks, 1);
  });

  testWidgets('invoice is created and shared before sent confirmation', (
    tester,
  ) async {
    final api = FakeQuotes();
    final sharer = FakeSharer();
    await tester.pumpWidget(
      host(
        QuoteScreen(
          quoteId: api.quote.id,
          gateway: api,
          device: FakeDevice(),
          sharer: sharer,
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Make an invoice'));
    await tester.pump();
    expect(api.invoices, 1);
    expect(sharer.shares, 1);
    expect(api.marks, 0);
  });

  testWidgets('voice revision opens old versus new review', (tester) async {
    final api = FakeQuotes();
    final device = FakeDevice();
    await tester.pumpWidget(
      host(ReviseScreen(quote: api.quote, gateway: api, device: device)),
    );
    await tester.tap(find.text('Talk the change'));
    await tester.pump();
    expect(device.starts, 1);
    await tester.tap(find.text('Stop and check'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(api.voiceRevisions, 1);
    expect(
      find.text('Check the change'),
      findsOneWidget,
      reason:
          '${tester.widgetList<Text>(find.byType(Text)).map((e) => e.data).toList()}',
    );
    expect(
      find.text('₦80,000'),
      findsOneWidget,
      reason:
          '${tester.widgetList<Text>(find.byType(Text)).map((e) => e.data).toList()}',
    );
    expect(find.text('₦70,000'), findsOneWidget);
  });

  testWidgets('recording a revision stops when app backgrounds', (
    tester,
  ) async {
    final api = FakeQuotes();
    final device = FakeDevice();
    await tester.pumpWidget(
      host(ReviseScreen(quote: api.quote, gateway: api, device: device)),
    );
    await tester.tap(find.text('Talk the change'));
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(device.stops, 1);
    expect(find.text('Retry voice change'), findsOneWidget);
  });

  testWidgets('wrong quote report saves only after agreement', (tester) async {
    final api = FakeQuotes();
    await tester.pumpWidget(
      host(ReportWrongQuoteScreen(quote: api.quote, gateway: api)),
    );
    for (final field in tester.widgetList<TextField>(find.byType(TextField))) {
      expect(field.style?.color, AppColors.ink);
    }
    await tester.enterText(find.byType(TextField).first, 'I said oak');
    await tester.enterText(find.byType(TextField).last, 'Oak cabinets');
    await tester.pump();
    expect(
      tester
          .widget<AppButton>(find.widgetWithText(AppButton, 'Send report'))
          .onPressed,
      isNull,
    );
    expect(api.reports, 0);
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.ensureVisible(find.text('Send report'));
    await tester.tap(find.text('Send report'));
    await tester.pump();
    expect(api.reports, 0);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(api.reports, 0);
    await tester.tap(find.text('Send report'));
    await tester.pump();
    await tester.tap(find.text('I agree, send'));
    await tester.pump();
    expect(api.reports, 1);
    expect(find.text('Report saved'), findsOneWidget);
  });

  testWidgets('typed revision opens review before confirmation', (
    tester,
  ) async {
    final api = FakeQuotes();
    await tester.pumpWidget(
      host(ReviseScreen(quote: api.quote, gateway: api, device: FakeDevice())),
    );
    expect(
      tester.widget<TextField>(find.byType(TextField)).style?.color,
      AppColors.ink,
    );
    await tester.enterText(find.byType(TextField), 'Make workmanship 70 000');
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Make workmanship 70 000',
    );
    await tester.pump();
    expect(
      tester
          .widget<AppButton>(find.widgetWithText(AppButton, 'Check the change'))
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.text('Check the change'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(api.voiceRevisions, 1);
    expect(find.text('Make workmanship 70 000'), findsWidgets);
    expect(
      find.text('₦80,000'),
      findsOneWidget,
      reason:
          '${tester.widgetList<Text>(find.byType(Text)).map((e) => e.data).toList()}',
    );
    expect(api.confirms, 0);
  });

  testWidgets('revision entry shows the shared busy message for typed words', (
    tester,
  ) async {
    final api = FakeQuotes()
      ..revisionFailure = const UploadFailure('extraction_busy');
    await tester.pumpWidget(
      host(ReviseScreen(quote: api.quote, gateway: api, device: FakeDevice())),
    );
    await tester.enterText(find.byType(TextField), 'Fictional change');
    await tester.pump();
    await tester.tap(find.text('Check the change'));
    await tester.pump();
    expect(
      find.text('Service busy. Your words are safe. Try again.'),
      findsOneWidget,
    );
  });

  testWidgets('revision review shows the shared bad-response message', (
    tester,
  ) async {
    final api = FakeQuotes()
      ..answerFailure = const UploadFailure('extraction_bad_response');
    const data = DraftData(
      id: 'draft-2',
      customerName: 'Fictional customer',
      items: [],
      workmanship: null,
      transport: null,
      statedTotal: null,
      total: null,
      materialsAndFinish: [],
      unclear: [],
      transcript: null,
      questions: [DraftQuestion(field: 'items', message: 'What item?')],
      suggestions: [],
      ready: false,
    );
    await tester.pumpWidget(
      host(
        RevisionReviewScreen(
          quote: api.quote,
          draft: data,
          gateway: api,
          device: FakeDevice(),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Fictional answer');
    await tester.pump();
    await tester.tap(find.text('Save answer'));
    await tester.pump();
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(
      find.text('Could not read the job. Your words are safe. Try again.'),
      findsOneWidget,
      reason: '${tester.widgetList<Text>(find.byType(Text)).map((text) => text.data).toList()}',
    );
  });

  testWidgets('revision review shows old and new and blocks double confirm', (
    tester,
  ) async {
    final api = FakeQuotes()..waitForConfirm = Completer<QuoteData>();
    const draft = DraftData(
      id: 'draft-2',
      customerName: 'Amina',
      items: [],
      workmanship: 70000,
      transport: null,
      statedTotal: null,
      total: 570000,
      materialsAndFinish: [],
      unclear: [],
      transcript: null,
      questions: [],
      suggestions: [],
      ready: true,
      changes: [
        DraftChange(field: 'workmanship', oldValue: 80000, newValue: 70000),
      ],
    );
    await tester.pumpWidget(
      host(
        RevisionReviewScreen(
          quote: api.quote,
          draft: draft,
          gateway: api,
          device: FakeDevice(),
        ),
      ),
    );
    expect(find.text('₦80,000'), findsOneWidget);
    expect(find.text('₦70,000'), findsOneWidget);
    await tester.tap(find.text('E correct'));
    await tester.pump();
    await tester.tap(find.text('E correct'));
    await tester.pump();
    expect(api.confirms, 1);
    api.waitForConfirm!.complete(api.quote);
    await tester.pump();
  });

  testWidgets('quote and list fit 360x640 at 1.3x text', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final api = FakeQuotes();
    Widget scaled(Widget child) => MaterialApp(
      theme: AppTheme.light,
      builder: (context, inner) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(1.3)),
        child: inner!,
      ),
      home: child,
    );
    await tester.pumpWidget(
      scaled(
        MyQuotesScreen(
          gateway: api,
          device: FakeDevice(),
          sharer: FakeSharer(),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(
      scaled(
        QuoteScreen(
          quoteId: api.quote.id,
          gateway: api,
          device: FakeDevice(),
          sharer: FakeSharer(),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
