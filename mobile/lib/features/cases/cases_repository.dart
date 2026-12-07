import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/api.dart';
import '../../shared/api_provider.dart';
import '../access/access_repository.dart';
import '../access/session.dart';
import 'case_models.dart';

final casesRepositoryProvider = Provider<CasesRepository>((ref) {
  return CasesRepository(ref.watch(apiProvider), ref.watch(vaultProvider));
});

class CasesRepository {
  CasesRepository(this._api, this._vault);
  final ApiClient _api;
  final Vault _vault;

  Future<CasePage> list(
    Session session,
    CaseFilter filter, [
    String? cursor,
  ]) async => CasePage.fromJson(
    await _api.request(
      'GET',
      '/v1/cases',
      token: session.token,
      query: filter.query(cursor),
    ),
  );

  Future<CaseDetail> detail(Session session, String id) async =>
      CaseDetail.fromJson(
        await _api.request('GET', '/v1/cases/$id', token: session.token),
      );

  Future<CaseHistoryPage> earlier(
    Session session,
    String id,
    String cursor,
  ) async => CaseHistoryPage.fromJson(
    await _api.request(
      'GET',
      '/v1/cases/$id/history',
      token: session.token,
      query: {'before': cursor},
    ),
  );

  Future<CaseDraft> loadDraft(Session session) async {
    final value = await _vault.read(session.draftKey);
    if (value == null) return const CaseDraft();
    try {
      return CaseDraft.fromJson(jsonObject(jsonDecode(value)));
    } on FormatException {
      throw const ApiFailure('storage');
    }
  }

  Future<void> saveDraft(Session session, CaseDraft draft) =>
      _vault.write(session.draftKey, jsonEncode(draft.saved));

  Future<CaseSummary> submit(Session session, CaseDraft draft) async {
    final pending = draft.withOperation(draft.operationId ?? newOperationId());
    await saveDraft(session, pending);
    try {
      final confirmed = await _api.request(
        'POST',
        '/v1/cases',
        token: session.token,
        operationId: pending.operationId,
        body: pending.payload,
      );
      final item = CaseSummary.fromJson(confirmed);
      await _vault.delete(session.draftKey);
      return item;
    } on ApiFailure catch (error) {
      if (!error.uncertain &&
          draft.operationId == null &&
          error.status == 422) {
        await saveDraft(session, draft);
      }
      rethrow;
    }
  }
}

String newOperationId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-${hex.substring(20)}';
}
