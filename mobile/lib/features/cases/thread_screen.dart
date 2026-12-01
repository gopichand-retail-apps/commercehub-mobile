import 'dart:async';
import 'dart:math';

import 'package:flutter/rendering.dart';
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
  const ThreadScreen(
    this.session,
    this.item, {
    required this.onDenied,
    super.key,
  });
  final ValueChanged<ApiFailure> onDenied;
  final Session session;
  final CaseSummary item;

  @override
  ConsumerState<ThreadScreen> createState() => _ThreadScreenState();
}

class _ThreadScreenState extends ConsumerState<ThreadScreen> {
  final _composer = TextEditingController();
  final _composerFocus = FocusNode();
  final _scroll = ScrollController();
  final _entryKeys = <int, GlobalKey>{};
  List<ThreadPage> _pages = const [];
  Iterable<ThreadEntry> get _entries => _pages.expand((page) => page.items);
  String? get _earlier => _pages.firstOrNull?.previousCursor;
  Audience _audience = Audience.internal;
  CorrectionTarget? _correction;
  String? _cursor;
  CopyKey? _error, _composeNotice;
  late final Timer _poll;
  Timer? _pollCooldown;
  int _pollDelaySeconds = 1;
  late final AppLifecycleListener _lifecycle;
  int _latestRevision = 0;
  int _generation = 0;
  int _readGeneration = 0;
  bool _hasMore = false;
  bool _reading = false;
  bool _sending = false;
  bool _paused = false;
  bool _resumeChecking = false;
  bool _initializedDraft = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: () {
        _paused = true;
        _readGeneration++;
        _reading = false;
      },
      onResume: () {
        _paused = false;
        setState(() => _resumeChecking = true);
        _load(verifyOnly: _cursor != null);
      },
    );
    _poll = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!_paused && _pollCooldown?.isActive != true) {
        _load(verifyOnly: _hasMore);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _poll.cancel();
    _pollCooldown?.cancel();
    _composer.dispose();
    _scroll.dispose();
    _composerFocus.dispose();
    super.dispose();
  }

  Future<void> _load({
    bool reset = false,
    bool earlier = false,
    bool verifyOnly = false,
  }) async {
    if (_reading || _paused) return;
    final session = widget.session;
    final caseId = widget.item.id;
    final generation = _generation;
    final read = ++_readGeneration;
    final latest = reset || _cursor == null;
    bool ownsRead() =>
        read == _readGeneration && _owns(session, caseId, generation);
    setState(() => _reading = true);
    try {
      final page = await ref
          .read(caseWorkRepositoryProvider)
          .thread(
            session,
            caseId,
            after: latest || earlier ? null : _cursor,
            before: earlier ? _earlier : null,
            latest: latest,
            verifyOnly: verifyOnly,
          );
      if (!ownsRead()) return;
      if (!verifyOnly) _merge(page, latest: latest, earlier: earlier);
      _pollCooldown?.cancel();
      _pollDelaySeconds = 1;
      setState(() {
        _latestRevision = page.caseRevision;
        _error = null;
        _resumeChecking = false;
      });
      if (page.caseRevision > widget.item.revision) refreshCase(ref, caseId);
    } catch (error) {
      if (ownsRead()) {
        if (error is ApiFailure && (error.uncertain || error.status == 429)) {
          _pollDelaySeconds = error.status == 429
              ? 60
              : min(_pollDelaySeconds * 2, 60);
          // Let the ordinary interval handle brief disconnects.
          if (_pollDelaySeconds > 5) {
            _pollCooldown?.cancel();
            _pollCooldown = Timer(Duration(seconds: _pollDelaySeconds), () {});
          }
        }
        await _failure(error, session);
      }
    } finally {
      if (ownsRead()) setState(() => _reading = false);
    }
  }

  void _merge(ThreadPage page, {required bool latest, required bool earlier}) {
    final first = page.items.firstOrNull?.sequence;
    final last = page.items.lastOrNull?.sequence;
    final oldFirst = _pages.firstOrNull?.items.first.sequence;
    final oldLast = _pages.lastOrNull?.items.last.sequence;
    if (!latest &&
        (earlier
            ? last == null || last + 1 != oldFirst
            : first != null && oldLast != null && first != oldLast + 1)) {
      throw const ApiFailure('invalid_response');
    }
    final pages = [
      if (!latest && !earlier) ..._pages,
      if (page.items.isNotEmpty) page,
      if (!latest && earlier) ..._pages,
    ];
    final entries = pages.expand((item) => item.items);
    var count = entries.length;
    var hasMore = earlier ? _hasMore : page.hasMore;
    while (count > 100) {
      count -= pages.removeAt(earlier ? pages.length - 1 : 0).items.length;
      if (earlier) hasMore = true;
    }
    final anchor = latest ? null : _anchor(entries);
    setState(() {
      _pages = pages;
      _cursor = pages.lastOrNull?.cursor ?? page.cursor;
      _hasMore = hasMore;
      final retained = entries.map((entry) => entry.sequence).toSet();
      _entryKeys.removeWhere((sequence, _) => !retained.contains(sequence));
    });
    if (anchor != null) {
      final (sequence, inset) = anchor;
      _restoreAnchor(sequence, inset);
    } else if (latest && page.previousCursor != null && last != null) {
      _restoreAnchor(last, 0);
    }
  }

  (int, double)? _anchor(Iterable<ThreadEntry> retained) {
    if (!_scroll.hasClients) return null;
    final candidates = retained
        .map((entry) => (entry.sequence, _entryOffset(entry.sequence)))
        .where((candidate) => candidate.$2 != null);
    for (final (sequence, offset) in candidates) {
      if (offset! >= _scroll.offset) return (sequence, offset - _scroll.offset);
    }
    final last = candidates.lastOrNull;
    return last == null ? null : (last.$1, last.$2! - _scroll.offset);
  }

  double? _entryOffset(int sequence) {
    final render = _entryKeys[sequence]?.currentContext?.findRenderObject();
    if (render == null || !render.attached) return null;
    return RenderAbstractViewport.maybeOf(render)
        ?.getOffsetToReveal(render, 0)
        .offset;
  }

  void _restoreAnchor(int sequence, double inset) {
    final generation = _generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _generation || !_scroll.hasClients) return;
      final offset = _entryOffset(sequence);
      if (offset == null) return;
      final position = _scroll.position;
      final target = (offset - inset).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if ((target - position.pixels).abs() > 0.5) _scroll.jumpTo(target);
    });
  }

  bool _owns(Session session, String caseId, int generation) =>
      mounted &&
      _generation == generation &&
      widget.item.id == caseId &&
      ref.read(accessProvider).asData?.value?.accessKey == session.accessKey;

  Future<void> _failure(
    Object error,
    Session session, {
    bool reading = true,
  }) async {
    if (error is ApiFailure &&
        (error.status == 401 || error.status == 403 || error.status == 404)) {
      _generation++;
      _pages = const [];
      _composer.clear();
      _composerFocus.unfocus();
      _correction = null;
      if (error.status == 401) {
        await ref.read(accessProvider.notifier).accessLost(session);
      } else {
        widget.onDenied(error);
      }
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
    final session = widget.session;
    final caseId = widget.item.id;
    final generation = _generation;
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
          session,
          caseId,
          text,
          correction: _correction,
        );
        if (_owns(session, caseId, generation)) {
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
        if (!_owns(session, caseId, generation)) {
          return;
        }
        await repository.submit(
          session,
          CaseOperation(caseId, CommandKind.message, {
            'plainText': text,
            'visibility': _audience.name,
            'expectedCaseRevision': revision,
            ...?_correction?.fields,
          }),
        );
        if (_owns(session, caseId, generation)) {
          _composer.clear();
          setState(() {
            _audience = Audience.internal;
            _correction = null;
            _composeNotice = CopyKey.messageRecorded;
          });
          await _load(reset: _hasMore);
        }
      }
    } catch (error) {
      if (_owns(session, caseId, generation)) {
        await _failure(error, session, reading: false);
        if (_owns(session, caseId, generation) &&
            error is ApiFailure &&
            error.code == 'stale_revision') {
          await _load(reset: _hasMore);
        }
      }
    } finally {
      if (_owns(session, caseId, generation)) {
        ref.invalidate(savedWorkProvider);
        setState(() => _sending = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_resumeChecking) {
      return _error == null
          ? const BusyIndicator()
          : Column(
              children: [
                InlineNotice(context.copy(_error!), error: true),
                OutlinedButton(
                  onPressed: _reading
                      ? null
                      : () => _load(verifyOnly: _cursor != null),
                  child: Text(context.copy(CopyKey.retry)),
                ),
              ],
            );
    }
    final saved = ref.watch(savedWorkProvider).asData;
    final slot = saved?.value;
    if (_cursor != null && saved != null && !_initializedDraft) {
      final session = widget.session;
      final caseId = widget.item.id;
      final generation = _generation;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_owns(session, caseId, generation) && !_initializedDraft) {
          _restoreComposer(slot);
        }
      });
    }
    final editable =
        saved != null &&
        !_sending &&
        (slot == null ||
            (!slot.pending &&
                slot.caseId == widget.item.id &&
                slot.kind == CommandKind.message));
    return Column(
      children: [
        if (_earlier != null || _hasMore)
          Wrap(
            spacing: 8,
            children: [
              if (_earlier != null)
                OutlinedButton(
                  onPressed: _reading ? null : () => _load(earlier: true),
                  child: Text(context.copy(CopyKey.earlierEntries)),
                ),
              if (_hasMore)
                OutlinedButton(
                  onPressed: _reading ? null : _load,
                  child: Text(context.copy(CopyKey.moreEntries)),
                ),
            ],
          ),
        if (_error case final error?)
          InlineNotice(context.copy(error), error: true),
        Expanded(child: _transcript(editable)),
      ],
    );
  }

  Widget _transcript(bool editable) => ListView(
    controller: _scroll,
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
      if (_reading && _entries.isEmpty && _cursor == null)
        const LinearProgressIndicator(),
      if (_entries.isEmpty && _cursor != null)
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(context.copy(CopyKey.noMessages)),
        ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final entry in _entries)
            KeyedSubtree(
              key: _entryKeys.putIfAbsent(entry.sequence, GlobalKey.new),
              child: ThreadEntryCard(
                entry,
                onCorrect:
                    editable &&
                        widget.item.status != CaseStatus.resolved &&
                        (entry.senderId == widget.session.id ||
                            widget.session.isSupervisor)
                    ? () => _correct(entry)
                    : null,
              ),
            ),
        ],
      ),
      if (_cursor != null) const Divider(height: 32),
      if (_cursor == null)
        const SizedBox.shrink()
      else if (widget.item.status == CaseStatus.resolved)
        Text(context.copy(CopyKey.resolvedThread))
      else
        _editor(editable),
    ],
  );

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
