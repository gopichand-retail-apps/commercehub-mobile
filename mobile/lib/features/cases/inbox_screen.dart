import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/api.dart';
import '../../shared/content.dart';
import '../../shared/widgets.dart';
import '../access/access_controller.dart';
import '../access/session.dart';
import 'case_models.dart';
import 'inbox_controller.dart';

class InboxScreen extends ConsumerStatefulWidget {
  const InboxScreen({
    required this.session,
    required this.onOpen,
    this.onOpenSaved,
    super.key,
  });
  final Session session;
  final ValueChanged<CaseSummary> onOpen;
  final VoidCallback? onOpenSaved;
  @override
  ConsumerState<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends ConsumerState<InboxScreen> {
  final _search = TextEditingController();
  Priority? _priority;
  CaseStatus? _status;
  AssignmentFilter? _assignment;
  bool _more = false;
  bool _loadingNext = false;
  CopyKey? _pageError;

  @override
  void initState() {
    super.initState();
    final filter = ref.read(inboxProvider.notifier).filter;
    _search.text = filter.search;
    _priority = filter.priority;
    _status = filter.status;
    _assignment = filter.assignment;
    _more = filter.active;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _apply() async {
    FocusScope.of(context).unfocus();
    setState(() => _pageError = null);
    await ref
        .read(inboxProvider.notifier)
        .reload(
          next: CaseFilter(
            search: _search.text.trim(),
            priority: _priority,
            status: _status,
            assignment: _assignment,
          ),
        );
  }

  Future<void> _next() async {
    if (_loadingNext) return;
    setState(() {
      _loadingNext = true;
      _pageError = null;
    });
    try {
      await ref.read(inboxProvider.notifier).more();
    } on ApiFailure catch (error) {
      if (error.status == 401 && mounted) {
        await ref.read(accessProvider.notifier).accessLost(widget.session);
      }
      if (mounted) setState(() => _pageError = error.copyKey);
    } finally {
      if (mounted) setState(() => _loadingNext = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final page = ref.watch(inboxProvider);
    final controller = ref.read(inboxProvider.notifier);
    ref.listen(inboxProvider, (_, value) {
      if (value.asError?.error case ApiFailure(status: 401)) {
        ref.read(accessProvider.notifier).accessLost(widget.session);
      }
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.copy(CopyKey.inbox),
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    Text(
                      context.copy(CopyKey.inboxInfo, {
                        'business': widget.session.businessName,
                        'site': widget.session.siteName,
                      }),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: context.copy(CopyKey.refresh),
                onPressed: page.isLoading ? null : controller.reload,
                icon: const Icon(Icons.refresh),
              ),
              IconButton(
                tooltip: context.copy(CopyKey.filters),
                onPressed: () => setState(() => _more = !_more),
                icon: Icon(
                  _more ? Icons.filter_alt : Icons.filter_alt_outlined,
                ),
              ),
            ],
          ),
        ),
        if (_more) _filters(),
        if (widget.onOpenSaved != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: widget.onOpenSaved,
              child: Text(context.copy(CopyKey.pendingCase)),
            ),
          ),
        Expanded(
          child: page.when(
            loading: () => const BusyIndicator(),
            error: (error, _) =>
                FailurePanel(error: error, onRetry: controller.reload),
            data: (value) => _results(value, controller.filter.active),
          ),
        ),
      ],
    );
  }

  Widget _filters() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
    child: Column(
      children: [
        TextField(
          controller: _search,
          maxLength: 80,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _apply(),
          decoration: InputDecoration(
            labelText: context.copy(CopyKey.search),
            counterText: '',
            prefixIcon: const Icon(Icons.search),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            DropdownButton<Priority?>(
              value: _priority,
              onChanged: (value) => setState(() => _priority = value),
              items: [
                DropdownMenuItem<Priority?>(
                  value: null,
                  child: Text(context.copy(CopyKey.anyPriority)),
                ),
                for (final priority in Priority.values)
                  DropdownMenuItem<Priority?>(
                    value: priority,
                    child: Text(context.copy(priority.label)),
                  ),
              ],
            ),
            DropdownButton<CaseStatus?>(
              value: _status,
              onChanged: (value) => setState(() => _status = value),
              items: [
                DropdownMenuItem<CaseStatus?>(
                  value: null,
                  child: Text(context.copy(CopyKey.anyStatus)),
                ),
                for (final value in CaseStatus.values)
                  DropdownMenuItem<CaseStatus?>(
                    value: value,
                    child: Text(context.copy(value.label)),
                  ),
              ],
            ),
            DropdownButton<AssignmentFilter?>(
              value: _assignment,
              onChanged: (value) => setState(() => _assignment = value),
              items: [
                DropdownMenuItem<AssignmentFilter?>(
                  value: null,
                  child: Text(context.copy(CopyKey.anyAssignment)),
                ),
                DropdownMenuItem<AssignmentFilter?>(
                  value: AssignmentFilter.mine,
                  child: Text(context.copy(CopyKey.mine)),
                ),
                DropdownMenuItem<AssignmentFilter?>(
                  value: AssignmentFilter.unassigned,
                  child: Text(context.copy(CopyKey.unassigned)),
                ),
              ],
            ),
            OutlinedButton(
              onPressed: _apply,
              child: Text(context.copy(CopyKey.applyFilters)),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _results(CasePage page, bool filtered) {
    if (page.items.isEmpty) {
      return StatusPanel(
        icon: Icons.inbox_outlined,
        title: context.copy(filtered ? CopyKey.noMatches : CopyKey.emptyTitle),
        message: filtered ? null : context.copy(CopyKey.emptyInfo),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      key: const PageStorageKey('inbox'),
      children: [
        for (final item in page.items)
          _CaseRow(item: item, onPressed: () => widget.onOpen(item)),
        if (_pageError case final error?)
          Padding(
            padding: const EdgeInsets.all(12),
            child: InlineNotice(context.copy(error), error: true),
          ),
        if (page.cursor != null)
          OutlinedButton(
            onPressed: _loadingNext ? null : _next,
            child: Text(
              context.copy(_loadingNext ? CopyKey.loading : CopyKey.loadMore),
            ),
          ),
      ],
    );
  }
}

class _CaseRow extends StatelessWidget {
  const _CaseRow({required this.item, required this.onPressed});
  final CaseSummary item;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 8),
    elevation: 0,
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    child: ListTile(
      minVerticalPadding: 12,
      minTileHeight: 72,
      onTap: onPressed,
      title: Text(item.subject, style: Theme.of(context).textTheme.titleMedium),
      subtitle: Wrap(
        spacing: 12,
        runSpacing: 4,
        children: [
          Text(context.copy(item.priority.label)),
          Text(context.copy(item.status.label)),
          Text(item.assigneeName ?? context.copy(CopyKey.unassigned)),
          Text(
            context.copy(CopyKey.caseAge, {
              'date': localDate(context, item.updatedAt),
            }),
          ),
        ],
      ),
      trailing: const Icon(Icons.chevron_right),
    ),
  );
}
