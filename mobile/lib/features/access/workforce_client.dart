import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';

import '../../shared/api.dart';
import 'vault.dart';
import 'workforce_config.dart';

typedef WorkforceBrowser = Future<Uri?> Function(Uri url, Uri callback);

Future<Uri?> _systemBrowser(Uri url, Uri callback) async {
  try {
    return Uri.tryParse(
      await FlutterWebAuth2.authenticate(
        url: url.toString(),
        callbackUrlScheme: callback.scheme,
        options: const FlutterWebAuth2Options(preferEphemeral: true),
      ),
    );
  } on PlatformException catch (error) {
    if (error.code == 'CANCELED') return null;
    throw const ApiFailure('workforce_rejected');
  }
}

final workforceClientProvider = Provider<WorkforceClient?>((ref) {
  final config = ref.watch(accessConfigProvider);
  if (!config.workforce) return null;
  final transport = ApiClient.https(
    config.issuerOrigin.toString(),
    issuerKey: config.publishableKey,
  );
  ref.onDispose(transport.close);
  return WorkforceClient(
    config,
    ref.watch(vaultProvider),
    transport,
    _systemBrowser,
  );
});

String _secret() {
  final random = Random.secure();
  return base64Url
      .encode(List.generate(32, (_) => random.nextInt(256)))
      .replaceAll('=', '');
}

class WorkforceClient {
  WorkforceClient(
    this.config,
    this._vault,
    this._issuer,
    this._browser, {
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now,
       _key =
           'workforce-session:${sha256.convert(utf8.encode('${config.apiOrigin}|${config.issuerOrigin}|${config.callback}'))}';

  final AccessConfig config;
  final Vault _vault;
  final ApiClient _issuer;
  final WorkforceBrowser _browser;
  final DateTime Function() _clock;
  final String _key;
  Future<void> _updates = Future<void>.value();

  Future<String?> signIn(WorkforceProvider provider) async {
    if (!config.workforce || !config.providers.contains(provider)) {
      throw const ApiFailure('config');
    }
    final settings = await _issuer.request('GET', '/auth/v1/settings');
    if (settings['disable_signup'] != true ||
        jsonObject(settings['external'])[provider.name] != true) {
      throw const ApiFailure('config');
    }
    final callback = config.callback!;
    final verifier = _secret();
    final challenge = base64Url
        .encode(sha256.convert(ascii.encode(verifier)).bytes)
        .replaceAll('=', '');
    final redirect = await _browser(
      config.issuerOrigin!.replace(
        path: '/auth/v1/authorize',
        queryParameters: {
          'provider': provider.name,
          'redirect_to': callback.toString(),
          'code_challenge': challenge,
          'code_challenge_method': 's256',
          if (provider == WorkforceProvider.azure) 'scopes': 'email',
        },
      ),
      callback,
    );
    if (redirect == null) return null;
    final params = redirect.queryParametersAll;
    final code = params['code'];
    if (redirect.hasFragment ||
        redirect.scheme != callback.scheme ||
        redirect.authority != callback.authority ||
        redirect.path != callback.path ||
        params.containsKey('error') ||
        params.containsKey('error_code') ||
        code?.length != 1 ||
        !RegExp(r'^[A-Za-z0-9_-]{1,256}$').hasMatch(code!.single)) {
      throw const ApiFailure('workforce_rejected');
    }
    final response = await _exchange('pkce', {
      'auth_code': code.single,
      'code_verifier': verifier,
    });
    final handle = _secret();
    await _serialize(() => _save(handle, response));
    return handle;
  }

  Future<String?> currentHandle() async {
    final current = await _read();
    return current == null ? null : field<String>(current, 'handle');
  }

  Future<String> accessToken(String handle) => _serialize(() async {
    final current = await _read();
    if (current == null || current['handle'] != handle) {
      throw const ApiFailure('session_required', 401);
    }
    final expires = DateTime.fromMillisecondsSinceEpoch(
      field<int>(current, 'expires_at') * 1000,
      isUtc: true,
    );
    if (expires.isAfter(_clock().add(const Duration(seconds: 30)))) {
      return field<String>(current, 'access_token');
    }
    try {
      return await _save(
        handle,
        await _exchange('refresh_token', {
          'refresh_token': field<String>(current, 'refresh_token'),
        }),
      );
    } on ApiFailure catch (error) {
      switch (error.code) {
        case 'invalid_grant' ||
            'refresh_token_not_found' ||
            'refresh_token_already_used' ||
            'session_not_found' ||
            'session_expired' ||
            'user_not_found' ||
            'user_banned':
          throw const ApiFailure('session_required', 401);
        default:
          if (!expires.isAfter(_clock())) rethrow;
          return field<String>(current, 'access_token');
      }
    }
  });

  Future<bool> endIssuerSession(String handle) async {
    try {
      await _issuer.request(
        'POST',
        '/auth/v1/logout',
        token: await accessToken(handle),
        query: {'scope': 'local'},
      );
      return true;
    } on ApiFailure catch (error) {
      return error.code == 'session_required' ||
          error.code == 'session_not_found';
    }
  }

  Future<void> forget(String? handle) => _serialize(() async {
    if (handle == null || await currentHandle() == handle) {
      await _vault.delete(_key);
    }
  });

  Future<JsonObject> _exchange(String grant, JsonObject body) =>
      _issuer.request(
        'POST',
        '/auth/v1/token',
        query: {'grant_type': grant},
        body: body,
      );

  Future<JsonObject?> _read() async {
    final text = await _vault.read(_key);
    try {
      return text == null ? null : jsonObject(jsonDecode(text));
    } on FormatException {
      throw const ApiFailure('storage');
    }
  }

  Future<String> _save(String handle, JsonObject data) async {
    final access = field<String>(data, 'access_token');
    final refresh = field<String>(data, 'refresh_token');
    final expires = field<int>(data, 'expires_at');
    if (access.length > 6000 ||
        !RegExp(r'^[\w-]+\.[\w-]+\.[\w-]+$').hasMatch(access) ||
        refresh.isEmpty ||
        refresh.length > 4096 ||
        expires <= _clock().millisecondsSinceEpoch ~/ 1000 ||
        expires > _clock().millisecondsSinceEpoch ~/ 1000 + 3600) {
      throw const ApiFailure('invalid_response');
    }
    await _vault.write(
      _key,
      jsonEncode({
        'handle': handle,
        'access_token': access,
        'refresh_token': refresh,
        'expires_at': expires,
      }),
    );
    return access;
  }

  Future<T> _serialize<T>(Future<T> Function() action) {
    final result = _updates.then((_) => action());
    _updates = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }
}
