import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/api.dart';
import '../../shared/content.dart';
import '../../shared/widgets.dart';
import '../access/access_controller.dart';
import '../access/session.dart';
import 'case_models.dart';
import 'case_work_panel.dart';
import 'thread_entry_card.dart';
import 'work_dialog.dart';
import 'work_models.dart';
import 'work_repository.dart';

class ThreadScreen extends ConsumerStatefulWidget {
  const ThreadScreen(this.session, this.item, {super.key});
  final Session session;
  final CaseSummary item;

  @override
  ConsumerState<ThreadScreen> createState() => _ThreadScreenState();
}

class _ThreadScreenState extends ConsumerState<ThreadScreen> {
  final _composer = TextEditingController();
  final _composerFocus = FocusNode();
  List<ThreadEntry> _entries = const [];
  Audience _audience = Audience.internal;
  CorrectionTarget? _correction;
  String? _cursor;
  CopyKey? _error, _composeNotice;
  late final Timer _poll;
  late final AppLifecycleListener _lifecycle;
  int _latestRevision = 0;
  bool _hasMore = false;
  bool _reading = false;
  bool _sending = false;
  bool _paused = false;
  bool _initializedDraft = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: () => _paused = true,
      onResume: () {
        _paused = false;
        if (!_hasMore) _load();
      },
    );
    _poll = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!_hasMore && !_paused) _load();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _poll.cancel();
    _composer.dispose();
    _composerFocus.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = false}) async {
    if (_reading || _paused) return;
    setState(() => _reading = true);
    try {
      final page = await ref
          .read(caseWorkRepositoryProvider)
          .thread(widget.session, widget.item.id, reset ? null : _cursor);
      if (!mounted) return;
      final records = [
        ...(reset ? const <ThreadEntry>[] : _entries),
        ...page.items,
      ];
      setState(() {
        _entries = records
            .skip(max(0, records.length - 100))
            .toList(growable: false);
        _cursor = page.cursor;
        _hasMore = page.hasMore;
        _latestRevision = page.caseRevision;
        _error = null;
      });
      if (page.caseRevision > widget.item.revision) {
        refreshCase(ref, widget.item.id);
      }
    } catch (error) {
      if (mounted) await _failure(error);
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<void> _failure(Object error, {bool reading = true}) async {
    if (error is ApiFailure && error.status == 401) {
      await ref.read(accessProvider.notifier).accessLost();
    } else {
      setState(() {
        if (reading) {
          _error = errorCopy(error);
        } else {
          _composeNotice = errorCopy(error);
        }
      });
    }
  }

  Future<void> _record({required bool draft}) async {
    if (_sending) return;
    final text = _composer.text.trim();
    final revision = max(_latestRevision, widget.item.revision);
    if (text.isEmpty || text.runes.length > 800) {
      setState(() => _composeNotice = CopyKey.messageValidation);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _sending = true;
      _composeNotice = null;
    });
    try {
      final repository = ref.read(caseWorkRepositoryProvider);
      if (draft) {
        await repository.keepDraft(
          widget.session,
          widget.item.id,
          text,
          correction: _correction,
        );
        if (mounted) {
          setState(() {
            _audience = _correction?.audience ?? Audience.internal;
            _composeNotice = CopyKey.draft;
          });
        }
      } else {
        if (_audience == Audience.public &&
            !await confirmWork(
              context,
              CopyKey.publicConfirmation,
              CopyKey.publicInfo,
              CopyKey.recordMessage,
            )) {
          return;
        }
        if (!mounted ||
            ref.read(accessProvider).asData?.value?.token !=
                widget.session.token) {
          return;
        }
        await repository.submit(
          widget.session,
          CaseOperation(widget.item.id, CommandKind.message, {
            'plainText': text,
            'visibility': _audience.name,
            'expectedCaseRevision': revision,
            ...?_correction?.fields,
          }),
        );
        if (mounted) {
          _composer.clear();
          setState(() {
            _audience = Audience.internal;
            _correction = null;
            _composeNotice = CopyKey.messageRecorded;
          });
          await _load();
        }
      }
    } catch (error) {
      if (mounted) {
        await _failure(error, reading: false);
        if (mounted && error is ApiFailure && error.code == 'stale_revision') {
          await _load();
        }
      }
    } finally {
      if (mounted) {
        ref.invalidate(savedWorkProvider);
        setState(() => _sending = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final saved = ref.watch(savedWorkProvider);
    if (saved.hasValue && !_initializedDraft) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_initializedDraft) _restoreComposer(saved.value);
      });
    }
    final slot = saved.value;
    final editable =
        saved.hasValue &&
        !_sending &&
        (slot == null ||
            (!slot.pending &&
                slot.caseId == widget.item.id &&
                slot.kind == CommandKind.message));
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.item.subject,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            IconButton(
              onPressed: _reading ? null : () => _load(reset: true),
              tooltip: context.copy(CopyKey.refreshThread),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        if (_error case final error?)
          InlineNotice(context.copy(error), error: true),
        if (_reading && _entries.isEmpty && _cursor == null)
          const LinearProgressIndicator(),
        if (_entries.isEmpty && _cursor != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(context.copy(CopyKey.noMessages)),
          ),
        for (final entry in _entries)
          ThreadEntryCard(
            entry,
            onCorrect:
                editable &&
                    widget.item.status != CaseStatus.resolved &&
                    (entry.senderId == widget.session.id ||
                        widget.session.isSupervisor)
                ? () => _correct(entry)
                : null,
          ),
        if (_hasMore)
          OutlinedButton(
            onPressed: _reading ? null : _load,
            child: Text(context.copy(CopyKey.moreEntries)),
          ),
        const Divider(height: 32),
        if (widget.item.status == CaseStatus.resolved)
          Text(context.copy(CopyKey.resolvedThread))
        else
          _editor(editable),
      ],
    );
  }

  void _restoreComposer(CaseOperation? slot) {
    _initializedDraft = true;
    if (slot?.caseId == widget.item.id &&
        slot?.kind == CommandKind.message &&
        _composer.text.isEmpty) {
      _composer.text = slot!.text;
      final correction = slot.correction;
      if (correction != null) {
        setState(() {
          _correction = correction;
          _audience = correction.audience;
        });
      }
    }
  }

  void _correct(ThreadEntry entry) {
    setState(() {
      _correction = CorrectionTarget(entry.id, entry.audience);
      _audience = entry.audience;
      _composeNotice = null;
    });
    _composerFocus.requestFocus();
  }

  void _cancelCorrection() => setState(() {
    _correction = null;
    _audience = Audience.internal;
    _composeNotice = null;
  });

  Widget _editor(bool editable) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_correction != null)
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text(context.copy(CopyKey.correctingEntry)),
            TextButton(
              onPressed: editable ? _cancelCorrection : null,
              child: Text(context.copy(CopyKey.cancelCorrection)),
            ),
          ],
        ),
      Wrap(
        spacing: 8,
        children: [
          for (final audience in Audience.values)
            ChoiceChip(
              label: Text(context.copy(audience.label)),
              selected: _audience == audience,
              onSelected: editable && _correction == null
                  ? (_) => setState(() => _audience = audience)
                  : null,
            ),
        ],
      ),
      const SizedBox(height: 12),
      TextField(
        key: const Key('case-thread-entry'),
        focusNode: _composerFocus,
        enabled: editable,
        controller: _composer,
        minLines: 2,
        maxLines: 5,
        maxLength: 800,
        decoration: InputDecoration(labelText: context.copy(CopyKey.compose)),
      ),
      if (_composeNotice case final notice?)
        InlineNotice(
          context.copy(notice),
          error: notice != CopyKey.messageRecorded && notice != CopyKey.draft,
        ),
      const SizedBox(height: 8),
      FilledButton(
        onPressed: editable ? () => _record(draft: false) : null,
        child: Text(
          context.copy(_sending ? CopyKey.loading : CopyKey.recordMessage),
        ),
      ),
      TextButton(
        onPressed: editable ? () => _record(draft: true) : null,
        child: Text(context.copy(CopyKey.saveDraft)),
      ),
    ],
  );
}
