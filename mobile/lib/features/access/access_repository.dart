import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/api.dart';
import '../../shared/api_provider.dart';
import 'session.dart';
import 'vault.dart';
import 'workforce_client.dart';
import 'workforce_config.dart';

export 'vault.dart';

final accessRepositoryProvider = Provider<AccessRepository>((ref) {
  return AccessRepository(
    ref.watch(apiProvider),
    ref.watch(vaultProvider),
    workforce: ref.watch(workforceClientProvider),
    allowPassword: ref.watch(accessConfigProvider).local,
  );
});

class AccessRepository {
  AccessRepository(
    this._api,
    this._vault, {
    this._workforce,
    this._allowPassword = true,
  });
  final ApiClient _api;
  final Vault _vault;
  final WorkforceClient? _workforce;
  final bool _allowPassword;
  static const _tokenKey = 'local-session';
  static const _draftKeyPointer = 'local-draft-key';
  Future<void> _mutations = Future<void>.value();

  Future<String?> _currentToken() async {
    if (_workforce case final workforce?) return workforce.currentHandle();
    return _allowPassword ? _vault.read(_tokenKey) : null;
  }

  Future<Session?> restore() async {
    final token = await _currentToken();
    if (token == null) return null;
    try {
      return Session.fromJson(
        await _api.request('GET', '/v1/session', token: token),
        token,
      );
    } on ApiFailure catch (error) {
      if (error.status != 401) rethrow;
      await forgetIfCurrent(token);
      return null;
    }
  }

  Future<Session> signIn(String username, String password) async {
    if (!_allowPassword) throw const ApiFailure('config');
    final response = await _api.request(
      'POST',
      '/v1/session',
      body: {'username': username, 'password': password},
    );
    final token = field<String>(response, 'token');
    final session = Session.fromJson(jsonObject(response['session']), token);
    await _updateVault(() async {
      await _vault.write(_draftKeyPointer, session.draftKey);
      await _vault.write(_tokenKey, token);
    });
    return session;
  }

  Future<Session?> signInWorkforce(WorkforceProvider provider) async {
    final workforce = _workforce;
    if (workforce == null) throw const ApiFailure('config');
    final handle = await workforce.signIn(provider);
    if (handle == null) return null;
    try {
      final session = Session.fromJson(
        await _api.request('GET', '/v1/session', token: handle),
        handle,
      );
      await alignDraftScope(session);
      return session;
    } on Object catch (error) {
      try {
        await workforce.endIssuerSession(handle);
      } finally {
        await workforce.forget(handle);
      }
      if (error is ApiFailure && error.status == 401) {
        throw const ApiFailure('workforce_rejected');
      }
      rethrow;
    }
  }

  Future<void> alignDraftScope(Session session) => _updateVault(() async {
    if (await _currentToken() != session.token) return;
    final previous = await _vault.read(_draftKeyPointer);
    if (previous == session.draftKey) return;
    await _clearDraft(previous);
    await _vault.write(_draftKeyPointer, session.draftKey);
  });

  Future<void> forget() => _updateVault(_clearVault);

  Future<void> forgetIfCurrent(String token) => _updateVault(() async {
    // A response for a previous session must never clear a newer login or its draft.
    if (await _currentToken() == token) await _clearVault();
  });

  Future<void> _updateVault(Future<void> Function() update) {
    final result = _mutations.then((_) => update());
    _mutations = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  Future<void> _clearVault() async {
    await _workforce?.forget(null);
    await _vault.delete(_tokenKey);
    await _clearDraft(await _vault.read(_draftKeyPointer));
    await _vault.delete(_draftKeyPointer);
  }

  Future<void> _clearDraft(String? key) async {
    if (key == null || !key.startsWith('case-draft:')) return;
    await _vault.delete(key);
    await _vault.delete('$key:work');
  }

  Future<bool> signOut(Session session) async {
    if (_workforce case final workforce?) {
      try {
        final apiConfirmed = await _endApiSession(session.token);
        final issuerConfirmed = await workforce.endIssuerSession(session.token);
        return apiConfirmed && issuerConfirmed;
      } finally {
        await forgetIfCurrent(session.token);
      }
    }
    await forgetIfCurrent(session.token);
    return _endApiSession(session.token);
  }

  Future<bool> _endApiSession(String token) async {
    try {
      await _api.request('DELETE', '/v1/session', token: token);
      return true;
    } on ApiFailure catch (error) {
      return error.status == 401;
    }
  }
}
