import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/api.dart';
import '../../shared/content.dart';
import '../../shared/widgets.dart';
import '../access/access_controller.dart';
import '../access/session.dart';
import 'case_models.dart';
import 'work_models.dart';
import 'work_repository.dart';

class AssigneePicker extends ConsumerStatefulWidget {
  const AssigneePicker(
    this.session,
    this.item, {
    required this.onSelected,
    super.key,
  });

  final Session session;
  final CaseSummary item;
  final ValueChanged<String?> onSelected;

  @override
  ConsumerState<AssigneePicker> createState() => _AssigneePickerState();
}

class _AssigneePickerState extends ConsumerState<AssigneePicker> {
  final _query = TextEditingController();
  StaffPage? _page;
  ApiFailure? _error;
  bool _loading = true;
  int _generation = 0;
  String _search = '';
  String? _requestedCursor, _selected;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load(null);
    });
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _load(String? cursor) async {
    final session = widget.session;
    final search = _search;
    final generation = ++_generation;
    widget.onSelected(null);
    setState(() {
      _requestedCursor = cursor;
      _selected = null;
      _loading = true;
      _error = null;
    });
    try {
      final page = await ref
          .read(caseWorkRepositoryProvider)
          .agents(session, search, cursor);
      if (_owns(session, generation)) {
        setState(() {
          _page = page;
          _loading = false;
        });
      }
    } on ApiFailure catch (error) {
      if (!_owns(session, generation)) return;
      if (error.status == 401) {
        await ref.read(accessProvider.notifier).accessLost(session);
        return;
      }
      setState(() {
        _page = null;
        _error = error;
        _loading = false;
      });
      if (error.status == 403) {
        await ref.read(accessProvider.notifier).revalidate(conceal: false);
      }
    }
  }

  bool _owns(Session session, int generation) =>
      mounted &&
      generation == _generation &&
      ref.read(accessProvider).asData?.value?.accessKey == session.accessKey;

  void _applySearch(String input) {
    FocusScope.of(context).unfocus();
    _search = input.trim();
    _load(null);
  }

  @override
  Widget build(BuildContext context) {
    final page = _page;
    final members = page?.items.where(
      (member) => member.id != widget.item.assigneeId,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(context.copy(CopyKey.assignment)),
        Text(widget.item.assigneeName ?? context.copy(CopyKey.unassigned)),
        const SizedBox(height: 12),
        TextField(
          key: const Key('assignee-search'),
          controller: _query,
          maxLength: 40,
          textInputAction: TextInputAction.search,
          onSubmitted: _applySearch,
          decoration: InputDecoration(
            labelText: context.copy(CopyKey.searchStaff),
            suffixIcon: IconButton(
              tooltip: context.copy(CopyKey.searchStaff),
              onPressed: () => _applySearch(_query.text),
              icon: const Icon(Icons.search),
            ),
          ),
        ),
        if (_loading)
          const LinearProgressIndicator()
        else if (_error case final error?)
          FailurePanel(error: error, onRetry: () => _load(_requestedCursor))
        else if (members != null) ...[
          if (_requestedCursor != null || page?.cursor != null)
            Wrap(
              spacing: 8,
              children: [
                if (_requestedCursor != null)
                  TextButton(
                    onPressed: () => _load(null),
                    child: Text(context.copy(CopyKey.firstStaffPage)),
                  ),
                if (page?.cursor case final cursor?)
                  OutlinedButton(
                    onPressed: () => _load(cursor),
                    child: Text(context.copy(CopyKey.moreStaff)),
                  ),
              ],
            ),
          if (members.isEmpty)
            Text(context.copy(CopyKey.emptyAgentList))
          else
            Text(context.copy(CopyKey.chooseAgent)),
          for (final member in members)
            ListTile(
              key: ValueKey(member.id),
              title: Text(member.name),
              selected: _selected == member.id,
              trailing: _selected == member.id ? const Icon(Icons.check) : null,
              onTap: () {
                setState(() => _selected = member.id);
                widget.onSelected(member.id);
              },
            ),
        ],
      ],
    );
  }
}
