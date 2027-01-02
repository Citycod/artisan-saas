import 'dart:convert';

import 'package:artisan_quote/data/draft_api.dart';
import 'package:artisan_quote/data/quote_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> quoteJson() => {
  'id': 'quote-1',
  'number': 12,
  'status': 'ready',
  'customer_name': 'Amina',
  'current_version_id': 'version-1',
  'created_at': '2026-12-23T12:00:00+00:00',
  'versions': [
    {
      'id': 'version-1',
      'number': 1,
      'total': 580000,
      'created_at': '2026-12-23T12:00:00+00:00',
      'fields': {
        'customer_name': 'Amina',
        'items': [
          {
            'description': 'Cabinets',
            'quantity': '2',
            'unit': 'set',
            'unit_price': 250000,
            'amount': null,
            'line_total': 500000,
          },
        ],
        'workmanship': 80000,
        'transport': null,
        'materials_and_finish': ['Oak finish'],
      },
    },
  ],
};

void main() {
  test('GET quotes parses stored versions and backend line totals', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/quotes');
      return http.Response(jsonEncode([quoteJson()]), 200);
    });
    final api = HttpQuoteGateway(
      baseUri: Uri.parse('http://localhost:8000'),
      client: client,
    );
    final quotes = await api.list();
    expect(quotes.single.customerName, 'Amina');
    expect(quotes.single.current.items.single.lineTotal, 500000);
    expect(quotes.single.current.total, 580000);
  });

  test('revision, invoice, PDF and sent calls use backend routes', () async {
    final calls = <String>[];
    final client = MockClient((request) async {
      calls.add('${request.method} ${request.url.path}');
      if (request.url.path.endsWith('/pdf')) {
        return http.Response('%PDF-test', 200);
      }
      if (request.url.path.endsWith('/invoice')) {
        return http.Response(
          jsonEncode({
            'id': 'invoice-1',
            'quote_id': 'quote-1',
            'version_id': 'version-1',
            'number': 'INV-0012-V1',
            'pdf_url': '/quotes/quote-1/invoices/invoice-1/pdf',
          }),
          200,
        );
      }
      if (request.url.path.endsWith('/reports')) {
        expect(jsonDecode(request.body), {
          'input_text': 'I said oak',
          'correction': 'Oak cabinets',
          'agreed': true,
        });
        return http.Response(jsonEncode({'id': 'report-1'}), 200);
      }
      if (request.url.path.endsWith('/revisions')) {
        return http.Response(
          jsonEncode({
            'id': 'draft-2',
            'customer_name': 'Amina',
            'items': [],
            'workmanship': 70000,
            'transport': null,
            'stated_total': null,
            'total': 570000,
            'materials_and_finish': [],
            'unclear': [],
            'transcript': null,
            'questions': [],
            'suggestions': [],
            'ready': true,
            'changes': [
              {'field': 'workmanship', 'old': 80000, 'new': 70000},
            ],
          }),
          200,
        );
      }
      return http.Response(jsonEncode({...quoteJson(), 'status': 'sent'}), 200);
    });
    final api = HttpQuoteGateway(
      baseUri: Uri.parse('http://localhost:8000'),
      client: client,
    );
    final draft = await api.reviseText('quote-1', 'make workmanship 70k');
    expect(draft.changes.single.newValue, 70000);
    final invoice = await api.makeInvoice('quote-1');
    expect(invoice.number, 'INV-0012-V1');
    expect(
      (await api.invoicePdf(invoice.pdfUrl)).take(4).toList(),
      '%PDF'.codeUnits,
    );
    expect((await api.markSent('quote-1')).status, 'sent');
    expect(
      await api.reportWrongQuote('quote-1', 'I said oak', 'Oak cabinets'),
      'report-1',
    );
    expect(calls, [
      'POST /quotes/quote-1/revisions',
      'POST /quotes/quote-1/invoice',
      'GET /quotes/quote-1/invoices/invoice-1/pdf',
      'PATCH /quotes/quote-1/status',
      'POST /quotes/quote-1/reports',
    ]);
  });

  test('server errors do not parse as a quote', () async {
    final api = HttpQuoteGateway(
      baseUri: Uri.parse('http://localhost:8000'),
      client: MockClient((_) async => http.Response('server error', 500)),
    );
    expect(api.list(), throwsA(isA<QuoteFailure>()));
  });

  test('revision extraction errors and daily limit keep their codes', () async {
    final api = HttpQuoteGateway(
      baseUri: Uri.parse('http://localhost:8000'),
      client: MockClient((request) async {
        if (request.url.path.endsWith('/revisions')) {
          return http.Response('{"detail":{"code":"extraction_busy"}}', 503);
        }
        return http.Response(
          '{"detail":"Daily processing limit reached; try tomorrow"}',
          429,
        );
      }),
    );
    await expectLater(
      api.reviseText('quote-1', 'fictional change'),
      throwsA(
        isA<UploadFailure>().having(
          (error) => error.code,
          'code',
          'extraction_busy',
        ),
      ),
    );
    await expectLater(
      api.answerRevisionText('draft-1', 'fictional answer'),
      throwsA(
        isA<UploadFailure>().having(
          (error) => error.code,
          'code',
          'daily_limit',
        ),
      ),
    );
  });
}
