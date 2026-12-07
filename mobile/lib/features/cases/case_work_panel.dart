import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/api.dart';
import '../../shared/content.dart';
import '../access/access_controller.dart';
import '../access/session.dart';
import 'case_models.dart';
import 'inbox_controller.dart';
import 'work_dialog.dart';
import 'work_models.dart';
import 'work_repository.dart';

class CaseWorkPanel extends ConsumerStatefulWidget {
  const CaseWorkPanel(this.session, this.item, {super.key});
  final Session session;
  final CaseSummary item;

  @override
  ConsumerState<CaseWorkPanel> createState() => _CaseWorkPanelState();
}

class _CaseWorkPanelState extends ConsumerState<CaseWorkPanel> {
  bool _busy = false;

  Iterable<WorkAction> get _actions sync* {
    final item = widget.item;
    final supervisor = widget.session.isSupervisor;
    final mine = item.assigneeId == widget.session.id;
    if (item.status == CaseStatus.open) yield WorkAction.claim;
    if (supervisor && item.status != CaseStatus.resolved) {
      yield WorkAction.assign;
    }
    if ((mine || supervisor) && item.status == CaseStatus.assigned) {
      yield WorkAction.start;
    }
    if ((mine || supervisor) && item.status == CaseStatus.inProgress) {
      yield WorkAction.resolve;
    }
    if (supervisor && item.status == CaseStatus.resolved) {
      yield WorkAction.reopen;
    }
    if (supervisor) yield WorkAction.setPriority;
  }

  Future<void> _apply(WorkAction action) async {
    if (_busy) return;
    final item = widget.item;
    final session = widget.session;
    setState(() => _busy = true);
    try {
      final repository = ref.read(caseWorkRepositoryProvider);
      final extra = action == WorkAction.claim || action == WorkAction.start
          ? const <String, Object?>{}
          : await workDialog(context, action, item, session);
      if (!mounted ||
          extra == null ||
          widget.item.id != item.id ||
          ref.read(accessProvider).asData?.value?.accessKey !=
              session.accessKey) {
        return;
      }
      await repository.submit(
        session,
        CaseOperation(item.id, CommandKind.action, {
          'action': action.name,
          'expectedCaseRevision': item.revision,
          ...extra,
        }),
      );
      if (mounted) _notice(CopyKey.updatedCase);
    } catch (error) {
      if (!mounted) return;
      if (error is ApiFailure && error.status == 401) {
        await ref.read(accessProvider.notifier).accessLost(session);
      } else {
        _notice(errorCopy(error));
      }
    } finally {
      if (mounted) {
        ref.invalidate(savedWorkProvider);
        refreshCase(ref, item.id);
        setState(() => _busy = false);
      }
    }
  }

  void _notice(CopyKey label) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.copy(label))));

  @override
  Widget build(BuildContext context) {
    final saved = ref.watch(savedWorkProvider);
    final actions = _actions.toList();
    if (actions.isEmpty) return const SizedBox.shrink();
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text(context.copy(CopyKey.actions)),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final action in actions)
              OutlinedButton(
                onPressed: !_busy && saved.hasValue && saved.value == null
                    ? () => _apply(action)
                    : null,
                child: Text(context.copy(action.label)),
              ),
          ],
        ),
      ],
    );
  }
}

void refreshCase(WidgetRef ref, String id) {
  if (ref.read(accessProvider).asData?.value?.canWorkCases != true) return;
  ref.invalidate(caseDetailProvider(id));
  ref.read(inboxProvider.notifier).reload();
}
