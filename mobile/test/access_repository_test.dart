import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:supportflow/features/access/access_repository.dart';
import 'package:supportflow/shared/api.dart';

import 'test_support.dart';

void main() {
  test('a delayed 401 for the old account keeps a newer account and its saved work', () async {
    final transport = _SwitchedAccountApi();
    addTearDown(transport.close);
    final vault = MemoryVault();
    final access = AccessRepository(transport, vault);
    final first = await access.signIn('first', 'synthetic');
    await vault.write(first.workKey, 'old draft');
    final delayed = access.restore();
    await transport.firstRequestStarted.future;
    await access.signOut(first);

    final second = await access.signIn('second', 'synthetic');
    await vault.write(second.workKey, 'second draft');
    transport.releaseDeniedRequest.complete();
    expect(await delayed, isNull);
    expect((await access.restore())?.id, second.id);
    expect(await vault.read(first.workKey), isNull);
    expect(await vault.read(second.workKey), 'second draft');
  });
}

class _SwitchedAccountApi extends StubApi {
  final firstRequestStarted = Completer<void>();
  final releaseDeniedRequest = Completer<void>();

  JsonObject _account(String id) => {...session, 'id': id, 'username': id};

  @override
  Future<JsonObject> request(
    String method,
    String path, {
    String? token,
    String? operationId,
    JsonObject? body,
    Map<String, String>? query,
  }) async {
    if (method == 'POST') {
      final username = field<String>(body!, 'username');
      return {'token': username, 'session': _account(username)};
    }
    if (method == 'DELETE') return {};
    if (token == 'first') {
      firstRequestStarted.complete();
      await releaseDeniedRequest.future;
      throw const ApiFailure('session_required', 401);
    }
    return _account('second');
  }
}
