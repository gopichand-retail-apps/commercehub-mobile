import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/api.dart';
import '../../shared/content.dart';
import '../access/access_controller.dart';
import 'case_models.dart';
import 'work_models.dart';

Future<JsonObject?> workDialog(
  BuildContext context,
  WorkAction action,
  CaseSummary item,
  List<StaffMember> members,
) => showDialog<JsonObject>(
  context: context,
  builder: (_) => _WorkDialog(action, item, members),
);

Future<bool> confirmWork(
  BuildContext context,
  CopyKey title,
  CopyKey details,
  CopyKey action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.copy(title)),
        content: Text(context.copy(details)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.copy(CopyKey.back)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.copy(action)),
          ),
        ],
      ),
    ) ??
    false;

class _WorkDialog extends ConsumerStatefulWidget {
  const _WorkDialog(this.action, this.item, this.members);
  final WorkAction action;
  final CaseSummary item;
  final List<StaffMember> members;

  @override
  ConsumerState<_WorkDialog> createState() => _WorkDialogState();
}

class _WorkDialogState extends ConsumerState<_WorkDialog> {
  final _reason = TextEditingController();
  final _form = GlobalKey<FormState>();
  Outcome _outcome = Outcome.solved;
  String? _assignee;
  late Priority _priority;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _priority = widget.item.priority;
    _lifecycle = AppLifecycleListener(onHide: _close);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(accessProvider, (_, access) {
      if (access.asData?.value == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _close());
      }
    });
    return AlertDialog(
      title: Text(context.copy(widget.action.label)),
      content: Form(
        key: _form,
        child: SingleChildScrollView(child: _inputs()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.copy(CopyKey.back)),
        ),
        FilledButton(
          onPressed: _canApply ? _apply : null,
          child: Text(context.copy(widget.action.label)),
        ),
      ],
    );
  }

  void _close() {
    if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
  }

  bool get _canApply => switch (widget.action) {
    WorkAction.assign => _assignee != null,
    WorkAction.setPriority => _priority != widget.item.priority,
    _ => true,
  };

  Widget _inputs() => switch (widget.action) {
    WorkAction.assign =>
      widget.members.isEmpty
          ? Text(context.copy(CopyKey.emptyAgentList))
          : DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _assignee,
              decoration: InputDecoration(
                labelText: context.copy(CopyKey.chooseAgent),
              ),
              items: [
                for (final member in widget.members)
                  if (member.id != widget.item.assigneeId)
                    DropdownMenuItem(
                      value: member.id,
                      child: Text(member.name, overflow: TextOverflow.ellipsis),
                    ),
              ],
              onChanged: (value) => setState(() => _assignee = value),
            ),
    WorkAction.setPriority => DropdownButtonFormField<Priority>(
      initialValue: _priority,
      isExpanded: true,
      decoration: InputDecoration(labelText: context.copy(CopyKey.priority)),
      items: [
        for (final value in Priority.values)
          DropdownMenuItem(
            value: value,
            child: Text(context.copy(value.label)),
          ),
      ],
      onChanged: (value) {
        if (value != null) setState(() => _priority = value);
      },
    ),
    _ => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.action == WorkAction.resolve) ...[
          DropdownButtonFormField<Outcome>(
            initialValue: _outcome,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: context.copy(CopyKey.outcome),
            ),
            items: [
              for (final value in Outcome.values)
                DropdownMenuItem(
                  value: value,
                  child: Text(context.copy(value.label)),
                ),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _outcome = value);
            },
          ),
          const SizedBox(height: 12),
        ],
        TextFormField(
          controller: _reason,
          minLines: 2,
          maxLines: 3,
          maxLength: 240,
          decoration: InputDecoration(labelText: context.copy(CopyKey.reason)),
          validator: (value) => (value ?? '').trim().runes.length < 8
              ? context.copy(CopyKey.reasonValidation)
              : null,
        ),
      ],
    ),
  };

  void _apply() {
    if (!(_form.currentState?.validate() ?? false)) return;
    final body = switch (widget.action) {
      WorkAction.assign => <String, Object?>{'assigneeId': _assignee},
      WorkAction.setPriority => <String, Object?>{'priority': _priority.name},
      WorkAction.resolve => <String, Object?>{
        'reason': _reason.text.trim(),
        'outcome': _outcome.name,
      },
      WorkAction.reopen => <String, Object?>{'reason': _reason.text.trim()},
      _ => <String, Object?>{},
    };
    Navigator.pop(context, body);
  }
}
