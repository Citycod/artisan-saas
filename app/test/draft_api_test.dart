import 'dart:convert';
import 'dart:io';

import 'package:artisan_quote/data/draft_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> draftJson() => {
  'id': 'd1',
  'customer_name': 'Ada',
  'items': [
    {
      'description': 'Cabinet',
      'quantity': '2',
      'unit': 'piece',
      'unit_price': 10000,
      'amount': 20000,
      'line_total': 20000,
    },
  ],
  'workmanship': null,
  'transport': null,
  'stated_total': 20000,
  'materials_and_finish': <String>[],
  'unclear': <String>[],
  'transcript': null,
  'total': 20000,
  'questions': <Object>[],
  'suggestions': [
    {'field': 'items', 'message': 'Break down if possible'},
  ],
  'ready': true,
};

void main() {
  test('draft create sends multipart text and parses suggestions', () async {
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.toString(), 'http://10.0.2.2:8000/drafts');
      expect(request.headers['content-type'], contains('multipart/form-data'));
      final body = request.body;
      expect(body, contains('Cabinet for Ada'));
      expect(body, isNot(contains('phone')));
      return http.Response(jsonEncode(draftJson()), 200);
    });
    final gateway = HttpDraftGateway(client: client);
    final result = await gateway.createText('Cabinet for Ada');
    expect(result.items.first.quantity, '2');
    expect(result.items.first.lineTotal, 20000);
    expect(result.suggestions.single.message, 'Break down if possible');
    expect(result.ready, isTrue);
    gateway.dispose();
  });

  test('patch and confirm use current backend contract', () async {
    var calls = 0;
    final gateway = HttpDraftGateway(
      client: MockClient((request) async {
        calls++;
        if (calls == 1) {
          expect(request.method, 'PATCH');
          expect(request.url.path, '/drafts/d1');
          expect(jsonDecode(request.body), {'stated_total': 20000});
          return http.Response(jsonEncode(draftJson()), 200);
        }
        expect(request.method, 'POST');
        expect(request.url.path, '/quotes');
        expect(jsonDecode(request.body), {'draft_id': 'd1'});
        return http.Response('{"number":42}', 200);
      }),
    );
    await gateway.patch('d1', {'stated_total': 20000});
    expect(await gateway.confirm('d1'), 42);
    gateway.dispose();
  });

  test('confirmation keeps the quote ID for immediate viewing', () async {
    final gateway = HttpDraftGateway(
      client: MockClient((request) async {
        expect(request.url.path, '/quotes');
        return http.Response('{"id":"q-123","number":42}', 200);
      }),
    );
    final quote = await gateway.confirmWithDetails('d1');
    expect(quote.id, 'q-123');
    expect(quote.number, 42);
    gateway.dispose();
  });

  test('network and server failures become UploadFailure', () async {
    for (final client in [
      MockClient((_) async => throw const SocketException('offline')),
      MockClient((_) async => http.Response('error', 500)),
    ]) {
      final gateway = HttpDraftGateway(client: client);
      await expectLater(
        gateway.createText('job'),
        throwsA(isA<UploadFailure>()),
      );
      gateway.dispose();
    }
  });

  test('extraction error codes have distinct safe messages', () async {
    for (final entry in <String, String>{
      'extraction_busy': 'Service busy',
      'extraction_configuration': 'Quote service unavailable',
      'extraction_bad_response': 'Could not read the job',
    }.entries) {
      final gateway = HttpDraftGateway(
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'detail': {'code': entry.key},
            }),
            entry.key == 'extraction_busy' ? 503 : 502,
          ),
        ),
      );
      await expectLater(
        gateway.createText('fictional job'),
        throwsA(
          isA<UploadFailure>()
              .having((error) => error.code, 'code', entry.key)
              .having((error) => error.headline, 'headline', entry.value)
              .having(
                (error) => error.explanation('words'),
                'explanation',
                contains('Your words are safe.'),
              ),
        ),
      );
      gateway.dispose();
    }
  });

  test('our API daily 429 is not a generic upload failure', () async {
    final gateway = HttpDraftGateway(
      client: MockClient(
        (_) async => http.Response(
          '{"detail":"Daily processing limit reached; try tomorrow"}',
          429,
        ),
      ),
    );
    await expectLater(
      gateway.createText('fictional job'),
      throwsA(
        isA<UploadFailure>()
            .having(
              (error) => error.headline,
              'headline',
              'Daily limit reached. Try tomorrow.',
            )
            .having(
              (error) => error.explanation('words'),
              'explanation',
              'Your words are safe.',
            ),
      ),
    );
    gateway.dispose();
  });

  test(
    'question answer carries its field and explains an unresolved answer',
    () async {
      final gateway = HttpDraftGateway(
        client: MockClient((request) async {
          expect(request.url.path, '/drafts/d1');
          expect(request.body, contains('question_field'));
          expect(request.body, contains('items'));
          return http.Response(
            '{"detail":"Answer did not resolve the question"}',
            422,
          );
        }),
      );
      await expectLater(
        gateway.answerText('d1', 'Two wardrobes', 'items'),
        throwsA(isA<UnresolvedAnswer>()),
      );
      gateway.dispose();
    },
  );
}
