import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supportflow/shared/content.dart';
import 'package:supportflow/shared/content_fallback.dart';

void main() {
  final raw = File('public/supportflow.model.json').readAsStringSync();

  test('canonical content and bundled fallback are identical and an unknown locale falls back', () {
    expect(bundledFallback, raw);
    final content = Content.parse(raw);
    expect(content.locales, containsAll(const [Locale('en'), Locale('ar')]));
    expect(content.text(const Locale('de'), CopyKey.inbox), 'Inbox');
    expect(content.text(const Locale('ar'), CopyKey.inbox), isNot('Inbox'));
    expect(
      content.text(const Locale('en'), CopyKey.inboxInfo, {
        'business': 'North',
        'site': 'Desk',
      }),
      'Cases for North · Desk',
    );
    expect(
      () => content.text(const Locale('en'), CopyKey.inboxInfo),
      throwsArgumentError,
    );
  });

  test(
    'rejects mismatched locales, placeholders, duplicate keys and versions',
    () {
      expect(
        () => Content.parse(
          raw.replaceFirst('"schemaVersion": 1', '"schemaVersion": 9'),
        ),
        throwsFormatException,
      );
      expect(
        () => Content.parse(
          raw.replaceFirst(
            '"schemaVersion": 1',
            '"schemaVersion": 1, "schemaVersion": 1',
          ),
        ),
        throwsFormatException,
      );
      expect(
        () => Content.parse(raw.replaceFirst('{business}', '{customer}')),
        throwsFormatException,
      );
      final data = jsonDecode(raw) as Map<String, Object?>;
      final locales = data['locales']! as Map<String, Object?>;
      (locales['ar']! as Map<String, Object?>).remove('inbox');
      expect(() => Content.parse(jsonEncode(data)), throwsFormatException);
    },
  );
}
