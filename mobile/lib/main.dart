import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'features/access/access_controller.dart';
import 'features/access/access_screen.dart';
import 'features/cases/workspace.dart';
import 'shared/content.dart';
import 'shared/content_fallback.dart';
import 'shared/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Content content;
  try {
    content = await Content.load(rootBundle);
  } catch (_) {
    content = Content.parse(bundledFallback);
  }
  runApp(ProviderScope(child: SupportFlow(content: content)));
}

class SupportFlow extends StatelessWidget {
  const SupportFlow({required this.content, this.locale, super.key});
  final Content content;
  final Locale? locale;

  @override
  Widget build(BuildContext context) => ContentScope(
    content: content,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      onGenerateTitle: (context) => context.copy(CopyKey.appName),
      theme: supportTheme(Brightness.light),
      darkTheme: supportTheme(Brightness.dark),
      locale: locale,
      supportedLocales: content.locales,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: const AccessGate(),
    ),
  );
}

class AccessGate extends ConsumerStatefulWidget {
  const AccessGate({super.key});
  @override
  ConsumerState<AccessGate> createState() => _AccessGateState();
}

class _AccessGateState extends ConsumerState<AccessGate> {
  late final AppLifecycleListener _lifecycle;
  late final Timer _permissionCheck;
  bool _concealed = false;
  int _lifecycleVersion = 0;
  int _workspaceVersion = 0;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: _conceal,
      onPause: _conceal,
      onResume: _resume,
    );
    _permissionCheck = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!_concealed) {
        ref.read(accessProvider.notifier).revalidate(conceal: false);
      }
    });
  }

  void _conceal() {
    _lifecycleVersion++;
    if (!_concealed) setState(() => _concealed = true);
  }

  Future<void> _resume() async {
    _conceal();
    final version = _lifecycleVersion;
    await ref.read(accessProvider.notifier).revalidate(conceal: true);
    if (mounted && version == _lifecycleVersion) {
      setState(() => _concealed = false);
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _permissionCheck.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(accessProvider);
    ref.listen(accessProvider, (previous, next) {
      if (previous?.asData?.value?.scopeKey != next.asData?.value?.scopeKey) {
        _workspaceVersion++;
      }
    });
    final page = access.when(
      skipLoadingOnRefresh: false,
      data: (session) => session == null
          ? const AccessScreen()
          : Workspace(session, key: ValueKey(_workspaceVersion)),
      loading: () => const Scaffold(body: BusyIndicator()),
      error: (error, _) => Scaffold(
        appBar: AppBar(
          actions: [
            TextButton(
              onPressed: () => ref.read(accessProvider.notifier).accessLost(),
              child: Text(context.copy(CopyKey.signOut)),
            ),
          ],
        ),
        body: FailurePanel(
          error: error,
          onRetry: () => ref.invalidate(accessProvider),
        ),
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        Visibility(
          visible: !_concealed,
          maintainState: true,
          child: ExcludeFocus(excluding: _concealed, child: page),
        ),
        if (_concealed)
          Scaffold(
            body: StatusPanel(
              title: context.copy(CopyKey.resume),
              message: context.copy(CopyKey.privateMode),
              icon: Icons.lock_outline,
            ),
          ),
      ],
    );
  }
}
