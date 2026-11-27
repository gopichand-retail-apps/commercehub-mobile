import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/api.dart';
import 'access_repository.dart';
import 'session.dart';

final accessProvider = AsyncNotifierProvider<AccessController, Session?>(
  AccessController.new,
  retry: (count, error) => null,
);

class AccessController extends AsyncNotifier<Session?> {
  int _generation = 0;
  bool _locked = false;

  @override
  Future<Session?> build() => ref.watch(accessRepositoryProvider).restore();

  Future<void> signIn(String username, String password) async {
    if (_locked) return;
    _locked = true;
    final repository = ref.read(accessRepositoryProvider);
    try {
      final session = await repository.signIn(username, password);
      if (ref.mounted) state = AsyncData(session);
    } finally {
      _locked = false;
    }
  }

  Future<bool> signOut(Session session) async {
    if (_locked) return true;
    _locked = true;
    _generation++;
    final repository = ref.read(accessRepositoryProvider);
    try {
      final confirmed = await repository.signOut(session);
      if (ref.mounted) state = const AsyncData(null);
      return confirmed;
    } finally {
      _locked = false;
    }
  }

  Future<void> revalidate({required bool conceal}) async {
    final session = state.asData?.value;
    if (session == null || _locked) return;
    final ticket = ++_generation;
    final repository = ref.read(accessRepositoryProvider);
    try {
      final active = await repository.restore();
      if (ref.mounted && _generation == ticket && active == null) {
        state = AsyncData(active);
      }
    } catch (error, stack) {
      if (!ref.mounted || _generation != ticket) return;
      // Conceal on permission or storage errors. Network failure also conceals after a device lock.
      if (conceal ||
          !session.expiresAt.isAfter(DateTime.now()) ||
          (error is ApiFailure &&
              error.status != null &&
              error.status! < 500 &&
              error.status != 429)) {
        state = AsyncError(error, stack);
      }
    }
  }

  Future<void> accessLost() async {
    _generation++;
    state = const AsyncLoading();
    final result = await AsyncValue.guard(() async {
      await ref.read(accessRepositoryProvider).forget();
      return null;
    });
    if (ref.mounted) state = result;
  }
}
