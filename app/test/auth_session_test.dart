import 'dart:convert';
import 'dart:io';

import 'package:artisan_quote/data/auth_api.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
