import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supportflow/features/cases/case_models.dart';
import 'package:supportflow/features/cases/cases_repository.dart';
import 'package:supportflow/shared/api.dart';
import 'package:supportflow/shared/api_provider.dart';

void main() {
  const origin = String.fromEnvironment('SUPPORTFLOW_API_ORIGIN');
  final fixture = Platform.environment['SF_REHEARSAL_TLS_DIR'];
  test(
    'the normal provider uses HTTPS and validates the certificate chain',
    () async {
      final credentials = SecurityContext()
        ..useCertificateChain('$fixture/server.pem')
        ..usePrivateKey('$fixture/server.key');
      final server = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv4,
        0,
        credentials,
      );
      addTearDown(() => server.close(force: true));
      final observed = server.first.then((request) async {
        expect(
          request.headers.value(HttpHeaders.hostHeader),
          Uri.parse(origin).authority,
        );
        expect(
          request.headers.value(HttpHeaders.authorizationHeader),
          'Bearer synthetic-token',
        );
        request.response.write('{"status":"ok"}');
        await request.response.close();
      });

      Future<JsonObject> connect(SecurityContext roots) =>
          HttpOverrides.runZoned(
            () async {
              final container = ProviderContainer();
              try {
                return await container
                    .read(apiProvider)
                    .request('GET', '/readyz', token: 'synthetic-token');
              } finally {
                container.dispose();
              }
            },
            createHttpClient: (_) =>
                _FixtureClient().client(roots, server.port),
          );

      // Only the trusted run may reach the HTTP listener.
      await expectLater(connect(SecurityContext()), throwsA(isA<ApiFailure>()));
      final result = await connect(
        SecurityContext()..setTrustedCertificates('$fixture/ca.pem'),
      );
      await observed;
      expect(result, {'status': 'ok'});
    },
    skip: origin.isEmpty || fixture == null,
  );

  test(
    'HTTPS configuration rejects anything other than a bare HTTPS origin',
    () async {
      for (final origin in [
        '',
        'http://supportflow.example.test',
        'https://localhost:54721',
        'https://127.0.0.1:54721',
        'https://supportflow.example.test:65536',
        'https://staff@supportflow.example.test',
        'https://supportflow.example.test/v1',
        'https://supportflow.example.test?staff=true',
        'https://supportflow.example.test#fragment',
        'https://supportflow.example.test-',
      ]) {
        final api = ApiClient.https(origin);
        try {
          await expectLater(
            api.request('GET', '/v1/session'),
            throwsA(
              isA<ApiFailure>().having((error) => error.code, 'code', 'config'),
            ),
          );
        } finally {
          api.close();
        }
      }
    },
  );

  test('HTTP uses the configured loopback origin, encodes filters, and sends explicit authorization', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final api = ApiClient(server.port);
    addTearDown(() async {
      api.close();
      await server.close(force: true);
    });
    final observed = server.first.then((request) async {
      expect(request.method, 'POST');
      expect(request.uri.path, '/v1/cases');
      expect(request.uri.queryParameters, {'q': 'carton & shelf'});
      expect(
        request.headers.value(HttpHeaders.authorizationHeader),
        'Bearer synthetic-token',
      );
      expect(request.headers.value('idempotency-key'), 'synthetic-key');
      expect(jsonDecode(await utf8.decoder.bind(request).join()), {
        'subject': 'A synthetic case',
      });
      request.response
        ..statusCode = 201
        ..write('{"revision":1}');
      await request.response.close();
    });
    final result = api.request(
      'POST',
      '/v1/cases',
      token: 'synthetic-token',
      operationId: 'synthetic-key',
      query: {'q': 'carton & shelf'},
      body: {'subject': 'A synthetic case'},
    );
    await Future.wait([
      observed,
      result.then((body) => expect(field<int>(body, 'revision'), 1)),
    ]);
  });

  test('HTTP rejects redirects, oversized bodies and malformed JSON with typed failures', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final api = ApiClient(server.port);
    addTearDown(() async {
      api.close();
      await server.close(force: true);
    });
    var requests = 0;
    server.listen((request) async {
      requests++;
      final response = request.response;
      switch (request.uri.path) {
        case '/redirect':
          response
            ..statusCode = HttpStatus.temporaryRedirect
            ..headers.set(HttpHeaders.locationHeader, '/unexpected')
            ..write('{"code":"redirect","correlationId":"correlation"}');
        case '/oversized':
          response.write('x' * 270000);
        case '/invalid':
          response.write('no JSON');
        case '/over-quota':
          response
            ..statusCode = HttpStatus.tooManyRequests
            ..write('Provider quota exhausted');
        case '/gateway':
          response
            ..statusCode = HttpStatus.badGateway
            ..write('Gateway unavailable');
        case '/unauthorized':
          response
            ..statusCode = HttpStatus.unauthorized
            ..write(
              '{"code":"session_required","correlationId":"correlation"}',
            );
      }
      await response.close();
    });
    final failure = isA<ApiFailure>();
    await expectLater(
      api.request('GET', '/redirect'),
      throwsA(failure.having((error) => error.status, 'status', 307)),
    );
    await expectLater(
      api.request('GET', '/oversized'),
      throwsA(
        failure.having((error) => error.code, 'code', 'invalid_response'),
      ),
    );
    await expectLater(
      api.request('GET', '/invalid'),
      throwsA(
        failure.having((error) => error.code, 'code', 'invalid_response'),
      ),
    );
    await expectLater(
      api.request('GET', '/unauthorized'),
      throwsA(
        failure
            .having((error) => error.status, 'status', 401)
            .having(
              (error) => error.correlationId,
              'correlation ID',
              'correlation',
            ),
      ),
    );
    await expectLater(
      api.request('GET', '/over-quota'),
      throwsA(failure.having((error) => error.code, 'code', 'try_later')),
    );
    await expectLater(
      api.request('GET', '/gateway'),
      throwsA(failure.having((error) => error.uncertain, 'uncertain', true)),
    );
    expect(requests, 6);
  });

  test('models enforce known values and preserve explicit nulls', () {
    final raw = <String, Object?>{
      'id': 'case',
      'subject': 'Demo default',
      'category': 'other',
      'priority': 'normal',
      'status': 'open',
      'source': 'manual',
      'revision': 1,
      'creatorId': 'agent',
      'orderReference': null,
      'updatedAt': '2026-11-24T12:00:00Z',
    };
    expect(CaseSummary.fromJson(raw).orderReference, isNull);
    expect(
      CasePage.fromJson({
        'items': [raw],
        'nextCursor': 'next',
      }).cursor,
      'next',
    );
    for (final update in <JsonObject>[
      {'priority': 'unrecognized'},
      {'source': 'external'},
      {'revision': 0},
      {'updatedAt': '2026-11-24T12:00:00'},
      {'orderReference': false},
    ]) {
      expect(
        () => CaseSummary.fromJson({...raw, ...update}),
        throwsA(isA<ApiFailure>()),
      );
    }
    expect(
      () => CaseDetail.fromJson({'item': raw, 'events': []}),
      throwsA(isA<ApiFailure>()),
    );
    expect(
      newOperationId(),
      matches(r'^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$'),
    );
    expect(
      const CaseFilter(search: 'carton', priority: Priority.high).query('next'),
      {'q': 'carton', 'priority': 'high', 'cursor': 'next'},
    );
  });
}

class _FixtureClient extends HttpOverrides {
  HttpClient client(
    SecurityContext roots,
    int port,
  ) => super.createHttpClient(roots)
    ..connectionFactory = (requested, _, _) async {
      expect(requested.scheme, 'https');
      final tcp = await Socket.startConnect(InternetAddress.loopbackIPv4, port);
      return ConnectionTask.fromSocket(
        tcp.socket.then(
          (socket) =>
              SecureSocket.secure(socket, host: requested.host, context: roots),
        ),
        tcp.cancel,
      );
    };
}
