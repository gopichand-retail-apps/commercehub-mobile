import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supportflow/features/access/access_repository.dart';
import 'package:supportflow/features/cases/case_models.dart';
import 'package:supportflow/features/cases/thread_entry_card.dart';
import 'package:supportflow/main.dart';
import 'package:supportflow/shared/api.dart';
import 'package:supportflow/shared/api_provider.dart';
import 'package:supportflow/shared/content.dart';
import 'package:supportflow/shared/content_fallback.dart';

import 'test_support.dart';

Future<void> start(
  WidgetTester tester,
  StubApi api,
  MemoryVault vault, [
  Locale? locale,
]) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        apiProvider.overrideWithValue(api),
        vaultProvider.overrideWithValue(vault),
      ],
      child: SupportFlow(
        content: Content.parse(bundledFallback),
        locale: locale,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> signIn(WidgetTester tester) async {
  await tester.enterText(find.byKey(const Key('username')), 'synthetic.agent');
  await tester.enterText(
    find.byKey(const Key('password')),
    'widget-only-password',
  );
  await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
  await tester.pumpAndSettle();
}

Future<void> tapText(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> lifecycle(WidgetTester tester, AppLifecycleState state) =>
    tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'flutter/lifecycle',
      const StringCodec().encodeMessage(state.toString()),
      (_) {},
    );

void main() {
  testWidgets(
    'an open thread retains content offline and conceals it on denial',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = StubApi();
      addTearDown(api.close);
      await start(tester, api, MemoryVault());
      await signIn(tester);
      await tapText(tester, find.text('New case'));
      await tester.enterText(
        find.byKey(const Key('case-subject')),
        'Concealment case',
      );
      await tapText(tester, find.widgetWithText(FilledButton, 'Create case'));
      api.addMessage('internal', 'Synthetic private note');
      await tapText(tester, find.text('Thread'));
      await tapText(tester, find.text('Correct entry 1'));
      final composer = find.byKey(const Key('case-thread-entry'));
      await tester.enterText(composer, 'Unsaved correction');
      api.blockThreadOnce = const ApiFailure('network');
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic private note'), findsOneWidget);
      expect(find.text('Unsaved correction'), findsOneWidget);
      api.blockThreadOnce = const ApiFailure('database_unavailable', 503);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(composer, findsOneWidget);
      api.addMessage('public', 'Synthetic recovery reply');
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic recovery reply'), findsOneWidget);
      expect(find.text('Unsaved correction'), findsOneWidget);

      api.blockThreadOnce = const ApiFailure('case_unavailable', 404);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic private note'), findsNothing);
      expect(find.text('Unsaved correction'), findsNothing);
      expect(find.text('Correct entry 1'), findsNothing);
      expect(composer, findsNothing);
    },
  );

  testWidgets(
    'revoking the open thread grant removes the persisted private draft and composer',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = StubApi();
      final vault = MemoryVault();
      addTearDown(api.close);
      await start(tester, api, vault);
      await signIn(tester);
      await tapText(tester, find.text('New case'));
      await tester.enterText(
        find.byKey(const Key('case-subject')),
        'Damaged lamp shade',
      );
      await tapText(tester, find.widgetWithText(FilledButton, 'Create case'));
      const note = 'Hold the replacement at the service desk.';
      const draft = 'Check the stockroom after the afternoon delivery.';
      api.addMessage('internal', note);
      await tapText(tester, find.text('Thread'));
      final composer = find.byKey(const Key('case-thread-entry'));
      await tester.enterText(composer, draft);
      FocusScope.of(tester.element(composer)).unfocus();
      await tapText(
        tester,
        find.widgetWithText(TextButton, 'Save draft').hitTestable(),
      );
      expect(
        vault.values['case-draft:business-id:site-id:agent-id:work'],
        contains(draft),
      );
      api.blockThreadOnce = const ApiFailure('session_required', 401);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Sign in to your support desk'), findsOneWidget);
      expect(find.text(note), findsNothing);
      expect(find.text(draft), findsNothing);
      expect(composer, findsNothing);
      expect(vault.values, isEmpty);
    },
  );

  testWidgets(
    'a late denial for a signed-out thread preserves the new account vault',
    (tester) async {
      final api = StubApi();
      final vault = MemoryVault();
      addTearDown(api.close);
      await start(tester, api, vault);
      await signIn(tester);
      await tapText(tester, find.text('New case'));
      await tester.enterText(
        find.byKey(const Key('case-subject')),
        'Old session case',
      );
      await tapText(tester, find.widgetWithText(FilledButton, 'Create case'));
      api.addMessage('internal', 'Old account private note');
      await tapText(tester, find.text('Thread'));
      final response = Completer<void>();
      api.waitForThread = response.future;
      await tester.pump(const Duration(seconds: 5));
      await tapText(tester, find.byTooltip('Back'));
      await tapText(tester, find.byTooltip('Sign out'));
      api
        ..activeToken = 'new-widget-test-token'
        ..identity = 'second-agent-id'
        ..savedCase = null
        ..waitForThread = null;
      await signIn(tester);
      const newDraft = 'case-draft:business-id:site-id:second-agent-id';
      await vault.write(newDraft, 'Synthetic second-account draft');
      response.completeError(const ApiFailure('session_required', 401));
      await tester.pumpAndSettle();
      expect(vault.values['local-session'], api.activeToken);
      expect(vault.values['local-draft-key'], newDraft);
      expect(vault.values[newDraft], 'Synthetic second-account draft');
      expect(find.text('Old account private note'), findsNothing);
      expect(find.text('New case'), findsOneWidget);
    },
  );

  testWidgets('resume applies a role reduction without retiring the session', (
    tester,
  ) async {
    final api = StubApi()..role = 'supervisor';
    final vault = MemoryVault();
    addTearDown(api.close);
    await start(tester, api, vault);
    await signIn(tester);
    await tapText(tester, find.text('New case'));
    await tester.enterText(
      find.byKey(const Key('case-subject')),
      'Supervisor role review',
    );
    await tapText(tester, find.widgetWithText(FilledButton, 'Create case'));
    api.addMessage('internal', 'Synthetic peer note', senderId: 'peer');
    await tapText(tester, find.text('Thread'));
    expect(find.text('Correct entry 1'), findsOneWidget);
    await lifecycle(tester, AppLifecycleState.hidden);
    await tester.pump();
    api.role = 'agent';
    await lifecycle(tester, AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Synthetic peer note'), findsOneWidget);
    expect(find.text('Correct entry 1'), findsNothing);
    expect(vault.values['local-session'], api.activeToken);
  });

  testWidgets(
    'a valid site change updates the active workspace and secure draft scope',
    (tester) async {
      final api = StubApi();
      final vault = MemoryVault();
      addTearDown(api.close);
      await start(tester, api, vault);
      await signIn(tester);
      const original = 'case-draft:business-id:site-id:agent-id';
      const next = 'case-draft:business-id:east-site:agent-id';
      await vault.write(original, 'Synthetic inaccessible intake draft');
      await lifecycle(tester, AppLifecycleState.hidden);
      api
        ..siteId = 'east-site'
        ..siteName = 'East Desk';
      await lifecycle(tester, AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.textContaining('East Desk'), findsOneWidget);
      expect(vault.values['local-session'], api.activeToken);
      expect(vault.values['local-draft-key'], next);
      expect(vault.values[original], isNull);
      await vault.write(
        next,
        jsonEncode(
          const CaseDraft(subject: 'Current-site synthetic intake draft').saved,
        ),
      );
      await tapText(tester, find.byTooltip('Sign out'));
      expect(vault.values[next], isNull);
    },
  );

  testWidgets(
    'the assignment picker reaches staff 68 by name and commits the selection',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = StubApi()..role = 'supervisor';
      for (var number = 1; number <= 68; number++) {
        api.staff.add({
          'id': 'staff-$number',
          'username': 'staff-${number.toString().padLeft(3, '0')}',
        });
      }
      addTearDown(api.close);
      await start(tester, api, MemoryVault());
      await signIn(tester);
      await tapText(tester, find.text('New case'));
      await tester.enterText(
        find.byKey(const Key('case-subject')),
        'Large staff roster case',
      );
      await tapText(tester, find.widgetWithText(FilledButton, 'Create case'));
      await tapText(tester, find.text('Case actions'));
      await tapText(tester, find.widgetWithText(OutlinedButton, 'Assign case'));
      await tapText(tester, find.text('Next staff page'));
      final search = find.byKey(const Key('assignee-search'));
      await tester.enterText(search, 'staff-068');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.text('First staff page'), findsNothing);
      await tapText(tester, find.widgetWithText(ListTile, 'staff-068'));
      await tapText(tester, find.widgetWithText(FilledButton, 'Assign case'));
      expect(api.savedCase?['assigneeId'], 'staff-68');
      expect(find.text('staff-068'), findsOneWidget);
      await tapText(tester, find.widgetWithText(OutlinedButton, 'Assign case'));
      final dialog = find.byType(AlertDialog);
      expect(
        find.descendant(of: dialog, matching: find.text('staff-068')),
        findsOneWidget,
      );
      expect(find.widgetWithText(ListTile, 'staff-068'), findsNothing);
    },
  );

  testWidgets(
    'the bounded transcript reaches its original and returns to the latest entry',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = StubApi();
      addTearDown(api.close);
      await start(tester, api, MemoryVault());
      await signIn(tester);
      await tapText(tester, find.text('New case'));
      await tester.enterText(
        find.byKey(const Key('case-subject')),
        'Long transcript case',
      );
      await tapText(tester, find.widgetWithText(FilledButton, 'Create case'));
      for (var n = 1; n <= 150; n++) {
        api.addMessage(n.isEven ? 'public' : 'internal', 'Synthetic entry $n');
      }
      api.addMessage('internal', 'Synthetic entry 151', corrects: 'message-1');
      await tapText(tester, find.text('Thread'));
      expect(find.text('Synthetic entry 151').hitTestable(), findsOneWidget);
      expect(find.text('Corrects entry 1'), findsOneWidget);
      final newest = find.text('Synthetic entry 151');
      final anchor = tester.getTopLeft(newest).dy;
      Iterable<int> sequences() => tester
          .widgetList<ThreadEntryCard>(find.byType(ThreadEntryCard))
          .map((card) => card.item.sequence);
      final earlier = find.text('Load earlier entries');
      final newer = find.text('Load newer entries');
      await tapText(tester, earlier);
      expect(tester.getTopLeft(newest).dy, closeTo(anchor, 1));
      while (earlier.evaluate().isNotEmpty) {
        await tapText(tester, earlier);
        final visible = sequences().toList();
        expect(visible.length, lessThanOrEqualTo(100));
        expect(
          visible,
          List.generate(visible.length, (i) => visible.first + i),
        );
      }
      expect(sequences().first, 1);
      while (newer.evaluate().isNotEmpty) {
        await tapText(tester, newer);
        expect(sequences().length, lessThanOrEqualTo(100));
      }
      expect(sequences().last, 151);
      api.addMessage('public', 'Synthetic entry 152');
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(sequences().last, 152);
      expect(sequences().where((n) => n == 152), hasLength(1));
    },
  );

  testWidgets('Load earlier retries its cursor and reads 55 events to intake', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = StubApi()
      ..role = 'supervisor'
      ..savedCase = {
        'id': 'case-id',
        'subject': 'Synthetic long case history',
        'source': 'manual',
        'creatorId': 'agent-id',
        'status': 'open',
        'revision': 1,
        'updatedAt': '2026-11-24T12:00:00Z',
        'category': 'other',
        'priority': 'normal',
        'orderReference': null,
      }
      ..blockHistoryOnce = const ApiFailure('network');
    addTearDown(api.close);
    for (var revision = 2; revision <= 55; revision++) {
      api.addMessage('internal', 'Synthetic internal event $revision');
    }
    await start(tester, api, MemoryVault());
    await signIn(tester);
    await tapText(tester, find.text('Synthetic long case history'));

    final load = find.widgetWithText(OutlinedButton, 'Load earlier');
    await tester.ensureVisible(load);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Load earlier'), findsOneWidget);
    expect(find.text('Case opened'), findsNothing);
    expect(find.text('Internal note'), findsNWidgets(50));
    await tapText(tester, load);
    expect(api.historyRequests, ['6']);
    expect(find.text('Internal note'), findsNWidgets(50));
    await tapText(tester, load);
    expect(api.historyRequests, ['6', '6']);
    expect(find.text('Case opened'), findsOneWidget);
    expect(find.text('Internal note'), findsNWidgets(54));
    expect(find.bySemanticsLabel('Beginning of case history.'), findsOneWidget);
    expect(load, findsNothing);

    api.addMessage('internal', 'Appended after paging');
    await tapText(tester, find.byTooltip('Refresh case'));
    expect(find.text('Case opened'), findsOneWidget);
    expect(find.text('Internal note'), findsNWidgets(55));
  });

  testWidgets(
    'a public correction keeps its audience and link through reopening its saved draft',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = StubApi();
      final vault = MemoryVault();
      addTearDown(api.close);
      await start(tester, api, vault);
      await signIn(tester);
      await tapText(tester, find.text('New case'));
      await tester.enterText(
        find.byKey(const Key('case-subject')),
        'Synthetic correction case',
      );
      await tapText(tester, find.widgetWithText(FilledButton, 'Create case'));
      api.addMessage('public', 'Original public update');
      api.addMessage('internal', 'Peer private note', senderId: 'peer-id');
      await tapText(tester, find.text('Thread'));
      expect(find.text('Correct entry 2'), findsNothing);
      await tapText(tester, find.text('Correct entry 1'));
      final audience = find.widgetWithText(ChoiceChip, 'Public reply');
      expect(tester.widget<ChoiceChip>(audience).selected, isTrue);
      expect(tester.widget<ChoiceChip>(audience).onSelected, isNull);
      final composer = find.byKey(const Key('case-thread-entry'));
      await tester.enterText(composer, 'Updated public explanation');
      FocusScope.of(tester.element(composer)).unfocus();
      await tester.pumpAndSettle();
      final scroll = find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first;
      final save = find.widgetWithText(TextButton, 'Save draft').hitTestable();
      await tester.scrollUntilVisible(save, 220, scrollable: scroll);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(
        vault.values.values.any((value) => value.contains('message-1')),
        isTrue,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await start(tester, api, vault);
      await tapText(tester, find.text('Open saved case'));
      await tapText(tester, find.text('Thread'));
      expect(find.text('Updated public explanation'), findsOneWidget);
      expect(tester.widget<ChoiceChip>(audience).selected, isTrue);
      final record = find
          .widgetWithText(FilledButton, 'Record entry')
          .hitTestable();
      await tester.scrollUntilVisible(record, 220, scrollable: scroll);
      await tester.tap(record);
      await tester.pumpAndSettle();
      expect(find.text('Record this as a public reply?'), findsOneWidget);
      await tapText(
        tester,
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(FilledButton, 'Record entry'),
        ),
      );
      expect(api.threadEntries.last['correctsMessageId'], 'message-1');
      expect(api.threadEntries.last['visibility'], 'public');
      expect(api.threadEntries.first['plainText'], 'Original public update');
      await tester.ensureVisible(find.text('Corrects entry 1'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Corrects entry 1'), findsOneWidget);
    },
  );

  testWidgets(
    'case actions show the committed assignment and enable work for its assignee',
    (tester) async {
      final api = StubApi();
      addTearDown(api.close);
      await start(tester, api, MemoryVault());
      await signIn(tester);
      await tapText(tester, find.text('New case'));
      await tester.enterText(
        find.byKey(const Key('case-subject')),
        'Synthetic workflow case',
      );
      await tapText(tester, find.widgetWithText(FilledButton, 'Create case'));
      await tapText(tester, find.text('Case actions'));
      await tapText(tester, find.text('Claim case'));
      expect(find.text('Start work'), findsOneWidget);
      await tapText(tester, find.text('Start work'));
      expect(find.text('In progress'), findsOneWidget);
      expect(find.text('Resolve case'), findsOneWidget);
      expect(find.text('Reopen case'), findsNothing);
    },
  );

  testWidgets(
    'the thread confirms public visibility and polls only while open',
    (tester) async {
      final api = StubApi();
      addTearDown(api.close);
      await start(tester, api, MemoryVault());
      await signIn(tester);
      await tapText(tester, find.text('New case'));
      await tester.enterText(
        find.byKey(const Key('case-subject')),
        'Synthetic transcript case',
      );
      await tapText(tester, find.widgetWithText(FilledButton, 'Create case'));
      await tapText(tester, find.text('Thread'));
      await tester.enterText(
        find.byKey(const Key('case-thread-entry')),
        'Synthetic public update',
      );
      await tapText(tester, find.widgetWithText(ChoiceChip, 'Public reply'));
      await tapText(
        tester,
        find.widgetWithText(FilledButton, 'Record entry').first,
      );
      expect(find.text('Record this as a public reply?'), findsOneWidget);
      expect(api.threadEntries, isEmpty);
      await tapText(
        tester,
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(FilledButton, 'Record entry'),
        ),
      );
      expect(api.threadEntries.single['visibility'], 'public');
      api.addMessage('internal', 'Synthetic peer note');
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic peer note'), findsOneWidget);
      await tapText(tester, find.text('Overview'));
      final requests = api.threadReads;
      await tester.pump(const Duration(seconds: 6));
      expect(api.threadReads, requests);
    },
  );

  testWidgets(
    'returning after revocation hides the inbox and clears secure state',
    (tester) async {
      final api = StubApi();
      addTearDown(api.close);
      final vault = MemoryVault();
      await start(tester, api, vault);
      await signIn(tester);
      expect(find.text('Inbox'), findsOneWidget);
      final check = Completer<void>();
      api.waitForSessionCheck = check.future;
      await lifecycle(tester, AppLifecycleState.paused);
      await lifecycle(tester, AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Checking access').hitTestable(), findsOneWidget);
      expect(find.text('Inbox').hitTestable(), findsNothing);
      api.revoked = true;
      check.complete();
      await tester.pumpAndSettle();
      expect(find.text('Sign in to your support desk'), findsOneWidget);
      expect(vault.values, isEmpty);
    },
  );

  testWidgets(
    'validates input, preserves a draft, and retries an unknown submission with the same ID',
    (tester) async {
      final api = StubApi()..loseResponse = true;
      addTearDown(api.close);
      final vault = MemoryVault();
      await start(tester, api, vault);
      await signIn(tester);
      expect(find.text('No cases yet'), findsOneWidget);
      await tapText(tester, find.text('New case'));
      final submit = find.widgetWithText(FilledButton, 'Create case');
      await tapText(tester, submit);
      expect(
        find.text('Enter a subject between 5 and 120 characters.'),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const Key('case-subject')),
        'Cracked display carton',
      );
      await tapText(tester, find.text('Save draft'));
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tapText(tester, find.text('New case'));
      expect(find.text('Cracked display carton'), findsOneWidget);
      await tapText(tester, submit);
      expect(find.textContaining('server response is unknown'), findsOneWidget);
      await tapText(tester, find.text('Check submission'));
      expect(api.writes, hasLength(2));
      expect(api.writes.first, api.writes.last);
      expect(find.text('Case details'), findsOneWidget);
      expect(find.text('Case opened'), findsOneWidget);
      expect(
        vault.values.keys.where((key) => key.startsWith('case-draft:')),
        isEmpty,
      );
    },
  );

  testWidgets('denies invalid credentials, keeps owner out, and signs out', (
    tester,
  ) async {
    final api = StubApi()..rejected = true;
    addTearDown(api.close);
    final vault = MemoryVault();
    await start(tester, api, vault);
    await signIn(tester);
    expect(find.text('Check your username and password.'), findsOneWidget);
    api.rejected = false;
    api.role = 'owner';
    await signIn(tester);
    expect(find.text('Support agent access required'), findsOneWidget);
    expect(find.text('New case'), findsNothing);
    await tester.tap(find.byTooltip('Sign out'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('username')), findsOneWidget);
    expect(vault.values, isEmpty);
  });

  testWidgets(
    'fits compact RTL and 200 percent scaling with a scrollable sign-in screen',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final api = StubApi();
      addTearDown(api.close);
      await start(tester, api, MemoryVault(), const Locale('ar'));
      final username = find.byKey(const Key('username'));
      expect(Directionality.of(tester.element(username)), TextDirection.rtl);
      await tester.ensureVisible(find.byType(FilledButton));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('tablet retains the inbox beside a case detail', (tester) async {
    tester.view.physicalSize = const Size(1024, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = StubApi();
    addTearDown(api.close);
    await start(tester, api, MemoryVault());
    await signIn(tester);
    expect(find.text('Select a case to view its details'), findsOneWidget);
    await tapText(tester, find.text('New case'));
    await tester.enterText(
      find.byKey(const Key('case-subject')),
      'Synthetic replacement request',
    );
    await tapText(tester, find.widgetWithText(FilledButton, 'Create case'));
    expect(find.text('Case details'), findsOneWidget);
    expect(find.text('Inbox'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
