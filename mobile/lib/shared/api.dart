import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'content.dart';

typedef JsonObject = Map<String, Object?>;

JsonObject jsonObject(Object? value) {
  if (value is Map<String, Object?>) return value;
  throw const ApiFailure('invalid_response');
}

T field<T>(JsonObject data, String name) {
  final value = data[name];
  if (value is T) return value;
  throw const ApiFailure('invalid_response');
}

E enumField<E extends Enum>(JsonObject data, String name, List<E> values) {
  final value = field<String>(data, name);
  for (final item in values) {
    if (item.name == value) return item;
  }
  throw const ApiFailure('invalid_response');
}

DateTime timestamp(JsonObject data, String name) {
  final value = DateTime.tryParse(field<String>(data, name));
  if (value == null || !value.isUtc) throw const ApiFailure('invalid_response');
  return value;
}

class ApiFailure implements Exception {
  const ApiFailure(this.code, [this.status, this.correlationId]);
  final String code;
  final int? status;
  final String? correlationId;

  bool get uncertain =>
      code == 'network' || code == 'invalid_response' || (status ?? 0) >= 500;

  CopyKey get copyKey => switch (code) {
    'credentials_rejected' => CopyKey.credentialsRejected,
    'invalid_credentials_input' => CopyKey.invalidCredentials,
    'session_required' => CopyKey.sessionExpired,
    'agent_required' => CopyKey.agentRequired,
    'case_unavailable' => CopyKey.caseUnavailable,
    'invalid_case' => CopyKey.invalidCase,
    'operation_conflict' => CopyKey.conflict,
    'stale_revision' => CopyKey.staleRevision,
    'invalid_transition' => CopyKey.invalidTransition,
    'supervisor_required' => CopyKey.supervisorRequired,
    'assigned_agent_required' => CopyKey.assignedRequired,
    'invalid_assignee' => CopyKey.assigneeUnavailable,
    'invalid_reason' => CopyKey.reasonValidation,
    'invalid_message' => CopyKey.messageValidation,
    'invalid_correction' => CopyKey.correctionUnavailable,
    'correction_author_required' => CopyKey.correctionPermission,
    'saved_work_exists' => CopyKey.pendingElsewhere,
    'cursor_expired' || 'invalid_cursor' => CopyKey.cursorExpired,
    'network' || 'service_unavailable' => CopyKey.network,
    'try_later' => CopyKey.busy,
    'storage' => CopyKey.storageError,
    'config' => CopyKey.configError,
    _ => CopyKey.failed,
  };
}

CopyKey errorCopy(Object error) =>
    error is ApiFailure ? error.copyKey : CopyKey.failed;

final apiProvider = Provider<ApiClient>((ref) {
  const configured = String.fromEnvironment(
    'SUPPORTFLOW_API_PORT',
    defaultValue: '54721',
  );
  final port = int.tryParse(configured);
  final api = ApiClient(
    kDebugMode && port != null && port >= 1024 && port <= 65535 ? port : null,
  );
  ref.onDispose(api.close);
  return api;
});

class ApiClient {
  ApiClient(this.port)
    : _http = HttpClient()
        ..connectionTimeout = const Duration(seconds: 3)
        ..findProxy = ((_) => 'DIRECT');
  final int? port;
  final HttpClient _http;

  void close() => _http.close(force: true);

  Future<JsonObject> request(
    String method,
    String path, {
    String? token,
    String? operationId,
    JsonObject? body,
    Map<String, String>? query,
  }) async {
    final targetPort = port;
    if (targetPort == null) throw const ApiFailure('config');
    HttpClientRequest? request;
    try {
      return await (() async {
        request = await _http.openUrl(
          method,
          Uri.http('127.0.0.1:$targetPort', path, query),
        );
        final outgoing = request!;
        outgoing.followRedirects = false;
        if (token != null) {
          outgoing.headers.set(
            HttpHeaders.authorizationHeader,
            'Bearer $token',
          );
        }
        if (operationId != null) {
          outgoing.headers.set('Idempotency-Key', operationId);
        }
        if (body != null) {
          outgoing.headers.contentType = ContentType.json;
          outgoing.add(utf8.encode(jsonEncode(body)));
        }
        return _parse(await outgoing.close());
      })().timeout(const Duration(seconds: 6));
    } on TimeoutException {
      request?.abort();
      throw const ApiFailure('network');
    } on IOException {
      throw const ApiFailure('network');
    } on FormatException {
      throw const ApiFailure('invalid_response');
    }
  }

  Future<JsonObject> _parse(HttpClientResponse response) async {
    final content = BytesBuilder(copy: false);
    await for (final chunk in response) {
      if (content.length + chunk.length > 262144) {
        throw const ApiFailure('invalid_response');
      }
      content.add(chunk);
    }
    if (response.statusCode == 204) return const {};
    final body = jsonObject(jsonDecode(utf8.decode(content.takeBytes())));
    if (response.statusCode >= 200 && response.statusCode < 300) return body;
    throw ApiFailure(
      field<String>(body, 'code'),
      response.statusCode,
      field<String>(body, 'correlationId'),
    );
  }
}
