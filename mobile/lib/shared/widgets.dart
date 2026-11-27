import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'content.dart';

const ink = Color(0xFF19344D);
const accent = Color(0xFF165F74);
const paper = Color(0xFFF7F9FA);
const darkSurface = Color(0xFF12212B);
const darkInk = Color(0xFFE5F2F7);
const darkAccent = Color(0xFF84D6E8);

ThemeData supportTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(
    seedColor: dark ? darkAccent : accent,
    brightness: brightness,
    primary: dark ? darkAccent : accent,
    surface: dark ? darkSurface : paper,
    onSurface: dark ? darkInk : ink,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    inputDecorationTheme: const InputDecorationTheme(
      border: OutlineInputBorder(),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
  );
}

class CenteredPage extends StatelessWidget {
  const CenteredPage({required this.child, this.width = 520, super.key});
  final Widget child;
  final double width;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: SizedBox(width: double.infinity, child: child),
      ),
    ),
  );
}

class BusyIndicator extends StatelessWidget {
  const BusyIndicator({super.key});
  @override
  Widget build(BuildContext context) => Center(
    child: CircularProgressIndicator(
      semanticsLabel: context.copy(CopyKey.loading),
    ),
  );
}

class StatusPanel extends StatelessWidget {
  const StatusPanel({
    required this.title,
    this.message,
    this.icon = Icons.info_outline,
    this.action,
    this.onAction,
    super.key,
  });
  final String title;
  final String? message;
  final IconData icon;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => CenteredPage(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 36, color: Theme.of(context).colorScheme.primary),
        const SizedBox(height: 16),
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        if (message != null) ...[const SizedBox(height: 8), Text(message!)],
        if (action != null) ...[
          const SizedBox(height: 16),
          OutlinedButton(onPressed: onAction, child: Text(action!)),
        ],
      ],
    ),
  );
}

class FailurePanel extends StatelessWidget {
  const FailurePanel({required this.error, required this.onRetry, super.key});
  final Object error;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => StatusPanel(
    title: context.copy(errorCopy(error)),
    icon: Icons.error_outline,
    action: context.copy(CopyKey.retry),
    onAction: onRetry,
  );
}

class InlineNotice extends StatelessWidget {
  const InlineNotice(this.label, {this.error = false, super.key});
  final String label;
  final bool error;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Text(
        label,
        style: TextStyle(color: error ? scheme.error : scheme.primary),
      ),
    );
  }
}

String localDate(BuildContext context, DateTime instant) {
  final locale = MaterialLocalizations.of(context);
  final time = instant.toLocal();
  return context.copy(CopyKey.dateLabel, {
    'date': locale.formatMediumDate(time),
    'time': locale.formatTimeOfDay(TimeOfDay.fromDateTime(time)),
  });
}
