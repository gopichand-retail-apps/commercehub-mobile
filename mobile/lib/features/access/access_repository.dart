import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../shared/api.dart';
import 'session.dart';

abstract interface class Vault {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class NativeVault implements Vault {
  const NativeVault();
  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
  );

  @override
  Future<String?> read(String key) => _safe(() => _storage.read(key: key));
  @override
  Future<void> write(String key, String value) =>
      _safe(() => _storage.write(key: key, value: value));
  @override
  Future<void> delete(String key) => _safe(() => _storage.delete(key: key));

  Future<T> _safe<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on PlatformException {
      throw const ApiFailure('storage');
    }
  }
}

final vaultProvider = Provider<Vault>((ref) => const NativeVault());
final accessRepositoryProvider = Provider<AccessRepository>((ref) {
  return AccessRepository(ref.watch(apiProvider), ref.watch(vaultProvider));
});

class AccessRepository {
  AccessRepository(this._api, this._vault);
  final ApiClient _api;
  final Vault _vault;
  static const _tokenKey = 'local-session';
  static const _draftKeyPointer = 'local-draft-key';
  Future<void> _mutations = Future<void>.value();

  Future<Session?> restore() async {
    final token = await _vault.read(_tokenKey);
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

  Future<void> alignDraftScope(Session session) => _updateVault(() async {
    if (await _vault.read(_tokenKey) != session.token) return;
    final previous = await _vault.read(_draftKeyPointer);
    if (previous == session.draftKey) return;
    await _clearDraft(previous);
    await _vault.write(_draftKeyPointer, session.draftKey);
  });

  Future<void> forget() => _updateVault(_clearVault);

  Future<void> forgetIfCurrent(String token) => _updateVault(() async {
    // A response for a previous session must never clear a newer login or its draft.
    if (await _vault.read(_tokenKey) == token) await _clearVault();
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
    await forgetIfCurrent(session.token);
    try {
      await _api.request('DELETE', '/v1/session', token: session.token);
      return true;
    } on ApiFailure catch (error) {
      return error.status == 401;
    }
  }
}
