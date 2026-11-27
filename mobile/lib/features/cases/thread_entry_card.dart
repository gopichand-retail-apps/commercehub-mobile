import 'package:material_ui/material_ui.dart';

import '../../shared/content.dart';
import '../../shared/widgets.dart';
import 'work_models.dart';

class ThreadEntryCard extends StatelessWidget {
  const ThreadEntryCard(this.item, {this.onCorrect, super.key});
  final ThreadEntry item;
  final VoidCallback? onCorrect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final internal = item.audience == Audience.internal;
    final light = theme.brightness == Brightness.light;
    final surface = internal
        ? (light
              ? const Color(0xFFFFF2CA)
              : theme.colorScheme.tertiaryContainer)
        : theme.colorScheme.surfaceContainerLow;
    final ink = internal && !light
        ? theme.colorScheme.onTertiaryContainer
        : theme.colorScheme.onSurface;
    return Card(
      color: surface,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (internal) ...[
                  Icon(Icons.lock_outline, size: 16, color: ink),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    context.copy(item.audience.label),
                    style: theme.textTheme.labelLarge?.copyWith(color: ink),
                  ),
                ),
              ],
            ),
            Text(
              context.copy(CopyKey.entryBy, {
                'name': item.senderName,
                'date': localDate(context, item.committedAt),
              }),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: ink,
                fontSize: 14,
              ),
            ),
            Text(
              context.copy(CopyKey.threadEntryNumber, {
                'number': MaterialLocalizations.of(context)
                    .formatDecimal(item.sequence),
              }),
              style: theme.textTheme.labelMedium?.copyWith(color: ink),
            ),
            if (item.correctsSequence case final previous?)
              Semantics(
                container: true,
                child: Text(
                  context.copy(CopyKey.correctionLink, {
                    'number': MaterialLocalizations.of(context)
                        .formatDecimal(previous),
                  }),
                  style: theme.textTheme.labelMedium?.copyWith(color: ink),
                ),
              ),
            const SizedBox(height: 8),
            SelectableText(
              item.plainText,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: ink,
                fontSize: 16,
              ),
            ),
            if (onCorrect != null)
              TextButton(
                onPressed: onCorrect,
                child: Text(
                  context.copy(CopyKey.correctEntry, {
                    'number': MaterialLocalizations.of(context)
                        .formatDecimal(item.sequence),
                  }),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
