import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class AuthFailure implements Exception {
  const AuthFailure(this.message);
  final String message;
}

class AuthSessionStore {
  AuthSessionStore._();
  static final instance = AuthSessionStore._();
  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  String? token;

  Future<void> load() async =>
      token = await _storage.read(key: 'session_token');
  Future<void> save(String value) async {
    await _storage.write(key: 'session_token', value: value);
    token = value;
  }

  Future<void> clear() async {
    token = null;
    await _storage.delete(key: 'session_token');
  }

  void authorize(http.BaseRequest request) {
    if (token != null) request.headers['authorization'] = 'Bearer $token';
  }
}

abstract class AuthGateway {
  Future<void> sendCode(String phone);
  Future<bool> verify(String phone, String code);
  Future<Map<String, dynamic>> profile();
  Future<void> saveProfile(String name, String trade);
  Future<void> uploadLogo(String path);
  Future<void> logout();
}

class HttpAuthGateway implements AuthGateway {
  HttpAuthGateway({Uri? baseUri, http.Client? client})
    : _baseUri =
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

  Future<Map<String, dynamic>> _request(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    final request = http.Request(method, _baseUri.resolve(path));
    AuthSessionStore.instance.authorize(request);
    if (body != null) {
      request.headers['content-type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    try {
      final stream = await _client
          .send(request)
          .timeout(const Duration(seconds: 15));
      final response = await http.Response.fromStream(stream)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 429) {
        throw const AuthFailure('Please wait before trying again.');
      }
      if (response.statusCode == 400 || response.statusCode == 422) {
        throw const AuthFailure(
          'Check the phone number or code and try again.',
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw const AuthFailure('Could not connect. Please try again.');
      }
      return jsonDecode(response.body) as Map<String, dynamic>;
    } on AuthFailure {
      rethrow;
    } catch (_) {
      throw const AuthFailure('Could not connect. Please try again.');
    }
  }

  @override
  Future<void> sendCode(String phone) async =>
      _request('POST', '/auth/otp', {'phone': phone});

  @override
  Future<bool> verify(String phone, String code) async {
    final response = await _request('POST', '/auth/verify', {
      'phone': phone,
      'code': code,
    });
    await AuthSessionStore.instance.save(response['token'] as String);
    return response['profile_complete'] as bool;
  }

  @override
  Future<Map<String, dynamic>> profile() => _request('GET', '/profile');

  @override
  Future<void> saveProfile(String name, String trade) async =>
      _request('PATCH', '/profile', {'business_name': name, 'trade': trade});

  @override
  Future<void> uploadLogo(String path) async {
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
  Future<void> logout() async {
    try {
      await _request('POST', '/auth/logout');
    } finally {
      await AuthSessionStore.instance.clear();
    }
  }

  void dispose() => _client.close();
}
