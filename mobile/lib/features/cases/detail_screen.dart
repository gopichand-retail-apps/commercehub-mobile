import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/api.dart';
import '../../shared/content.dart';
import '../../shared/widgets.dart';
import '../access/access_controller.dart';
import '../access/session.dart';
import 'case_models.dart';
import 'case_work_panel.dart';
import 'cases_repository.dart';
import 'inbox_controller.dart';
import 'pending_work.dart';
import 'thread_screen.dart';
import 'work_models.dart';

class DetailScreen extends ConsumerStatefulWidget {
  const DetailScreen({required this.id, required this.session, super.key});
  final String id;
  final Session session;

  @override
  ConsumerState<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends ConsumerState<DetailScreen> {
  bool _thread = false;
  int _threadKey = 0;
  CaseHistoryPage? _loadedHistory;
  ApiFailure? _caseDenial;
  CopyKey? _historyError;
  bool _loadingEarlier = false;

  CaseHistoryPage _visibleHistory(CaseHistoryPage latest) {
    final loaded = _loadedHistory;
    if (loaded == null ||
        loaded.events.first.revision >= latest.events.first.revision ||
        loaded.events.last.revision + 1 < latest.events.first.revision) {
      return latest;
    }
    return CaseHistoryPage([
      ...loaded.events.takeWhile(
        (event) => event.revision < latest.events.first.revision,
      ),
      ...latest.events,
    ], loaded.cursor);
  }

  Future<void> _loadEarlier(CaseHistoryPage visible) async {
    final cursor = visible.cursor;
    if (cursor == null || _loadingEarlier) return;
    final session = widget.session;
    final caseId = widget.id;
    setState(() {
      _loadingEarlier = true;
      _historyError = null;
    });
    try {
      final earlier = await ref
          .read(casesRepositoryProvider)
          .earlier(session, caseId, cursor);
      if (!_ownsRequest(session, caseId)) return;
      if (earlier.events.last.revision + 1 != visible.events.first.revision ||
          earlier.cursor == cursor) {
        throw const ApiFailure('invalid_response');
      }
      setState(() {
        _loadedHistory = CaseHistoryPage([
          ...earlier.events,
          ...visible.events,
        ], earlier.cursor);
      });
    } on ApiFailure catch (error) {
      if (!_ownsRequest(session, caseId)) return;
      if (error.status == 401) {
        await ref.read(accessProvider.notifier).accessLost(session);
      } else if (error.status == 403 || error.status == 404) {
        _denyCase(error);
      } else {
        setState(
          () => _historyError = error.code == 'invalid_cursor'
              ? CopyKey.historyRefresh
              : error.copyKey,
        );
      }
    } finally {
      if (mounted) setState(() => _loadingEarlier = false);
    }
  }

  bool _ownsRequest(Session session, String caseId) =>
      mounted &&
      widget.id == caseId &&
      ref.read(accessProvider).asData?.value?.accessKey == session.accessKey;

  void _denyCase(ApiFailure error) => setState(() {
    _loadedHistory = null;
    _caseDenial = error;
  });

  void _refresh() {
    if (_historyError == CopyKey.historyRefresh) {
      setState(() {
        _historyError = null;
        _loadedHistory = null;
      });
    }
    ref.invalidate(caseDetailProvider(widget.id));
  }

  Future<void> _retryDeniedCase() async {
    final session = widget.session;
    final caseId = widget.id;
    try {
      final provider = caseDetailProvider(caseId);
      ref.invalidate(provider);
      await ref.read(provider.future);
      if (_ownsRequest(session, caseId)) setState(() => _caseDenial = null);
    } on ApiFailure catch (error) {
      if (_ownsRequest(session, caseId)) _denyCase(error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final provider = caseDetailProvider(widget.id);
    final detail = ref.watch(provider);
    ref.listen(provider, (_, value) {
      if (!_ownsRequest(session, widget.id)) return;
      if (value.asError?.error case final ApiFailure error) {
        if (error.status == 401) {
          ref.read(accessProvider.notifier).accessLost(session);
        } else if (error.status == 403 || error.status == 404) {
          _denyCase(error);
        }
      }
    });
    if (_caseDenial case final denial?) {
      return FailurePanel(error: denial, onRetry: _retryDeniedCase);
    }
    return detail.when(
      loading: () => const BusyIndicator(),
      data: (value) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ChoiceChip(
                  label: Text(context.copy(CopyKey.caseTab)),
                  selected: !_thread,
                  onSelected: (_) => setState(() => _thread = false),
                ),
                ChoiceChip(
                  label: Text(context.copy(CopyKey.thread)),
                  selected: _thread,
                  onSelected: (_) => setState(() => _thread = true),
                ),
                if (!_thread)
                  IconButton(
                    onPressed: _loadingEarlier ? null : _refresh,
                    tooltip: context.copy(CopyKey.refreshCase),
                    icon: const Icon(Icons.refresh),
                  ),
              ],
            ),
          ),
          Expanded(
            child: _thread
                ? ThreadScreen(
                    widget.session,
                    value.item,
                    onDenied: _denyCase,
                    key: ValueKey((_threadKey, session.role)),
                  )
                : _detailBody(value),
          ),
          PendingWork(
            widget.session,
            widget.id,
            onFinished: () => setState(() => _threadKey++),
          ),
        ],
      ),
      error: (error, _) => FailurePanel(error: error, onRetry: _refresh),
    );
  }

  Widget _detailBody(CaseDetail value) {
    final history = _visibleHistory(value.history);
    return _DetailBody(
      value.item,
      widget.session,
      history: history,
      historyAction: _loadingEarlier ? null : () => _loadEarlier(history),
      historyError: _historyError,
      historyStatus: _loadingEarlier
          ? CopyKey.loading
          : identical(history, value.history)
          ? null
          : history.cursor == null
          ? CopyKey.historyBeginning
          : CopyKey.earlierLoaded,
    );
  }
}

class _DetailBody extends StatelessWidget {
  const _DetailBody(
    this.item,
    this.session, {
    required this.history,
    this.historyAction,
    this.historyError,
    this.historyStatus,
  });
  final CaseSummary item;
  final Session session;
  final CaseHistoryPage history;
  final VoidCallback? historyAction;
  final CopyKey? historyError, historyStatus;

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    return CenteredPage(
      width: 660,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.copy(CopyKey.details), style: type.labelLarge),
          const SizedBox(height: 8),
          SelectableText(
            item.subject,
            style: type.headlineSmall?.copyWith(fontSize: 22),
          ),
          const SizedBox(height: 16),
          _fact(context, CopyKey.caseId, item.id),
          _fact(context, CopyKey.status, context.copy(item.status.label)),
          _fact(context, CopyKey.category, context.copy(item.category.label)),
          _fact(context, CopyKey.priority, context.copy(item.priority.label)),
          _fact(
            context,
            CopyKey.assignment,
            item.assigneeName ?? context.copy(CopyKey.unassigned),
          ),
          Text(
            context.copy(CopyKey.caseAge, {
              'date': localDate(context, item.updatedAt),
            }),
          ),
          CaseWorkPanel(session, item),
          const Divider(height: 32),
          Text(context.copy(CopyKey.context), style: type.titleLarge),
          const SizedBox(height: 8),
          if (item.orderReference case final reference?)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                context.copy(CopyKey.unverified, {'reference': reference}),
              ),
            ),
          Text(context.copy(CopyKey.contextOffline)),
          const Divider(height: 32),
          Text(context.copy(CopyKey.history), style: type.titleLarge),
          const SizedBox(height: 12),
          if (history.cursor != null)
            OutlinedButton(
              onPressed: historyAction,
              child: Text(context.copy(CopyKey.loadEarlier)),
            ),
          if (historyStatus case final status?)
            Semantics(liveRegion: true, child: Text(context.copy(status))),
          if (historyError case final error?)
            InlineNotice(context.copy(error), error: true),
          for (final event in history.events)
            _HistoryEntry(event, key: ValueKey(event.revision)),
        ],
      ),
    );
  }

  Widget _fact(BuildContext context, CopyKey label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.copy(label),
          style: Theme.of(context).textTheme.labelLarge,
        ),
        SelectableText(value),
      ],
    ),
  );
}

class _HistoryEntry extends StatelessWidget {
  const _HistoryEntry(this.event, {super.key});
  final CaseEvent event;

  @override
  Widget build(BuildContext context) {
    final outcome = event.details['outcome'];
    final reason = event.details['reason'];
    final label = Outcome.values
        .where((item) => item.name == outcome)
        .firstOrNull
        ?.label;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.copy(event.label),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(localDate(context, event.recordedAt)),
          if (label != null)
            Text(
              context.copy(CopyKey.historyOutcome, {
                'outcome': context.copy(label),
              }),
            ),
          if (reason is String) Text(reason),
        ],
      ),
    );
  }
}
