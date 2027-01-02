import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'auth_api.dart';

class UploadFailure implements Exception {
  const UploadFailure([this.code]);
  final String? code;

  String get headline => switch (code) {
    'extraction_busy' => 'Service busy',
    'extraction_bad_response' => 'Could not read the job',
    'extraction_configuration' => 'Quote service unavailable',
    'daily_limit' => 'Daily limit reached. Try tomorrow.',
    _ => 'Upload failed',
  };

  String explanation(String source) {
    final saved = source == 'words'
        ? 'Your words are safe.'
        : 'Your $source is safe.';
    return switch (code) {
      'extraction_configuration' => '$saved Try again later.',
      'daily_limit' => saved,
      _ => '$saved Try again.',
    };
  }

  String messageFor(String source) =>
      '${headline.endsWith('.') ? headline : '$headline.'} ${explanation(source)}';

  static UploadFailure? fromResponse(http.Response response) {
    if (response.statusCode == 429) return const UploadFailure('daily_limit');
    try {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final detail = body['detail'];
      if (detail is Map<String, dynamic>) {
        final code = detail['code'];
        if (code == 'extraction_busy' ||
            code == 'extraction_bad_response' ||
            code == 'extraction_configuration') {
          return UploadFailure(code as String);
        }
      }
    } catch (_) {}
    return null;
  }
}

class UnresolvedAnswer implements Exception {
  const UnresolvedAnswer();
}

class QuoteConfirmation {
  const QuoteConfirmation({required this.number, this.id});
  final int number;
  final String? id;
}

class DraftQuestion {
  const DraftQuestion({required this.field, required this.message});
  final String field;
  final String message;

  factory DraftQuestion.fromJson(Map<String, dynamic> json) => DraftQuestion(
    field: json['field'] as String,
    message: json['message'] as String,
  );
}

class DraftChange {
  const DraftChange({required this.field, this.oldValue, this.newValue});
  final String field;
  final Object? oldValue;
  final Object? newValue;

  factory DraftChange.fromJson(Map<String, dynamic> json) => DraftChange(
    field: json['field'] as String,
    oldValue: json['old'],
    newValue: json['new'],
  );
}

class DraftItem {
  const DraftItem({
    required this.description,
    this.detail,
    required this.quantity,
    required this.unit,
    required this.unitPrice,
    required this.amount,
    this.lineTotal,
  });
  final String? description;
  final String? detail;
  final String? quantity;
  final String? unit;
  final int? unitPrice;
  final int? amount;
  final int? lineTotal;

  factory DraftItem.fromJson(Map<String, dynamic> json) => DraftItem(
    description: json['description'] as String?,
    detail: json['detail'] as String?,
    quantity: json['quantity']?.toString(),
    unit: json['unit'] as String?,
    unitPrice: json['unit_price'] as int?,
    amount: json['amount'] as int?,
    lineTotal: json['line_total'] as int?,
  );

  Map<String, dynamic> toJson() => {
    'description': description,
    'detail': detail,
    'quantity': quantity,
    'unit': unit,
    'unit_price': unitPrice,
    'amount': amount,
  };
}

class DraftData {
  const DraftData({
    required this.id,
    required this.customerName,
    this.customerAddress,
    this.projectTitle,
    required this.items,
    required this.workmanship,
    required this.transport,
    required this.statedTotal,
    required this.total,
    required this.materialsAndFinish,
    required this.unclear,
    required this.transcript,
    required this.questions,
    required this.suggestions,
    required this.ready,
    this.changes = const [],
  });

  final String id;
  final String? customerName;
  final String? customerAddress;
  final String? projectTitle;
  final List<DraftItem> items;
  final int? workmanship;
  final int? transport;
  final int? statedTotal;
  final int? total;
  final List<String> materialsAndFinish;
  final List<String> unclear;
  final String? transcript;
  final List<DraftQuestion> questions;
  final List<DraftQuestion> suggestions;
  final bool ready;
  final List<DraftChange> changes;

  factory DraftData.fromJson(Map<String, dynamic> json) => DraftData(
    id: json['id'] as String,
    customerName: json['customer_name'] as String?,
    customerAddress: json['customer_address'] as String?,
    projectTitle: json['project_title'] as String?,
    items: (json['items'] as List)
        .map((e) => DraftItem.fromJson(e as Map<String, dynamic>))
        .toList(),
    workmanship: json['workmanship'] as int?,
    transport: json['transport'] as int?,
    statedTotal: json['stated_total'] as int?,
    total: json['total'] as int?,
    materialsAndFinish: (json['materials_and_finish'] as List).cast<String>(),
    unclear: (json['unclear'] as List).cast<String>(),
    transcript: json['transcript'] as String?,
    questions: (json['questions'] as List)
        .map((e) => DraftQuestion.fromJson(e as Map<String, dynamic>))
        .toList(),
    suggestions: (json['suggestions'] as List)
        .map((e) => DraftQuestion.fromJson(e as Map<String, dynamic>))
        .toList(),
    ready: json['ready'] as bool,
    changes: (json['changes'] as List? ?? const [])
        .map((e) => DraftChange.fromJson(e as Map<String, dynamic>))
        .toList(),
  );
}

abstract class DraftGateway {
  Future<DraftData> createText(String text);
  Future<DraftData> createFile(String path);
  Future<DraftData> patch(String id, Map<String, dynamic> fields);
  Future<DraftData> answerText(String id, String text, [String? questionField]);
  Future<DraftData> answerFile(String id, String path, [String? questionField]);
  Future<int> confirm(String id);
  Future<QuoteConfirmation> confirmWithDetails(String id) async =>
      QuoteConfirmation(number: await confirm(id));
}

class HttpDraftGateway implements DraftGateway {
  HttpDraftGateway({Uri? baseUri, http.Client? client})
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

  Future<Map<String, dynamic>> _read(http.Response response) async {
    if (response.statusCode == 422 &&
        response.body.contains('Answer did not resolve the question')) {
      throw const UnresolvedAnswer();
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final failure = UploadFailure.fromResponse(response);
      if (failure != null) throw failure;
      throw const UploadFailure();
    }
    try {
      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      throw const UploadFailure();
    }
  }

  Future<Map<String, dynamic>> _sendMultipart(
    String path, {
    String? text,
    String? filePath,
    String? questionField,
    String method = 'POST',
  }) async {
    try {
      await AuthSessionStore.instance.ensureFresh(_baseUri, _client);
      final request = http.MultipartRequest(method, _uri(path));
      AuthSessionStore.instance.authorize(request);
      if (text != null) request.fields['text'] = text;
      if (questionField != null) {
        request.fields['question_field'] = questionField;
      }
      if (filePath != null) {
        request.files.add(await http.MultipartFile.fromPath('file', filePath));
      }
      final streamed = await _client.send(request).timeout(_timeout);
      return await _read(
        await http.Response.fromStream(streamed).timeout(_timeout),
      );
    } on UploadFailure {
      rethrow;
    } on UnresolvedAnswer {
      rethrow;
    } catch (_) {
      throw const UploadFailure();
    }
  }

  Future<Map<String, dynamic>> _sendJson(
    String method,
    String path,
    Map<String, dynamic> body,
  ) async {
    try {
      await AuthSessionStore.instance.ensureFresh(_baseUri, _client);
      final request = http.Request(method, _uri(path))
        ..headers['content-type'] = 'application/json'
        ..body = jsonEncode(body);
      AuthSessionStore.instance.authorize(request);
      final streamed = await _client.send(request).timeout(_timeout);
      return await _read(
        await http.Response.fromStream(streamed).timeout(_timeout),
      );
    } on UploadFailure {
      rethrow;
    } catch (_) {
      throw const UploadFailure();
    }
  }

  @override
  Future<DraftData> createText(String text) async =>
      DraftData.fromJson(await _sendMultipart('/drafts', text: text));
  @override
  Future<DraftData> createFile(String path) async =>
      DraftData.fromJson(await _sendMultipart('/drafts', filePath: path));
  @override
  Future<DraftData> patch(String id, Map<String, dynamic> fields) async =>
      DraftData.fromJson(await _sendJson('PATCH', '/drafts/$id', fields));
  @override
  Future<DraftData> answerText(
    String id,
    String text, [
    String? questionField,
  ]) async => DraftData.fromJson(
    await _sendMultipart(
      '/drafts/$id',
      text: text,
      questionField: questionField,
      method: 'PATCH',
    ),
  );
  @override
  Future<DraftData> answerFile(
    String id,
    String path, [
    String? questionField,
  ]) async => DraftData.fromJson(
    await _sendMultipart(
      '/drafts/$id',
      filePath: path,
      questionField: questionField,
      method: 'PATCH',
    ),
  );
  @override
  Future<int> confirm(String id) async =>
      (await _sendJson('POST', '/quotes', {'draft_id': id}))['number'] as int;

  @override
  Future<QuoteConfirmation> confirmWithDetails(String id) async {
    final quote = await _sendJson('POST', '/quotes', {'draft_id': id});
    return QuoteConfirmation(
      number: quote['number'] as int,
      id: quote['id'] as String?,
    );
  }

  void dispose() => _client.close();
}
