import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../shared/api.dart';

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
