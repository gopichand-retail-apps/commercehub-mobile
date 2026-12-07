import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/api.dart';
import '../access/access_controller.dart';
import '../access/session.dart';
import 'case_models.dart';
import 'cases_repository.dart';

final inboxProvider =
    AsyncNotifierProvider.autoDispose<InboxController, CasePage>(
      InboxController.new,
      retry: (count, error) => null,
    );

final caseDetailProvider = FutureProvider.autoDispose
    .family<CaseDetail, String>((ref, id) async {
      final session = ref.watch(accessProvider).asData?.value;
      if (session == null) throw const ApiFailure('session_required');
      return ref.watch(casesRepositoryProvider).detail(session, id);
    }, retry: (count, error) => null);

class InboxController extends AsyncNotifier<CasePage> {
  CaseFilter filter = const CaseFilter();
  int _generation = 0;

  @override
  Future<CasePage> build() {
    _generation++;
    final session = ref.watch(accessProvider).asData?.value;
    if (session == null) return Future.value(const CasePage([], null));
    return ref.watch(casesRepositoryProvider).list(session, filter);
  }

  Future<void> reload({CaseFilter? next}) async {
    if (next != null) filter = next;
    final ticket = ++_generation;
    final session = _session;
    state = const AsyncLoading();
    final response = await AsyncValue.guard(
      () => ref.read(casesRepositoryProvider).list(session, filter),
    );
    if (_owns(session, ticket)) state = response;
  }

  Future<void> more() async {
    final page = state.asData?.value;
    final cursor = page?.cursor;
    if (page == null || cursor == null) return;
    final session = _session;
    final ticket = _generation;
    try {
      final next = await ref
          .read(casesRepositoryProvider)
          .list(session, filter, cursor);
      if (_owns(session, ticket) && identical(state.asData?.value, page)) {
        state = AsyncData(
          CasePage(
            List.unmodifiable([...page.items, ...next.items]),
            next.cursor,
          ),
        );
      }
    } on ApiFailure {
      if (_owns(session, ticket)) rethrow;
    }
  }

  bool _owns(Session session, int ticket) =>
      ref.mounted &&
      ticket == _generation &&
      ref.read(accessProvider).asData?.value?.accessKey == session.accessKey;

  Session get _session =>
      ref.read(accessProvider).asData?.value ??
      (throw const ApiFailure('session_required'));
}
