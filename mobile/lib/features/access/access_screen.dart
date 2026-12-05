import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/api.dart';
import '../../shared/content.dart';
import '../../shared/widgets.dart';
import 'access_controller.dart';

class AccessScreen extends ConsumerStatefulWidget {
  const AccessScreen({super.key});
  @override
  ConsumerState<AccessScreen> createState() => _AccessScreenState();
}

class _AccessScreenState extends ConsumerState<AccessScreen> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  CopyKey? _error;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(accessProvider.notifier)
          .signIn(_username.text, _password.text);
    } catch (error) {
      if (mounted) setState(() => _error = errorCopy(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: CenteredPage(
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(
                      Icons.support_agent_outlined,
                      size: 32,
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  context.copy(CopyKey.appName),
                  style: textTheme.titleMedium?.copyWith(color: colors.primary),
                ),
                const SizedBox(height: 8),
                Text(
                  context.copy(CopyKey.accessTitle),
                  style: textTheme.headlineMedium,
                ),
                const SizedBox(height: 8),
                Text(context.copy(CopyKey.accessInfo)),
                const SizedBox(height: 24),
                TextField(
                  key: const Key('username'),
                  controller: _username,
                  enabled: !_busy,
                  autofillHints: const [AutofillHints.username],
                  autocorrect: false,
                  inputFormatters: [LengthLimitingTextInputFormatter(40)],
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: context.copy(CopyKey.username),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('password'),
                  controller: _password,
                  enabled: !_busy,
                  obscureText: true,
                  enableSuggestions: false,
                  autocorrect: false,
                  autofillHints: const [AutofillHints.password],
                  inputFormatters: [LengthLimitingTextInputFormatter(128)],
                  onSubmitted: (_) => _submit(),
                  decoration: InputDecoration(
                    labelText: context.copy(CopyKey.password),
                  ),
                ),
                if (_error case final error?) ...[
                  const SizedBox(height: 12),
                  InlineNotice(context.copy(error), error: true),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _busy ? null : _submit,
                  child: Text(
                    context.copy(_busy ? CopyKey.loading : CopyKey.signIn),
                  ),
                ),
                if (kDebugMode) ...[
                  const SizedBox(height: 16),
                  Text(
                    context.copy(CopyKey.environment),
                    style: textTheme.labelMedium,
                    textAlign: TextAlign.center,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
