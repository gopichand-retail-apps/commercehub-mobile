import 'package:flutter_test/flutter_test.dart';
import 'package:supportflow/features/access/session.dart';
import 'package:supportflow/features/cases/work_models.dart';
import 'package:supportflow/features/cases/work_repository.dart';
import 'package:supportflow/shared/api.dart';

import 'test_support.dart';

void main() {
  test('a stale revision leaves recovery text and audience in a private local draft', () async {
    final api = StubApi()
      ..addMessage('public', 'Original')
      ..blockWorkOnce = const ApiFailure('stale_revision', 409);
    addTearDown(api.close);
    final vault = MemoryVault();
    final session = Session.fromJson(api.session, StubApi.fakeToken);
    final repository = CaseWorkRepository(api, vault);
    const operation = CaseOperation('case-id', CommandKind.message, {
      'expectedCaseRevision': 1,
      'visibility': 'public',
      'correctsMessageId': 'message-1',
      'plainText': 'Restored follow-up',
    });
    await expectLater(
      repository.submit(session, operation),
      throwsA(isA<ApiFailure>()),
    );
    final draft = await repository.load(session);
    expect(draft?.pending, false);
    expect(draft?.text, 'Restored follow-up');
    expect(draft?.correction?.messageId, 'message-1');
    expect(draft?.correction?.audience, Audience.public);
    expect(api.threadEntries, hasLength(1));
    await repository.discard(session);
    expect(await repository.load(session), isNull);
  });

  test(
    'recovers the original message key after a committed response is lost',
    () async {
      final api = StubApi()..loseWorkResponse = true;
      addTearDown(api.close);
      final vault = MemoryVault();
      final session = Session.fromJson(api.session, StubApi.fakeToken);
      var repository = CaseWorkRepository(api, vault);
      const draft = CaseOperation('case-id', CommandKind.message, {
        'expectedCaseRevision': 1,
        'visibility': 'internal',
        'plainText': 'Saved troubleshooting',
      });
      await expectLater(
        repository.submit(session, draft),
        throwsA(isA<ApiFailure>()),
      );
      repository = CaseWorkRepository(api, vault);
      final pending = await repository.load(session);
      expect(pending?.pending, true);
      await expectLater(
        repository.keepDraft(session, 'other-case', 'Fresh unrelated draft'),
        throwsA(
          isA<ApiFailure>().having(
            (error) => error.code,
            'code',
            'saved_work_exists',
          ),
        ),
      );
      await repository.submit(session, pending!);
      expect(api.messageAttempts, [pending.operationId, pending.operationId]);
      expect(api.threadEntries, hasLength(1));
      expect(await repository.load(session), isNull);
    },
  );
}
