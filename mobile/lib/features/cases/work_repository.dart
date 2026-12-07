import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/api.dart';
import '../../shared/api_provider.dart';
import '../access/access_controller.dart';
import '../access/access_repository.dart';
import '../access/session.dart';
import 'case_models.dart';
import 'cases_repository.dart';
import 'work_models.dart';

final caseWorkRepositoryProvider = Provider<CaseWorkRepository>(
  (ref) => CaseWorkRepository(ref.watch(apiProvider), ref.watch(vaultProvider)),
);

final savedWorkProvider = FutureProvider.autoDispose<CaseOperation?>((
  ref,
) async {
  final session = ref.watch(accessProvider).asData?.value;
  if (session == null) return null;
  return ref.read(caseWorkRepositoryProvider).load(session);
}, retry: (count, error) => null);

class CaseWorkRepository {
  CaseWorkRepository(this._api, this._vault);
  final ApiClient _api;
  final Vault _vault;
  bool _busy = false;

  Future<CaseOperation?> load(Session session) async {
    final saved = await _vault.read(session.workKey);
    if (saved == null) return null;
    try {
      final operation = CaseOperation.fromJson(jsonObject(jsonDecode(saved)));
      if (operation.correction == null ||
          operation.kind == CommandKind.message) {
        return operation;
      }
      throw const ApiFailure('storage');
    } on FormatException {
      throw const ApiFailure('storage');
    } on ApiFailure {
      throw const ApiFailure('storage');
    }
  }

  Future<void> keepDraft(
    Session session,
    String id,
    String text, {
    CorrectionTarget? correction,
  }) => _exclusive(() async {
    final draft = CaseOperation(id, CommandKind.message, {
      'plainText': text,
      ...?correction?.fields,
    });
    await _available(session, draft);
    await _store(session, draft);
  });

  Future<void> discard(Session session) =>
      _exclusive(() => _vault.delete(session.workKey));

  Future<void> submit(Session session, CaseOperation command) =>
      _exclusive(() async {
        await _available(session, command);
        final operation = command.pending
            ? command
            : command.withId(newOperationId());
        await _store(session, operation);
        try {
          await _execute(session, operation);
          await _vault.delete(session.workKey);
        } on ApiFailure catch (error) {
          if ((error.status == 409 && error.code != 'operation_conflict') ||
              error.status == 422) {
            if (operation.kind == CommandKind.message) {
              await _store(session, operation.asPrivateDraft());
            } else {
              await _vault.delete(session.workKey);
            }
          } else if (error.status == 403 || error.status == 404) {
            await _vault.delete(session.workKey);
          }
          rethrow;
        }
      });

  Future<void> _execute(Session session, CaseOperation operation) async {
    final path = '/v1/cases/${operation.caseId}';
    if (operation.kind == CommandKind.action) {
      CaseSummary.fromJson(
        await _api.request(
          'POST',
          '$path/actions',
          token: session.token,
          body: operation.body,
          operationId: operation.operationId,
        ),
      );
      return;
    }
    final result = await _api.request(
      'POST',
      '$path/messages',
      token: session.token,
      body: {...operation.body, 'clientMessageId': operation.operationId},
    );
    field<String>(result, 'messageId');
    field<int>(result, 'sequence');
    enumField(result, 'visibility', Audience.values);
    timestamp(result, 'committedAt');
    field<int>(result, 'caseRevision');
    if (result['correctsMessageId'] != operation.correction?.messageId) {
      throw const ApiFailure('invalid_response');
    }
  }

  Future<void> _available(Session session, CaseOperation desired) async {
    final previous = await load(session);
    if (previous == null) return;
    final replacesDraft =
        previous.caseId == desired.caseId &&
        !previous.pending &&
        previous.kind == CommandKind.message &&
        desired.kind == CommandKind.message;
    final samePending =
        previous.pending &&
        desired.pending &&
        jsonEncode(previous.json) == jsonEncode(desired.json);
    if (!replacesDraft && !samePending) {
      throw const ApiFailure('saved_work_exists');
    }
  }

  Future<void> _store(Session session, CaseOperation operation) =>
      _vault.write(session.workKey, jsonEncode(operation.json));

  Future<void> _exclusive(Future<void> Function() run) async {
    if (_busy) throw const ApiFailure('try_later');
    _busy = true;
    try {
      await run();
    } finally {
      _busy = false;
    }
  }

  Future<ThreadPage> thread(
    Session session,
    String id, {
    String? after,
    String? before,
    bool latest = false,
    bool verifyOnly = false,
  }) async => ThreadPage.fromJson(
    await _api.request(
      'GET',
      '/v1/cases/$id/messages',
      token: session.token,
      query: {
        'after': ?after,
        'before': ?before,
        if (latest) 'latest': 'true',
        if (verifyOnly) 'limit': '1',
      },
    ),
  );

  Future<StaffPage> agents(
    Session session,
    String search,
    String? cursor,
  ) async => StaffPage.fromJson(
    await _api.request(
      'GET',
      '/v1/site/agents',
      token: session.token,
      query: {'q': search, 'cursor': ?cursor},
    ),
  );
}
