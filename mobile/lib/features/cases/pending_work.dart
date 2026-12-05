import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/api.dart';
import '../../shared/content.dart';
import '../../shared/widgets.dart';
import '../access/access_controller.dart';
import '../access/session.dart';
import 'case_work_panel.dart';
import 'work_dialog.dart';
import 'work_models.dart';
import 'work_repository.dart';

class PendingWork extends ConsumerStatefulWidget {
  const PendingWork(
    this.session,
    this.caseId, {
    required this.onFinished,
    super.key,
  });
  final Session session;
  final String caseId;
  final VoidCallback onFinished;

  @override
  ConsumerState<PendingWork> createState() => _PendingWorkState();
}

class _PendingWorkState extends ConsumerState<PendingWork> {
  bool _busy = false;
  CopyKey? _error;

  Future<void> _apply(CaseOperation operation, {required bool discard}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final repository = ref.read(caseWorkRepositoryProvider);
      if (discard) {
        if (!await confirmWork(
          context,
          CopyKey.discardWork,
          CopyKey.discardWorkInfo,
          CopyKey.discardWork,
        )) {
          return;
        }
        if (!mounted) return;
        await repository.discard(widget.session);
      } else {
        await repository.submit(widget.session, operation);
      }
      if (mounted) {
        widget.onFinished();
        if (!discard) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                context.copy(
                  operation.kind == CommandKind.message
                      ? CopyKey.messageRecorded
                      : CopyKey.updatedCase,
                ),
              ),
            ),
          );
        }
      }
    } catch (error) {
      if (!mounted) return;
      if (error is ApiFailure && error.status == 401) {
        await ref.read(accessProvider.notifier).accessLost(widget.session);
      } else {
        setState(() => _error = errorCopy(error));
      }
    } finally {
      if (mounted) {
        ref.invalidate(savedWorkProvider);
        refreshCase(ref, widget.caseId);
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final saved = ref.watch(savedWorkProvider);
    final slot = saved.value;
    final readError = saved.asError?.error;
    if (readError != null) {
      return OutlinedButton(
        onPressed: () => ref.invalidate(savedWorkProvider),
        child: Text(context.copy(errorCopy(readError))),
      );
    }
    if (slot == null && _error == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_error case final error?)
            InlineNotice(context.copy(error), error: true),
          if (slot != null && slot.caseId != widget.caseId)
            Text(context.copy(CopyKey.pendingElsewhere)),
          if (slot != null && slot.caseId == widget.caseId) ...[
            Text(
              context.copy(slot.pending ? CopyKey.uncertain : CopyKey.draft),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (slot.pending)
                  FilledButton(
                    onPressed: _busy
                        ? null
                        : () => _apply(slot, discard: false),
                    child: Text(context.copy(CopyKey.retryWork)),
                  ),
                TextButton(
                  onPressed: _busy ? null : () => _apply(slot, discard: true),
                  child: Text(context.copy(CopyKey.discardWork)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
