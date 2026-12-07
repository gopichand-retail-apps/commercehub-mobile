import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/api.dart';
import '../../shared/content.dart';

enum WorkforceProvider {
  google(CopyKey.signInGoogle),
  azure(CopyKey.signInMicrosoft),
  apple(CopyKey.signInApple),
  facebook(CopyKey.signInFacebook);

  const WorkforceProvider(this.label);
  final CopyKey label;
}

class AccessConfig {
  AccessConfig({
    required String mode,
    required this.apiOrigin,
    String issuer = '',
    this.publishableKey = '',
    String callback = '',
    String providers = '',
    bool debug = false,
  }) : local =
           (mode == 'local-rehearsal' &&
                   ApiClient.httpsOrigin(apiOrigin)?.host ==
                       'api.supportflow.test' ||
               debug &&
                   (mode == '' || mode == 'local') &&
                   (apiOrigin.isEmpty ||
                       ApiClient.httpsOrigin(apiOrigin)?.host ==
                           'api.supportflow.test')) &&
           issuer.isEmpty &&
           publishableKey.isEmpty &&
           callback.isEmpty &&
           providers.isEmpty,
       issuerOrigin = issuer.endsWith('/auth/v1')
           ? ApiClient.httpsOrigin(
               issuer.substring(0, issuer.length - '/auth/v1'.length),
             )
           : null,
       callback = Uri.tryParse(callback),
       providers =
           mode == 'workforce' &&
               providers
                   .split(',')
                   .every(
                     (name) => WorkforceProvider.values.any(
                       (provider) => provider.name == name,
                     ),
                   )
           ? List.unmodifiable(
               WorkforceProvider.values.where(
                 (provider) => providers.split(',').contains(provider.name),
               ),
             )
           : const [];

  final bool local;
  final String apiOrigin;
  final Uri? issuerOrigin;
  final String publishableKey;
  final Uri? callback;
  final List<WorkforceProvider> providers;

  bool get workforce =>
      ApiClient.httpsOrigin(apiOrigin) != null &&
      issuerOrigin != null &&
      RegExp(r'^sb_publishable_[A-Za-z0-9_-]+$').hasMatch(publishableKey) &&
      const {
        'local.supportflow.supportflow.dev.workforce://callback/oauth',
        'local.supportflow.supportflow.staging.workforce://callback/oauth',
        'local.supportflow.supportflow.workforce://callback/oauth',
      }.contains(callback.toString()) &&
      providers.isNotEmpty;
}

final accessConfigProvider = Provider(
  (ref) => AccessConfig(
    mode: const String.fromEnvironment('SUPPORTFLOW_AUTH_MODE'),
    apiOrigin: const String.fromEnvironment('SUPPORTFLOW_API_ORIGIN'),
    issuer: const String.fromEnvironment('SUPPORTFLOW_AUTH_ISSUER'),
    publishableKey: const String.fromEnvironment(
      'SUPPORTFLOW_AUTH_PUBLISHABLE_KEY',
    ),
    callback: const String.fromEnvironment('SUPPORTFLOW_AUTH_CALLBACK'),
    providers: const String.fromEnvironment('SUPPORTFLOW_AUTH_PROVIDERS'),
    debug: kDebugMode,
  ),
);
