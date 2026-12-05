import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/api.dart';
import '../../shared/content.dart';
import '../../shared/widgets.dart';
import '../access/access_controller.dart';
import '../access/session.dart';
import 'case_models.dart';
import 'cases_repository.dart';
import 'create_screen.dart';
import 'detail_screen.dart';
import 'inbox_controller.dart';
import 'inbox_screen.dart';
import 'work_repository.dart';

class Workspace extends ConsumerStatefulWidget {
  const Workspace(this.session, {super.key});
  final Session session;

  @override
  ConsumerState<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends ConsumerState<Workspace> {
  final _pages = PageStorageBucket();
  String? _caseId;
  bool _creating = false;
  bool _busy = false;
  bool _signingOut = false;

  void _back() {
    if (_busy) return;
    setState(() {
      _creating = false;
      _caseId = null;
    });
  }

  void _opened(CaseSummary item) => setState(() => _caseId = item.id);

  void _created(CaseSummary item) {
    setState(() {
      _creating = false;
      _caseId = item.id;
      _busy = false;
    });
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(content: Text(context.copy(CopyKey.created))),
    );
    ref.read(inboxProvider.notifier).reload();
  }

  Future<void> _logout() async {
    if (_signingOut || _busy) return;
    setState(() => _signingOut = true);
    try {
      final session = widget.session;
      if (session.canWorkCases) {
        final draft = await ref
            .read(casesRepositoryProvider)
            .loadDraft(session);
        if (!mounted) return;
        final work = await ref.read(caseWorkRepositoryProvider).load(session);
        if (!mounted) return;
        if ((draft.operationId != null || work?.pending == true) &&
            !await _confirmLogout()) {
          return;
        }
      }
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      final label = context.copy(CopyKey.signOutOffline);
      if (!await ref.read(accessProvider.notifier).signOut(session)) {
        messenger.showSnackBar(SnackBar(content: Text(label)));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.copy(errorCopy(error)))));
      }
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  Future<bool> _confirmLogout() async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(context.copy(CopyKey.signOut)),
          content: Text(context.copy(CopyKey.discardPending)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(context.copy(CopyKey.back)),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(context.copy(CopyKey.signOut)),
            ),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final agent = widget.session.canWorkCases;
    if (agent) ref.watch(inboxProvider);
    final media = MediaQuery.of(context);
    final split = media.size.width >= 840 && media.textScaler.scale(16) <= 21;
    final back = _creating || (_caseId != null && !split);
    return PopScope(
      canPop: !back,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: back
              ? IconButton(
                  onPressed: _busy ? null : _back,
                  icon: const Icon(Icons.arrow_back),
                  tooltip: context.copy(CopyKey.back),
                )
              : null,
          title: Text(context.copy(CopyKey.appName)),
          actions: [
            if (!back)
              IconButton(
                onPressed: _signingOut ? null : _logout,
                icon: const Icon(Icons.logout),
                tooltip: context.copy(CopyKey.signOut),
              ),
          ],
        ),
        floatingActionButton: agent && !back
            ? FloatingActionButton.extended(
                onPressed: _signingOut
                    ? null
                    : () => setState(() => _creating = true),
                icon: const Icon(Icons.add),
                label: Text(context.copy(CopyKey.newCase)),
              )
            : null,
        body: SafeArea(
          child: PageStorage(bucket: _pages, child: _body(split, agent)),
        ),
      ),
    );
  }

  Widget _body(bool split, bool agent) {
    if (!agent) {
      return StatusPanel(
        title: context.copy(CopyKey.ownerTitle),
        message: context.copy(CopyKey.ownerInfo),
        icon: Icons.lock_outline,
      );
    }
    if (_creating) {
      return CreateScreen(
        session: widget.session,
        onCreated: _created,
        onBusy: (value) => setState(() => _busy = value),
      );
    }
    final id = _caseId;
    final savedCase = ref.watch(savedWorkProvider).asData?.value?.caseId;
    final inbox = InboxScreen(
      session: widget.session,
      onOpen: _opened,
      onOpenSaved: savedCase == null
          ? null
          : () => setState(() => _caseId = savedCase),
    );
    final detail = id == null
        ? StatusPanel(
            title: context.copy(CopyKey.selectCase),
            icon: Icons.article_outlined,
          )
        : DetailScreen(id: id, session: widget.session, key: ValueKey(id));
    if (!split) return id == null ? inbox : detail;
    return Row(
      children: [
        SizedBox(width: 380, child: inbox),
        const VerticalDivider(width: 1),
        Expanded(child: detail),
      ],
    );
  }
}
