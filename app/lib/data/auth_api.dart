import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class AuthFailure implements Exception {
  const AuthFailure(this.message, {this.requiresSignIn = false});
  final String message;
  final bool requiresSignIn;
}

class AuthSessionStore {
  AuthSessionStore._();
  static final instance = AuthSessionStore._();
  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  String? token;
  String? refreshToken;
  DateTime? expiresAt;
  Future<void>? _refreshing;

  Future<void> load() async {
    token = await _storage.read(key: 'access_token');
    refreshToken = await _storage.read(key: 'refresh_token');
    final expiry = await _storage.read(key: 'access_expires_at');
    expiresAt = expiry == null ? null : DateTime.tryParse(expiry);
  }

  Future<void> saveTokens(Map<String, dynamic> response) async {
    final access = response['access_token'] as String;
    final refresh = response['refresh_token'] as String;
    final expiry = DateTime.now().toUtc().add(
      Duration(seconds: response['expires_in'] as int),
    );
    await _storage.write(key: 'access_token', value: access);
    await _storage.write(key: 'refresh_token', value: refresh);
    await _storage.write(
      key: 'access_expires_at',
      value: expiry.toIso8601String(),
    );
    token = access;
    refreshToken = refresh;
    expiresAt = expiry;
  }

  Future<void> ensureFresh(Uri baseUri, http.Client client) async {
    if (refreshToken == null ||
        (token != null &&
            expiresAt != null &&
            DateTime.now().toUtc().isBefore(
              expiresAt!.subtract(const Duration(seconds: 30)),
            ))) {
      return;
    }
    if (_refreshing != null) return _refreshing;
    final future = _refresh(baseUri, client);
    _refreshing = future;
    try {
      await future;
    } finally {
      _refreshing = null;
    }
  }

  Future<void> _refresh(Uri baseUri, http.Client client) async {
    try {
      final response = await client
          .post(
            baseUri.resolve('/auth/refresh'),
            headers: {'content-type': 'application/json'},
            body: jsonEncode({'refresh_token': refreshToken}),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 400 || response.statusCode == 401) {
        await clear();
        throw const AuthFailure('Sign in again.', requiresSignIn: true);
      }
      if (response.statusCode != 200) {
        throw const AuthFailure('Could not connect. Please try again.');
      }
      await saveTokens(jsonDecode(response.body) as Map<String, dynamic>);
    } on AuthFailure {
      rethrow;
    } catch (_) {
      throw const AuthFailure('Could not connect. Please try again.');
    }
  }

  Future<void> clear() async {
    token = null;
    refreshToken = null;
    expiresAt = null;
    await _storage.delete(key: 'access_token');
    await _storage.delete(key: 'refresh_token');
    await _storage.delete(key: 'access_expires_at');
    await _storage.delete(key: 'session_token');
  }

  void authorize(http.BaseRequest request) {
    if (token != null) request.headers['authorization'] = 'Bearer $token';
  }
}

abstract class AuthGateway {
  Future<Map<String, bool>> availableMethods() async => {
    'email': true,
    'phone': true,
  };
  Future<void> sendCode(String phone);
  Future<bool> verify(String phone, String code);
  Future<void> sendEmailLoginCode(String email) async {}
  Future<bool> verifyEmailLogin(String email, String code) async => false;
  Future<bool> loginWithPassword(String email, String password) async => false;
  Future<bool> loginWithPin(String email, String pin) =>
      loginWithPassword(email, pin);
  Future<bool> loginWithLegacyPassword(String email, String password) async =>
      loginWithPassword(email, password);
  Future<void> setPassword(String password) async {}
  Future<void> setPin(String pin) => setPassword(pin);
  Future<Map<String, dynamic>> setPinAndReturnProfile(String pin) async {
    await setPin(pin);
    return profile();
  }

  Future<void> requestPasswordReset(String email) async {}
  Future<Map<String, dynamic>> profile();
  Future<void> saveProfile(String name, String trade);
  Future<Map<String, dynamic>> saveProfileAndReturn(
    String name,
    String trade,
  ) async {
    await saveProfile(name, trade);
    return profile();
  }

  Future<void> uploadLogo(String path);
  Future<void> savePrivacy({required bool keepMedia});
  Future<void> logout();
  Future<void> saveBank(
    String name,
    String trade,
    String bank,
    String holder,
    String number,
  ) async {}
  Future<void> requestEmailCode(String email) async {}
  Future<void> verifyEmailCode(String email, String code) async {}
}

class HttpAuthGateway implements AuthGateway {
  HttpAuthGateway({
    Uri? baseUri,
    http.Client? client,
    this.codeRequestTimeout = const Duration(seconds: 90),
  }) : _baseUri =
           baseUri ??
           Uri.parse(
             const String.fromEnvironment(
               'API_BASE_URL',
               defaultValue: 'http://10.0.2.2:8000',
             ),
           ),
       _client = client ?? http.Client() {
    if (_baseUri.scheme != 'https' &&
        !(kDebugMode && _baseUri.scheme == 'http')) {
      throw StateError('Use HTTPS outside debug builds');
    }
  }

  final Uri _baseUri;
  final http.Client _client;
  final Duration codeRequestTimeout;

  Future<Map<String, dynamic>> _request(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    if (path != '/auth/otp' &&
        path != '/auth/verify' &&
        path != '/auth/email/otp' &&
        path != '/auth/email/verify' &&
        path != '/auth/password/login' &&
        path != '/auth/pin/login' &&
        path != '/auth/password/forgot' &&
        path != '/auth/methods' &&
        path != '/auth/refresh') {
      await AuthSessionStore.instance.ensureFresh(_baseUri, _client);
    }
    final request = http.Request(method, _baseUri.resolve(path));
    AuthSessionStore.instance.authorize(request);
    if (body != null) {
      request.headers['content-type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    try {
      final timeout = path == '/auth/email/otp' || path == '/auth/otp'
          ? codeRequestTimeout
          : const Duration(seconds: 15);
      final stream = await _client.send(request).timeout(timeout);
      final response = await http.Response.fromStream(stream).timeout(timeout);
      if (response.statusCode == 429) {
        throw const AuthFailure('Please wait before trying again.');
      }
      if (response.statusCode == 409) {
        throw AuthFailure(
          path == '/auth/email/otp'
              ? 'This account already has a PIN. Sign in instead.'
              : path == '/auth/pin/set' || path == '/auth/password/set'
              ? 'This account already has a PIN.'
              : 'This email is already in use.',
        );
      }
      if (response.statusCode == 404 && path.startsWith('/auth/pin/')) {
        throw const AuthFailure(
          'Sign-in service is updating. Please try again shortly.',
        );
      }
      if (response.statusCode == 401) {
        if (path == '/auth/pin/login' || path == '/auth/password/login') {
          throw const AuthFailure('Email or PIN is incorrect.');
        }
        throw const AuthFailure('Sign in again.', requiresSignIn: true);
      }
      if (response.statusCode == 400 || response.statusCode == 422) {
        throw AuthFailure(
          path == '/auth/pin/set' || path == '/auth/password/set'
              ? 'Use a 4-digit PIN.'
              : path.startsWith('/auth/password') ||
                    path.startsWith('/profile/email') ||
                    path.startsWith('/auth/email')
              ? 'Check the email or code and try again.'
              : path == '/profile'
              ? 'Check your business or bank details.'
              : 'Check the phone number or code and try again.',
        );
      }
      if (response.statusCode == 503 && path == '/auth/email/otp') {
        throw const AuthFailure(
          'Email service is unavailable right now. Please try again later.',
        );
      }
      if (response.statusCode >= 500) {
        throw const AuthFailure('Server is unavailable. Please try again.');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw const AuthFailure('Could not connect. Please try again.');
      }
      return jsonDecode(response.body) as Map<String, dynamic>;
    } on AuthFailure {
      rethrow;
    } on TimeoutException {
      throw const AuthFailure(
        'The server is taking too long. Please try again.',
      );
    } on SocketException {
      throw const AuthFailure('No internet connection. Please try again.');
    } on http.ClientException {
      throw const AuthFailure('No internet connection. Please try again.');
    } catch (_) {
      throw const AuthFailure('Could not connect. Please try again.');
    }
  }

  @override
  Future<void> sendCode(String phone) async =>
      _request('POST', '/auth/otp', {'phone': phone});

  @override
  Future<Map<String, bool>> availableMethods() async {
    final response = await _request('GET', '/auth/methods');
    return {
      'email': response['email'] == true,
      'phone': response['phone'] == true,
    };
  }

  @override
  Future<bool> verify(String phone, String code) async {
    final response = await _request('POST', '/auth/verify', {
      'phone': phone,
      'code': code,
    });
    await AuthSessionStore.instance.saveTokens(response);
    return response['profile_complete'] as bool;
  }

  @override
  Future<void> sendEmailLoginCode(String email) async =>
      _request('POST', '/auth/email/otp', {'email': email});

  @override
  Future<bool> verifyEmailLogin(String email, String code) async {
    final response = await _request('POST', '/auth/email/verify', {
      'email': email,
      'code': code,
    });
    await AuthSessionStore.instance.saveTokens(response);
    return response['profile_complete'] as bool;
  }

  @override
  Future<bool> loginWithPin(String email, String pin) async {
    final response = await _request('POST', '/auth/pin/login', {
      'email': email,
      'pin': pin,
    });
    await AuthSessionStore.instance.saveTokens(response);
    return response['profile_complete'] as bool;
  }

  @override
  Future<bool> loginWithPassword(String email, String password) async {
    final response = await _request('POST', '/auth/password/login', {
      'email': email,
      'password': password,
    });
    await AuthSessionStore.instance.saveTokens(response);
    return response['profile_complete'] as bool;
  }

  @override
  Future<bool> loginWithLegacyPassword(String email, String password) =>
      loginWithPassword(email, password);

  @override
  Future<void> setPin(String pin) async =>
      _request('POST', '/auth/pin/set', {'pin': pin});

  @override
  Future<Map<String, dynamic>> setPinAndReturnProfile(String pin) =>
      _request('POST', '/auth/pin/set', {'pin': pin});

  @override
  Future<void> setPassword(String password) async =>
      _request('POST', '/auth/password/set', {'password': password});

  @override
  Future<void> requestPasswordReset(String email) async =>
      _request('POST', '/auth/password/forgot', {'email': email});

  @override
  Future<Map<String, dynamic>> profile() => _request('GET', '/profile');

  @override
  Future<void> saveProfile(String name, String trade) async =>
      _request('PATCH', '/profile', {'business_name': name, 'trade': trade});

  @override
  Future<Map<String, dynamic>> saveProfileAndReturn(
    String name,
    String trade,
  ) => _request('PATCH', '/profile', {'business_name': name, 'trade': trade});

  @override
  Future<void> saveBank(
    String name,
    String trade,
    String bank,
    String holder,
    String number,
  ) async => _request('PATCH', '/profile', {
    'business_name': name,
    'trade': trade,
    'bank_name': bank.isEmpty ? null : bank,
    'account_name': holder.isEmpty ? null : holder,
    'account_number': number.isEmpty ? null : number,
  });

  @override
  Future<void> requestEmailCode(String email) async =>
      _request('POST', '/profile/email/otp', {'email': email});

  @override
  Future<void> verifyEmailCode(String email, String code) async =>
      _request('POST', '/profile/email/verify', {'email': email, 'code': code});

  @override
  Future<void> uploadLogo(String path) async {
    await AuthSessionStore.instance.ensureFresh(_baseUri, _client);
    final request = http.MultipartRequest(
      'POST',
      _baseUri.resolve('/profile/logo'),
    );
    AuthSessionStore.instance.authorize(request);
    request.files.add(await http.MultipartFile.fromPath('file', path));
    try {
      final stream = await _client
          .send(request)
          .timeout(const Duration(seconds: 30));
      final response = await http.Response.fromStream(stream)
          .timeout(const Duration(seconds: 30));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw const AuthFailure(
          'Could not upload logo. Try a smaller PNG or JPEG.',
        );
      }
    } on AuthFailure {
      rethrow;
    } catch (_) {
      throw const AuthFailure('Could not upload logo. Try again.');
    }
  }

  @override
  Future<void> savePrivacy({required bool keepMedia}) async {
    await _request('PUT', '/profile/privacy', {
      'agreed': true,
      'keep_media': keepMedia,
    });
  }

  @override
  Future<void> logout() async {
    try {
      await _request('POST', '/auth/logout');
    } finally {
      await AuthSessionStore.instance.clear();
    }
  }

  void dispose() => _client.close();
}
