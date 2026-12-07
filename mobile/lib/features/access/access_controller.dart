import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/api.dart';
import 'access_repository.dart';
import 'session.dart';
import 'workforce_config.dart';

final accessProvider = AsyncNotifierProvider<AccessController, Session?>(
  AccessController.new,
  retry: (count, error) => null,
);

class AccessController extends AsyncNotifier<Session?> {
  int _generation = 0;
  bool _locked = false;

  @override
  Future<Session?> build() async {
    final repository = ref.watch(accessRepositoryProvider);
    final session = await repository.restore();
    if (session != null) await repository.alignDraftScope(session);
    return session;
  }

  Future<void> signIn(String username, String password) =>
      _signIn((repository) => repository.signIn(username, password));

  Future<void> signInWorkforce(WorkforceProvider provider) =>
      _signIn((repository) => repository.signInWorkforce(provider));

  Future<void> _signIn(
    Future<Session?> Function(AccessRepository) authenticate,
  ) async {
    if (_locked) return;
    _locked = true;
    _generation++;
    final repository = ref.read(accessRepositoryProvider);
    try {
      final session = await authenticate(repository);
      if (ref.mounted && session != null) state = AsyncData(session);
    } finally {
      _locked = false;
    }
  }

  Future<bool> signOut(Session session) async {
    if (_locked || state.asData?.value?.token != session.token) return true;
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
      if (!ref.mounted || _generation != ticket) return;
      if (active == null) {
        state = const AsyncData(null);
      } else if (active.token == session.token &&
          !active.hasSameProfile(session)) {
        if (active.scopeKey == session.scopeKey) {
          state = AsyncData(active);
        } else {
          await _changeScope(repository, active, ticket);
        }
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

  Future<void> _changeScope(
    AccessRepository repository,
    Session active,
    int ticket,
  ) async {
    _locked = true;
    state = const AsyncLoading();
    try {
      final result = await AsyncValue.guard(() async {
        await repository.alignDraftScope(active);
        return active;
      });
      if (ref.mounted && _generation == ticket) state = result;
    } finally {
      _locked = false;
    }
  }

  Future<void> accessLost([Session? expected]) async {
    if (_locked ||
        (expected != null && state.asData?.value?.token != expected.token)) {
      return;
    }
    _locked = true;
    final ticket = ++_generation;
    final repository = ref.read(accessRepositoryProvider);
    state = const AsyncLoading();
    try {
      final result = await AsyncValue.guard<Session?>(() async {
        if (expected == null) {
          await repository.forget();
        } else {
          await repository.forgetIfCurrent(expected.token);
        }
        return null;
      });
      if (ref.mounted && _generation == ticket) state = result;
    } finally {
      _locked = false;
    }
  }
}
