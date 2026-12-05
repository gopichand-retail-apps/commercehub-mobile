import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/api.dart';
import '../../shared/content.dart';
import '../../shared/widgets.dart';
import '../access/access_controller.dart';
import '../access/session.dart';
import 'case_models.dart';
import 'cases_repository.dart';

class CreateScreen extends ConsumerStatefulWidget {
  const CreateScreen({
    required this.session,
    required this.onCreated,
    required this.onBusy,
    super.key,
  });
  final Session session;
  final ValueChanged<CaseSummary> onCreated;
  final ValueChanged<bool> onBusy;

  @override
  ConsumerState<CreateScreen> createState() => _CreateScreenState();
}

class _CreateScreenState extends ConsumerState<CreateScreen> {
  final _subject = TextEditingController();
  final _reference = TextEditingController();
  final _subjectFocus = FocusNode();
  final _referenceFocus = FocusNode();
  Category _category = Category.other;
  Priority _priority = Priority.normal;
  String? _operationId;
  bool _busy = false;
  bool _ready = false;
  CopyKey? _error;
  CopyKey? _notice;
  CopyKey? _validation;

  CasesRepository get _repository => ref.read(casesRepositoryProvider);
  bool get _editable => _ready && _operationId == null && !_busy;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    try {
      final draft = await _repository.loadDraft(widget.session);
      if (!mounted) return;
      setState(() {
        _subject.text = draft.subject;
        _reference.text = draft.orderReference;
        _category = draft.category;
        _priority = draft.priority;
        _operationId = draft.operationId;
        _error = null;
        _ready = true;
      });
    } catch (error) {
      if (mounted) setState(() => _error = errorCopy(error));
    }
  }

  @override
  void dispose() {
    _subject.dispose();
    _reference.dispose();
    _subjectFocus.dispose();
    _referenceFocus.dispose();
    super.dispose();
  }

  CaseDraft get _draft => CaseDraft(
    subject: _subject.text,
    category: _category,
    priority: _priority,
    orderReference: _reference.text,
    operationId: _operationId,
  );

  void _setBusy(bool busy) {
    setState(() => _busy = busy);
    widget.onBusy(busy);
  }

  Future<void> _save({required bool submit}) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    _setBusy(true);
    setState(() {
      _error = null;
      _notice = null;
      _validation = null;
    });
    final draft = _draft;
    try {
      final subjectLength = draft.subject.trim().runes.length;
      final referenceLength = draft.orderReference.trim().runes.length;
      final controls = RegExp(r'[\x00-\x1F\x7F]');
      if (submit &&
          (subjectLength < 5 ||
              subjectLength > 120 ||
              controls.hasMatch(draft.subject))) {
        await _saveInvalid(draft, CopyKey.invalidSubject, _subjectFocus);
      } else if (submit &&
          (referenceLength > 64 || controls.hasMatch(draft.orderReference))) {
        await _saveInvalid(draft, CopyKey.invalidReference, _referenceFocus);
      } else if (submit) {
        final item = await _repository.submit(widget.session, draft);
        if (mounted) widget.onCreated(item);
      } else {
        await _repository.saveDraft(widget.session, draft);
        if (mounted) setState(() => _notice = CopyKey.draft);
      }
    } catch (error) {
      if (mounted) await _handleFailure(error);
    } finally {
      if (mounted) _setBusy(false);
    }
  }

  Future<void> _saveInvalid(
    CaseDraft draft,
    CopyKey message,
    FocusNode focus,
  ) async {
    await _repository.saveDraft(widget.session, draft);
    if (mounted) {
      setState(() => _validation = message);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) focus.requestFocus();
      });
    }
  }

  Future<void> _handleFailure(Object error) async {
    if (error is ApiFailure && error.status == 401) {
      await ref.read(accessProvider.notifier).accessLost(widget.session);
      return;
    }
    setState(() => _error = errorCopy(error));
    try {
      final saved = await _repository.loadDraft(widget.session);
      if (mounted) setState(() => _operationId = saved.operationId);
    } catch (_) {
      // Without a readable receipt key, block a second submit until secure storage is available.
      if (mounted) {
        setState(() {
          _ready = false;
          _error = CopyKey.storageError;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      final error = _error;
      return error == null
          ? const BusyIndicator()
          : StatusPanel(
              title: context.copy(error),
              action: context.copy(CopyKey.retry),
              onAction: _restore,
            );
    }
    return CenteredPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.copy(CopyKey.newCase),
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 24),
          TextField(
            key: const Key('case-subject'),
            controller: _subject,
            focusNode: _subjectFocus,
            enabled: _editable,
            maxLength: 120,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: context.copy(CopyKey.subject),
              errorText: _validation == CopyKey.invalidSubject
                  ? context.copy(CopyKey.invalidSubject)
                  : null,
            ),
          ),
          const SizedBox(height: 8),
          _selector(
            CopyKey.category,
            _category,
            Category.values,
            (item) => item.label,
            (item) => setState(() => _category = item),
          ),
          const SizedBox(height: 12),
          _selector(
            CopyKey.priority,
            _priority,
            Priority.values,
            (item) => item.label,
            (item) => setState(() => _priority = item),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _reference,
            focusNode: _referenceFocus,
            enabled: _editable,
            maxLength: 64,
            decoration: InputDecoration(
              labelText: context.copy(CopyKey.reference),
              helperText: context.copy(CopyKey.referenceHelp),
              helperMaxLines: 4,
              errorText: _validation == CopyKey.invalidReference
                  ? context.copy(CopyKey.invalidReference)
                  : null,
            ),
          ),
          const SizedBox(height: 16),
          if (_operationId != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: InlineNotice(context.copy(CopyKey.uncertain)),
            ),
          if (_error case final error?)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: InlineNotice(context.copy(error), error: true),
            ),
          if (_notice case final notice?)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: InlineNotice(context.copy(notice)),
            ),
          FilledButton(
            onPressed: _busy ? null : () => _save(submit: true),
            child: Text(
              context.copy(
                _busy
                    ? CopyKey.loading
                    : _operationId == null
                    ? CopyKey.create
                    : CopyKey.retrySave,
              ),
            ),
          ),
          if (_editable)
            TextButton(
              onPressed: () => _save(submit: false),
              child: Text(context.copy(CopyKey.saveDraft)),
            ),
        ],
      ),
    );
  }

  Widget _selector<T extends Enum>(
    CopyKey label,
    T selected,
    List<T> values,
    CopyKey Function(T) display,
    ValueChanged<T> onChange,
  ) => DropdownButtonFormField<T>(
    initialValue: selected,
    isExpanded: true,
    onChanged: _editable
        ? (item) {
            if (item != null) onChange(item);
          }
        : null,
    decoration: InputDecoration(labelText: context.copy(label)),
    items: [
      for (final item in values)
        DropdownMenuItem(value: item, child: Text(context.copy(display(item)))),
    ],
  );
}
