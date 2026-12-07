import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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
    'workforce_rejected' => CopyKey.workforceRejected,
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

class ApiClient {
  ApiClient(int? port)
    : this._(
        port != null && port >= 1024 && port <= 65535
            ? Uri.http('127.0.0.1:$port')
            : null,
      );

  ApiClient.https(
    String origin, {
    Future<String> Function(String)? bearer,
    String? issuerKey,
  }) : this._(httpsOrigin(origin), bearer: bearer, issuerKey: issuerKey);

  ApiClient._(this._origin, {this.bearer, this.issuerKey})
    : _http = HttpClient()
        ..connectionTimeout = const Duration(seconds: 3)
        ..findProxy = ((_) => 'DIRECT');

  static Uri? httpsOrigin(String input) {
    // Keep this origin format in sync with the Android release build gate.
    if (!RegExp(
      r'^https://(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z](?:[a-z0-9-]{0,61}[a-z0-9])?(?::[1-9][0-9]{0,4})?$',
    ).hasMatch(input)) {
      return null;
    }
    final uri = Uri.tryParse(input);
    return uri != null && uri.host.length <= 253 && uri.port <= 65535
        ? uri
        : null;
  }

  final Uri? _origin;
  final HttpClient _http;
  final Future<String> Function(String)? bearer;
  final String? issuerKey;

  void close() => _http.close(force: true);

  Future<JsonObject> request(
    String method,
    String path, {
    String? token,
    String? operationId,
    JsonObject? body,
    Map<String, String>? query,
  }) async {
    final origin = _origin;
    if (origin == null) throw const ApiFailure('config');
    final resolve = bearer;
    final authorization = token == null || resolve == null
        ? token
        : await resolve(token);
    HttpClientRequest? request;
    try {
      return await (() async {
        request = await _http.openUrl(
          method,
          origin.replace(path: path, queryParameters: query),
        );
        final outgoing = request!;
        outgoing.followRedirects = false;
        if (issuerKey case final key?) outgoing.headers.set('apikey', key);
        if (authorization != null) {
          outgoing.headers.set(
            HttpHeaders.authorizationHeader,
            'Bearer $authorization',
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
    final status = response.statusCode;
    final JsonObject body;
    try {
      body = jsonObject(jsonDecode(utf8.decode(content.takeBytes())));
    } on FormatException {
      throw _unstructuredResponse(status);
    } on ApiFailure {
      throw _unstructuredResponse(status);
    }
    if (status >= 200 && status < 300) return body;
    final code = body['code'];
    final correlation = body['correlationId'];
    if (issuerKey != null) {
      final issuerCode = body['error_code'];
      if (status == 429 || status >= 500) throw _unstructuredResponse(status);
      throw ApiFailure(
        issuerCode is String ? issuerCode : 'workforce_rejected',
        status,
      );
    }
    throw code is String && correlation is String
        ? ApiFailure(code, status, correlation)
        : _unstructuredResponse(status);
  }

  ApiFailure _unstructuredResponse(int status) => switch (status) {
    429 => ApiFailure('try_later', status),
    >= 500 => ApiFailure('service_unavailable', status),
    // Only a structured API denial can revoke a session or conceal a case.
    _ => const ApiFailure('invalid_response'),
  };
}
