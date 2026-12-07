import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/access/workforce_client.dart';
import '../features/access/workforce_config.dart';
import 'api.dart';

final apiProvider = Provider<ApiClient>((ref) {
  final config = ref.watch(accessConfigProvider);
  const debugPort = String.fromEnvironment(
    'SUPPORTFLOW_API_PORT',
    defaultValue: '54721',
  );
  final api = config.local && config.apiOrigin.isEmpty
      ? ApiClient(int.tryParse(debugPort))
      : ApiClient.https(
          config.apiOrigin,
          bearer: ref.watch(workforceClientProvider)?.accessToken,
        );
  ref.onDispose(api.close);
  return api;
});
