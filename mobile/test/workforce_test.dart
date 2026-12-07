import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supportflow/features/access/access_repository.dart';
import 'package:supportflow/features/access/workforce_client.dart';
import 'package:supportflow/features/access/workforce_config.dart';
import 'package:supportflow/main.dart';
import 'package:supportflow/shared/api.dart';
import 'package:supportflow/shared/content.dart';
import 'package:supportflow/shared/content_fallback.dart';

import 'test_support.dart';

AccessConfig config({
  String providers = 'google,azure,apple,facebook',
  String key = 'sb_publishable_fixture',
}) => AccessConfig(
  mode: 'workforce',
  apiOrigin: 'https://api.supportflow.test',
  issuer: 'https://issuer.supportflow.test/auth/v1',
  publishableKey: key,
  callback: 'local.supportflow.supportflow.dev.workforce://callback/oauth',
  providers: providers,
  debug: true,
);

class FixtureIssuer extends ApiClient {
  FixtureIssuer(this.clock) : super(null);

  final DateTime Function() clock;
  String? challenge;
  int exchanges = 0;
  int refreshes = 0;
  int logouts = 0;
  bool expired = false;
  bool closedSignup = true;

  @override
  Future<JsonObject> request(
    String method,
    String path, {
    String? token,
    String? operationId,
    JsonObject? body,
    Map<String, String>? query,
  }) async {
    if (path == '/auth/v1/settings') {
      expect(method, 'GET');
      return {
        'disable_signup': closedSignup,
        'external': {
          for (final provider in WorkforceProvider.values) provider.name: true,
        },
      };
    }
    expect(method, 'POST');
    if (path == '/auth/v1/logout') {
      expect(query, {'scope': 'local'});
      expect(token, 'fixture.access.$refreshes');
      logouts++;
      return {};
    }
    expect(path, '/auth/v1/token');
    if (query?['grant_type'] == 'pkce') {
      final verifier = field<String>(body!, 'code_verifier');
      expect(verifier.length, 43);
      expect(
        base64Url
            .encode(sha256.convert(ascii.encode(verifier)).bytes)
            .replaceAll('=', ''),
        challenge,
      );
      expect(body['auth_code'], 'fixture-code');
      exchanges++;
    } else {
      expect(query, {'grant_type': 'refresh_token'});
      expect(body, {'refresh_token': 'fixture-refresh-$refreshes'});
      if (expired) throw const ApiFailure('refresh_token_not_found', 400);
      refreshes++;
    }
    return {
      'access_token': 'fixture.access.$refreshes',
      'refresh_token': 'fixture-refresh-$refreshes',
      'expires_at':
          clock().add(const Duration(minutes: 5)).millisecondsSinceEpoch ~/
          1000,
    };
  }
}

void main() {
  test(
    'all four providers use the exact callback and a single-use PKCE verifier',
    () async {
      final settings = config();
      final vault = MemoryVault();
      final issuer = FixtureIssuer(DateTime.now);
      addTearDown(issuer.close);
      final seen = <String>[];
      final challenges = <String>{};
      final client = WorkforceClient(settings, vault, issuer, (
        url,
        callback,
      ) async {
        expect(url.host, 'issuer.supportflow.test');
        expect(url.path, '/auth/v1/authorize');
        expect(
          url.queryParameters['redirect_to'],
          settings.callback.toString(),
        );
        expect(url.queryParameters['code_challenge_method'], 's256');
        final provider = url.queryParameters['provider']!;
        expect(
          url.queryParameters['scopes'],
          provider == 'azure' ? 'email' : null,
        );
        seen.add(provider);
        challenges.add(
          issuer.challenge = url.queryParameters['code_challenge']!,
        );
        return callback.replace(queryParameters: {'code': 'fixture-code'});
      });
      for (final provider in settings.providers) {
        expect(await client.signIn(provider), await client.currentHandle());
      }
      expect(seen, ['google', 'azure', 'apple', 'facebook']);
      expect(challenges.length, 4);
      expect(issuer.exchanges, 4);
    },
  );

  test('cancellation and invalid callback leave the vault empty and never exchange a code', () async {
    final settings = config(providers: 'google');
    final vault = MemoryVault();
    final issuer = FixtureIssuer(DateTime.now);
    addTearDown(issuer.close);
    Uri? result;
    final client = WorkforceClient(
      settings,
      vault,
      issuer,
      (_, _) async => result,
    );
    expect(await client.signIn(WorkforceProvider.google), isNull);
    for (final redirect in [
      '${settings.callback}?code=one&code=two',
      '${settings.callback}?code=one#access_token=unexpected',
      '${settings.callback}?error=access_denied&code=one',
      'local.supportflow.supportflow.workforce://callback/oauth?code=one',
      'local.supportflow.supportflow.dev.workforce://callback/other?code=one',
    ]) {
      result = Uri.parse(redirect);
      await expectLater(
        client.signIn(WorkforceProvider.google),
        throwsA(isA<ApiFailure>()),
      );
    }
    await expectLater(
      client.signIn(WorkforceProvider.apple),
      throwsA(isA<ApiFailure>()),
    );
    issuer.closedSignup = false;
    result = settings.callback!.replace(
      queryParameters: {'code': 'fixture-code'},
    );
    await expectLater(
      client.signIn(WorkforceProvider.google),
      throwsA(isA<ApiFailure>().having((e) => e.code, 'code', 'config')),
    );
    expect(issuer.exchanges, 0);
    expect(vault.values, isEmpty);
  });

  test('concurrent expiry refreshes once, retains the handle and clears on sign-out', () async {
    var now = DateTime.utc(2026, 12, 5, 12);
    final vault = MemoryVault();
    final issuer = FixtureIssuer(() => now);
    addTearDown(issuer.close);
    final settings = config();
    final client = WorkforceClient(settings, vault, issuer, (
      url,
      callback,
    ) async {
      issuer.challenge = url.queryParameters['code_challenge'];
      return callback.replace(queryParameters: {'code': 'fixture-code'});
    }, clock: () => now);
    final handle = (await client.signIn(WorkforceProvider.google))!;
    now = now.add(const Duration(minutes: 5));
    expect(
      await Future.wait([
        client.accessToken(handle),
        client.accessToken(handle),
      ]),
      ['fixture.access.1', 'fixture.access.1'],
    );
    expect(issuer.refreshes, 1);
    expect(await client.currentHandle(), handle);
    expect(await client.endIssuerSession(handle), true);
    expect(issuer.logouts, 1);
    now = now.add(const Duration(minutes: 5));
    issuer.expired = true;
    await expectLater(
      client.accessToken(handle),
      throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 401)),
    );
    await client.forget(handle);
    expect(vault.values, isEmpty);
  });

  testWidgets(
    'workforce shows only configured providers and incomplete builds hide passwords',
    (tester) async {
      for (final (settings, configured) in [
        (config(providers: 'azure,apple'), true),
        (config(key: ''), false),
      ]) {
        await tester.pumpWidget(
          ProviderScope(
            key: ValueKey(configured),
            overrides: [
              accessConfigProvider.overrideWithValue(settings),
              vaultProvider.overrideWithValue(MemoryVault()),
            ],
            child: SupportFlow(content: Content.parse(bundledFallback)),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Sign in with Microsoft'),
          configured ? findsOneWidget : findsNothing,
        );
        expect(
          find.text('Sign in with Apple'),
          configured ? findsOneWidget : findsNothing,
        );
        expect(find.text('Sign in with Google'), findsNothing);
        expect(find.text('Sign in with Facebook'), findsNothing);
        expect(find.byKey(const Key('password')), findsNothing);
      }
    },
  );
}
