import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:share_plus/share_plus.dart';

import 'draft_api.dart';
import 'auth_api.dart';

class QuoteFailure implements Exception {
  const QuoteFailure();
}

class QuoteVersion {
  const QuoteVersion({
    required this.id,
    required this.number,
    required this.total,
    required this.createdAt,
    required this.fields,
    this.changes = const [],
  });
  final String id;
  final int number;
  final int total;
  final DateTime createdAt;
  final Map<String, dynamic> fields;
  final List<DraftChange> changes;

  factory QuoteVersion.fromJson(Map<String, dynamic> json) => QuoteVersion(
    id: json['id'] as String,
    number: json['number'] as int,
    total: json['total'] as int,
    createdAt: DateTime.parse(json['created_at'] as String),
    fields: json['fields'] as Map<String, dynamic>,
    changes: (json['changes'] as List? ?? const [])
        .map((e) => DraftChange.fromJson(e as Map<String, dynamic>))
        .toList(),
  );

  List<DraftItem> get items => (fields['items'] as List)
      .map((e) => DraftItem.fromJson(e as Map<String, dynamic>))
      .toList();
  int? get workmanship => fields['workmanship'] as int?;
  int? get transport => fields['transport'] as int?;
  String? get customerAddress => fields['customer_address'] as String?;
  String? get projectTitle => fields['project_title'] as String?;
  List<String> get materialsAndFinish =>
      (fields['materials_and_finish'] as List).cast<String>();
}

class QuoteData {
  const QuoteData({
    required this.id,
    required this.number,
    required this.status,
    required this.customerName,
    required this.currentVersionId,
    required this.createdAt,
    required this.versions,
  });
  final String id;
  final int number;
  final String status;
  final String customerName;
  final String currentVersionId;
  final DateTime createdAt;
  final List<QuoteVersion> versions;

  QuoteVersion get current =>
      versions.firstWhere((version) => version.id == currentVersionId);

  factory QuoteData.fromJson(Map<String, dynamic> json) => QuoteData(
    id: json['id'] as String,
    number: json['number'] as int,
    status: json['status'] as String,
    customerName: json['customer_name'] as String,
    currentVersionId: json['current_version_id'] as String,
    createdAt: DateTime.parse(json['created_at'] as String),
    versions: (json['versions'] as List)
        .map((e) => QuoteVersion.fromJson(e as Map<String, dynamic>))
        .toList(),
  );
}

class InvoiceData {
  const InvoiceData({required this.number, required this.pdfUrl});
  final String number;
  final String pdfUrl;
  factory InvoiceData.fromJson(Map<String, dynamic> json) => InvoiceData(
    number: json['number'] as String,
    pdfUrl: json['pdf_url'] as String,
  );
}

class SourceData {
  const SourceData({
    required this.id,
    required this.type,
    required this.url,
    required this.createdAt,
    required this.deleteAfter,
  });
  final String id;
  final String type;
  final String url;
  final DateTime createdAt;
  final DateTime? deleteAfter;
  bool get isImage => type.startsWith('image/');
  factory SourceData.fromJson(Map<String, dynamic> json) => SourceData(
    id: json['id'] as String,
    type: json['type'] as String,
    url: json['url'] as String,
    createdAt: DateTime.parse(json['created_at'] as String),
    deleteAfter: json['delete_after'] == null
        ? null
        : DateTime.parse(json['delete_after'] as String),
  );
}

abstract class QuoteGateway {
  Future<List<QuoteData>> list();
  Future<QuoteData> get(String id);
  Future<QuoteData> markSent(String id);
  Future<DraftData> reviseText(String id, String text);
  Future<DraftData> reviseFile(String id, String path);
  Future<DraftData> answerRevisionText(String draftId, String text);
  Future<DraftData> answerRevisionFile(String draftId, String path);
  Future<QuoteData> confirmRevision(String id, String draftId);
  Future<InvoiceData> makeInvoice(String id);
  Future<List<int>> quotePdf(String id, {String? versionId});
  Future<List<int>> invoicePdf(String pdfUrl);
  Future<String> reportWrongQuote(String id, String input, String correction);
  Future<List<SourceData>> sources(String quoteId) =>
      throw const QuoteFailure();
  Future<SourceData> source(String id) => throw const QuoteFailure();
  Future<void> deleteSource(String id) => throw const QuoteFailure();
}

class HttpQuoteGateway implements QuoteGateway {
  HttpQuoteGateway({Uri? baseUri, http.Client? client})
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
  static const _timeout = Duration(seconds: 90);
  Uri _uri(String path) => _baseUri.resolve(path);

  Future<http.Response> _request(http.BaseRequest request) async {
    try {
      await AuthSessionStore.instance.ensureFresh(_baseUri, _client);
      AuthSessionStore.instance.authorize(request);
      final stream = await _client.send(request).timeout(_timeout);
      final response = await http.Response.fromStream(stream).timeout(_timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final failure = UploadFailure.fromResponse(response);
        if (failure != null) throw failure;
        throw const QuoteFailure();
      }
      return response;
    } on UploadFailure {
      rethrow;
    } on QuoteFailure {
      rethrow;
    } catch (_) {
      throw const QuoteFailure();
    }
  }

  Future<Object?> _json(http.BaseRequest request) async {
    try {
      return jsonDecode((await _request(request)).body);
    } on UploadFailure {
      rethrow;
    } catch (_) {
      throw const QuoteFailure();
    }
  }

  Future<Map<String, dynamic>> _object(
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final request = http.Request(method, _uri(path));
    if (body != null) {
      request.headers['content-type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    return (await _json(request)) as Map<String, dynamic>;
  }

  Future<DraftData> _revision(String id, {String? text, String? path}) async {
    try {
      final request = http.MultipartRequest(
        'POST',
        _uri('/quotes/$id/revisions'),
      );
      if (text != null) request.fields['text'] = text;
      if (path != null) {
        request.files.add(await http.MultipartFile.fromPath('file', path));
      }
      return DraftData.fromJson(await _json(request) as Map<String, dynamic>);
    } on UploadFailure {
      rethrow;
    } catch (_) {
      throw const QuoteFailure();
    }
  }

  Future<DraftData> _answer(
    String draftId, {
    String? text,
    String? path,
  }) async {
    try {
      final request = http.MultipartRequest('PATCH', _uri('/drafts/$draftId'));
      if (text != null) request.fields['text'] = text;
      if (path != null) {
        request.files.add(await http.MultipartFile.fromPath('file', path));
      }
      return DraftData.fromJson(await _json(request) as Map<String, dynamic>);
    } on UploadFailure {
      rethrow;
    } catch (_) {
      throw const QuoteFailure();
    }
  }

  @override
  Future<List<QuoteData>> list() async =>
      ((await _json(http.Request('GET', _uri('/quotes')))) as List)
          .map((e) => QuoteData.fromJson(e as Map<String, dynamic>))
          .toList();
  @override
  Future<QuoteData> get(String id) async =>
      QuoteData.fromJson(await _object('GET', '/quotes/$id'));
  @override
  Future<QuoteData> markSent(String id) async => QuoteData.fromJson(
    await _object('PATCH', '/quotes/$id/status', body: {'status': 'sent'}),
  );
  @override
  Future<DraftData> reviseText(String id, String text) =>
      _revision(id, text: text);
  @override
  Future<DraftData> reviseFile(String id, String path) =>
      _revision(id, path: path);
  @override
  Future<DraftData> answerRevisionText(String draftId, String text) =>
      _answer(draftId, text: text);
  @override
  Future<DraftData> answerRevisionFile(String draftId, String path) =>
      _answer(draftId, path: path);
  @override
  Future<QuoteData> confirmRevision(String id, String draftId) async =>
      QuoteData.fromJson(
        await _object('POST', '/quotes/$id/revisions/$draftId/confirm'),
      );
  @override
  Future<InvoiceData> makeInvoice(String id) async =>
      InvoiceData.fromJson(await _object('POST', '/quotes/$id/invoice'));
  @override
  Future<List<int>> quotePdf(String id, {String? versionId}) async =>
      (await _request(
        http.Request(
          'GET',
          _uri(
            versionId == null
                ? '/quotes/$id/pdf'
                : '/quotes/$id/versions/$versionId/pdf',
          ),
        ),
      )).bodyBytes;
  @override
  Future<List<int>> invoicePdf(String pdfUrl) async =>
      (await _request(http.Request('GET', _uri(pdfUrl)))).bodyBytes;
  @override
  Future<String> reportWrongQuote(
    String id,
    String input,
    String correction,
  ) async =>
      (await _object(
            'POST',
            '/quotes/$id/reports',
            body: {
              'input_text': input,
              'correction': correction,
              'agreed': true,
            },
          ))['id']
          as String;

  @override
  Future<List<SourceData>> sources(String quoteId) async =>
      ((await _json(http.Request('GET', _uri('/quotes/$quoteId/sources'))))
              as List)
          .map((e) => SourceData.fromJson(e as Map<String, dynamic>))
          .toList();
  @override
  Future<SourceData> source(String id) async =>
      SourceData.fromJson(await _object('GET', '/sources/$id'));
  @override
  Future<void> deleteSource(String id) async {
    await _request(http.Request('DELETE', _uri('/sources/$id')));
  }

  void dispose() => _client.close();
}

abstract class PdfSharer {
  Future<void> share(List<int> bytes, String filename);
}

class AndroidPdfSharer implements PdfSharer {
  @override
  Future<void> share(List<int> bytes, String filename) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            Uint8List.fromList(bytes),
            mimeType: 'application/pdf',
          ),
        ],
        fileNameOverrides: [filename],
      ),
    );
  }
}
