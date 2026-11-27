import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/api.dart';
import '../../shared/content.dart';
import '../../shared/widgets.dart';
import '../access/access_controller.dart';
import '../access/session.dart';
import 'case_models.dart';
import 'case_work_panel.dart';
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

  @override
  Widget build(BuildContext context) {
    final provider = caseDetailProvider(widget.id);
    final detail = ref.watch(provider);
    ref.listen(provider, (_, value) {
      if (value.asError?.error case ApiFailure(status: 401)) {
        ref.read(accessProvider.notifier).accessLost();
      }
    });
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
                    onPressed: () => ref.invalidate(provider),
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
                    key: ValueKey(_threadKey),
                  )
                : _DetailBody(value, widget.session),
          ),
          PendingWork(
            widget.session,
            widget.id,
            onFinished: () => setState(() => _threadKey++),
          ),
        ],
      ),
      error: (error, _) =>
          FailurePanel(error: error, onRetry: () => ref.invalidate(provider)),
    );
  }
}

class _DetailBody extends StatelessWidget {
  const _DetailBody(this.detail, this.session);
  final CaseDetail detail;
  final Session session;

  @override
  Widget build(BuildContext context) {
    final item = detail.item;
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
          for (final event in detail.events) _HistoryEntry(event),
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
  const _HistoryEntry(this.event);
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
