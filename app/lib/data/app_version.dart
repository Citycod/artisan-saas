import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

class AppUpdateNotice {
  const AppUpdateNotice({
    required this.latestVersion,
    required this.apkUrl,
    required this.required,
  });

  final String latestVersion;
  final Uri apkUrl;
  final bool required;
}

abstract class AppVersionGateway {
  Future<AppUpdateNotice?> check();
  Future<bool> open(Uri url);
  void dispose();
}

/// Compares major, minor, patch, then Android build number.
int compareAppVersions(String first, String second) {
  final pattern = RegExp(r'^\d+\.\d+\.\d+\+\d+$');
  if (!pattern.hasMatch(first) || !pattern.hasMatch(second)) {
    throw const FormatException('Invalid app version');
  }
  final a = first.replaceAll('+', '.').split('.').map(int.parse).toList();
  final b = second.replaceAll('+', '.').split('.').map(int.parse).toList();
  for (var i = 0; i < a.length; i++) {
    final difference = a[i].compareTo(b[i]);
    if (difference != 0) return difference;
  }
  return 0;
}

class HttpAppVersionGateway implements AppVersionGateway {
  HttpAppVersionGateway({
    Uri? baseUri,
    http.Client? client,
    Future<String> Function()? installedVersion,
    this.linkOpener,
  }) : _baseUri =
           baseUri ??
           Uri.parse(
             const String.fromEnvironment(
               'API_BASE_URL',
               defaultValue: 'http://10.0.2.2:8000',
             ),
           ),
       _client = client ?? http.Client(),
       _ownsClient = client == null,
       _installedVersion = installedVersion ?? _readInstalledVersion;

  final Uri _baseUri;
  final http.Client _client;
  final bool _ownsClient;
  final Future<String> Function() _installedVersion;
  final Future<bool> Function(Uri)? linkOpener;

  static Future<String> _readInstalledVersion() async {
    final info = await PackageInfo.fromPlatform();
    return '${info.version}+${info.buildNumber}';
  }

  @override
  Future<AppUpdateNotice?> check() async {
    if (_baseUri.scheme != 'https' &&
        !(kDebugMode && _baseUri.scheme == 'http')) {
      return null;
    }
    try {
      final response = await _client
          .get(_baseUri.resolve('/app-version'))
          .timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final latest = data['latest_version'] as String;
      final minimum = data['minimum_version'] as String;
      final url = Uri.parse(data['apk_url'] as String);
      if (url.scheme != 'https' ||
          url.host.isEmpty ||
          compareAppVersions(latest, minimum) < 0) {
        return null;
      }
      final current = await _installedVersion();
      final required = compareAppVersions(current, minimum) < 0;
      if (!required && compareAppVersions(current, latest) >= 0) return null;
      return AppUpdateNotice(
        latestVersion: latest,
        apkUrl: url,
        required: required,
      );
    } catch (_) {
      // An update service outage must never block the installed app.
      return null;
    }
  }

  @override
  Future<bool> open(Uri url) =>
      linkOpener?.call(url) ??
      launchUrl(url, mode: LaunchMode.externalApplication);

  @override
  void dispose() {
    if (_ownsClient) _client.close();
  }
}
