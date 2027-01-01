import 'dart:convert';
import 'dart:io';

import 'package:artisan_quote/data/auth_api.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('code request reports email delivery failure separately', () async {
    final gateway = HttpAuthGateway(
      baseUri: Uri.parse('https://example.com'),
      client: MockClient((_) async => http.Response('', 503)),
    );
    await expectLater(
      gateway.sendEmailLoginCode('test@example.com'),
      throwsA(
        isA<AuthFailure>().having(
          (failure) => failure.message,
          'message',
          contains('Email service is unavailable'),
        ),
      ),
    );
  });

  test('code request reports timeout separately', () async {
    final gateway = HttpAuthGateway(
      baseUri: Uri.parse('https://example.com'),
      codeRequestTimeout: const Duration(milliseconds: 5),
      client: MockClient((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        return http.Response('{}', 200);
      }),
    );
    await expectLater(
      gateway.sendEmailLoginCode('test@example.com'),
      throwsA(
        isA<AuthFailure>().having(
          (failure) => failure.message,
          'message',
          contains('taking too long'),
        ),
      ),
    );
  });

  test(
    'missing hosted PIN route reports service update, not network loss',
    () async {
      final gateway = HttpAuthGateway(
        baseUri: Uri.parse('https://example.com'),
        client: MockClient(
          (_) async => http.Response('{"detail":"Not Found"}', 404),
        ),
      );
      await expectLater(
        gateway.setPinAndReturnProfile('1234'),
        throwsA(
          isA<AuthFailure>().having(
            (failure) => failure.message,
            'message',
            contains('service is updating'),
          ),
        ),
      );
    },
  );

  test(
    'saved PIN and business use their response without another profile GET',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final store = AuthSessionStore.instance;
      await store.clear();
      await store.saveTokens({
        'access_token': 'saved-access',
        'refresh_token': 'saved-refresh',
        'expires_in': 900,
      });
      final paths = <String>[];
      final client = MockClient((request) async {
        paths.add('${request.method} ${request.url.path}');
        if (request.url.path == '/auth/pin/set') {
          return http.Response(
            '{"has_pin":true,"business_name":null,"trade":null}',
            200,
          );
        }
        if (request.method == 'PATCH' && request.url.path == '/profile') {
          return http.Response(
            '{"has_pin":true,"business_name":"Ada Works","trade":"Tailor"}',
            200,
          );
        }
        throw StateError('Extra profile GET after a successful save');
      });
      final gateway = HttpAuthGateway(
        baseUri: Uri.parse('https://example.com'),
        client: client,
      );
      expect((await gateway.setPinAndReturnProfile('1234'))['has_pin'], isTrue);
      expect(
        (await gateway.saveProfileAndReturn(
          'Ada Works',
          'Tailor',
        ))['business_name'],
        'Ada Works',
      );
      expect(paths, ['POST /auth/pin/set', 'PATCH /profile']);
      await store.clear();
      client.close();
    },
  );

  test('PIN client uses PIN routes and keeps legacy login separate', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final store = AuthSessionStore.instance;
    await store.clear();
    final paths = <String>[];
    final client = MockClient((request) async {
      paths.add(request.url.path);
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      if (request.url.path == '/auth/pin/login') {
        expect(body, {'email': 'test@example.com', 'pin': '0123'});
      } else if (request.url.path == '/auth/pin/set') {
        expect(body, {'pin': '4567'});
      } else if (request.url.path == '/auth/password/login') {
        expect(body['password'], 'old secure password');
      }
      return http.Response(
        jsonEncode(
          request.url.path == '/auth/pin/set'
              ? {'ok': true}
              : {
                  'access_token': 'test-access',
                  'refresh_token': 'test-refresh',
                  'expires_in': 900,
                  'profile_complete': true,
                },
        ),
        200,
      );
    });
    final gateway = HttpAuthGateway(
      baseUri: Uri.parse('https://example.com'),
      client: client,
    );
    expect(await gateway.loginWithPin('test@example.com', '0123'), isTrue);
    await gateway.setPin('4567');
    expect(
      await gateway.loginWithLegacyPassword(
        'test@example.com',
        'old secure password',
      ),
      isTrue,
    );
    expect(paths, ['/auth/pin/login', '/auth/pin/set', '/auth/password/login']);
    await store.clear();
    client.close();
  });

  test('secure tokens rotate once before access expiry', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final store = AuthSessionStore.instance;
    await store.clear();
    await store.saveTokens({
      'access_token': 'old-access',
      'refresh_token': 'old-refresh',
      'expires_in': 1,
    });
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      expect(request.url.path, '/auth/refresh');
      expect(jsonDecode(request.body)['refresh_token'], 'old-refresh');
      return http.Response(
        jsonEncode({
          'access_token': 'new-access',
          'refresh_token': 'new-refresh',
          'expires_in': 900,
        }),
        200,
      );
    });
    await Future.wait([
      store.ensureFresh(Uri.parse('https://example.com'), client),
      store.ensureFresh(Uri.parse('https://example.com'), client),
    ]);
    expect(calls, 1);
    final request = http.Request(
      'GET',
      Uri.parse('https://example.com/profile'),
    );
    store.authorize(request);
    expect(request.headers['authorization'], 'Bearer new-access');
    expect(store.refreshToken, 'new-refresh');
    await store.load();
    expect(store.token, 'new-access');
    expect(store.refreshToken, 'new-refresh');
    await store.clear();
    client.close();
  });

  test('temporary refresh failure keeps saved tokens for retry', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final store = AuthSessionStore.instance;
    await store.clear();
    await store.saveTokens({
      'access_token': 'old-access',
      'refresh_token': 'old-refresh',
      'expires_in': 1,
    });
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      if (calls == 1) throw const SocketException('offline');
      return http.Response(
        jsonEncode({
          'access_token': 'new-access',
          'refresh_token': 'new-refresh',
          'expires_in': 900,
        }),
        200,
      );
    });
    await expectLater(
      store.ensureFresh(Uri.parse('https://example.com'), client),
      throwsA(
        isA<AuthFailure>().having(
          (failure) => failure.requiresSignIn,
          'requiresSignIn',
          false,
        ),
      ),
    );
    await store.load();
    expect(store.refreshToken, 'old-refresh');
    await store.ensureFresh(Uri.parse('https://example.com'), client);
    expect(store.refreshToken, 'new-refresh');
    expect(calls, 2);
    await store.clear();
    client.close();
  });

  test('rejected refresh clears the invalid session', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final store = AuthSessionStore.instance;
    await store.clear();
    await store.saveTokens({
      'access_token': 'old-access',
      'refresh_token': 'old-refresh',
      'expires_in': 1,
    });
    final client = MockClient((request) async => http.Response('{}', 401));
    await expectLater(
      store.ensureFresh(Uri.parse('https://example.com'), client),
      throwsA(
        isA<AuthFailure>().having(
          (failure) => failure.requiresSignIn,
          'requiresSignIn',
          true,
        ),
      ),
    );
    expect(store.refreshToken, isNull);
    await store.clear();
    client.close();
  });
}
