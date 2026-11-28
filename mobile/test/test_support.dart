import 'package:supportflow/features/access/access_repository.dart';
import 'package:supportflow/shared/api.dart';

class MemoryVault implements Vault {
  final values = <String, String>{};

  @override
  Future<void> delete(String key) async => values.remove(key);

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;
}

class StubApi extends ApiClient {
  StubApi() : super(null);
  static const fakeToken = 'widget-test-token';
  bool rejected = false;
  bool revoked = false;
  bool loseResponse = false;
  Future<void>? waitForSessionCheck;
  final writes = <String>[];
  JsonObject? savedCase;
  String role = 'agent';
  bool loseWorkResponse = false;
  ApiFailure? blockWorkOnce;
  int threadReads = 0;
  final threadEntries = <JsonObject>[];
  final messageAttempts = <String>[];
  final messageReceipts = <String, JsonObject>{};
  final history = <JsonObject>[];
  final historyRequests = <String>[];
  ApiFailure? blockHistoryOnce;

  JsonObject get session => {
    'id': 'agent-id',
    'username': 'synthetic.agent',
    'businessId': 'business-id',
    'siteId': 'site-id',
    'businessName': 'Synthetic Support Desk',
    'siteName': 'North Desk',
    'role': role,
    'expiresAt': DateTime.now()
        .add(const Duration(hours: 1))
        .toUtc()
        .toIso8601String(),
  };

  @override
  Future<JsonObject> request(
    String method,
    String path, {
    String? token,
    String? operationId,
    JsonObject? body,
    Map<String, String>? query,
  }) async {
    if (path == '/v1/session' && method == 'POST') {
      if (rejected) throw const ApiFailure('credentials_rejected', 401);
      return {'token': fakeToken, 'session': session};
    }
    if (token != fakeToken) throw const ApiFailure('session_required', 401);
    if (path == '/v1/session') {
      await waitForSessionCheck;
      if (revoked) throw const ApiFailure('session_required', 401);
      return method == 'DELETE' ? {} : session;
    }
    if (path.endsWith('/messages')) {
      return method == 'POST' ? _send(body!) : _thread(query);
    }
    if (path.endsWith('/history')) {
      final before = query!['before']!;
      historyRequests.add(before);
      if (blockHistoryOnce case final error?) {
        blockHistoryOnce = null;
        throw error;
      }
      return _historyPage(int.parse(before));
    }
    if (path.endsWith('/actions')) {
      final action = field<String>(body!, 'action');
      final status = switch (action) {
        'claim' => 'assigned',
        'start' => 'inProgress',
        'resolve' => 'resolved',
        _ => 'open',
      };
      final record = savedCase!;
      final revision = field<int>(record, 'revision') + 1;
      savedCase = {
        ...record,
        'revision': revision,
        'status': status,
        'assigneeId': status == 'open' ? null : 'agent-id',
        'assigneeName': status == 'open' ? null : 'synthetic.agent',
      };
      history.add({
        'kind': action == 'claim'
            ? 'claimed'
            : action == 'start'
            ? 'started'
            : 'resolved',
        'recordedAt': '2026-11-24T12:00:00Z',
        'revision': revision,
      });
      return savedCase!;
    }
    if (method == 'POST') {
      writes.add(operationId!);
      savedCase ??= {
        ...?body,
        'id': 'case-id',
        'source': 'manual',
        'creatorId': 'agent-id',
        'status': 'open',
        'revision': 1,
        'updatedAt': '2026-11-24T12:00:00Z',
        'orderReference': body?['orderReference'],
      };
      if (loseResponse) {
        loseResponse = false;
        throw const ApiFailure('network');
      }
      return savedCase!;
    }
    if (path == '/v1/cases') {
      return {
        'items': [?savedCase],
        'nextCursor': null,
      };
    }
    return {'item': savedCase, ..._historyPage(null)};
  }

  JsonObject _historyPage(int? before) {
    final candidates = [
      {'kind': 'created', 'revision': 1, 'recordedAt': '2026-11-24T12:00:00Z'},
      ...history,
    ].where((event) => before == null || (event['revision'] as int) < before);
    final skip = candidates.length > 50 ? candidates.length - 50 : 0;
    final events = candidates.skip(skip).toList();
    return {
      'events': events,
      'nextEventCursor': skip == 0 ? null : events.first['revision'].toString(),
    };
  }

  JsonObject _thread(Map<String, String>? query) {
    threadReads++;
    final after = int.tryParse(query?['after'] ?? '') ?? 0;
    return {
      'items': threadEntries.skip(after).toList(),
      'nextCursor': threadEntries.length.toString(),
      'hasMore': false,
      'caseRevision': savedCase?['revision'] ?? 1,
    };
  }

  JsonObject _send(JsonObject body) {
    final id = field<String>(body, 'clientMessageId');
    messageAttempts.add(id);
    final existing = messageReceipts[id];
    if (existing != null) return existing;
    if (blockWorkOnce case final error?) {
      blockWorkOnce = null;
      throw error;
    }
    final result = addMessage(
      field<String>(body, 'visibility'),
      field<String>(body, 'plainText'),
      corrects: body['correctsMessageId'] as String?,
    );
    messageReceipts[id] = result;
    if (loseWorkResponse) {
      loseWorkResponse = false;
      throw const ApiFailure('network');
    }
    return result;
  }

  JsonObject addMessage(
    String visibility,
    String text, {
    String senderId = 'agent-id',
    String? corrects,
  }) {
    final id = 'message-${threadEntries.length + 1}';
    const time = '2026-11-24T12:00:00Z';
    final revision = (savedCase?['revision'] as int? ?? 1) + 1;
    if (savedCase != null) savedCase = {...savedCase!, 'revision': revision};
    history.add({
      'kind': 'messageAdded',
      'revision': revision,
      'recordedAt': time,
      'details': {'visibility': visibility},
    });
    final sequence = threadEntries.length + 1;
    threadEntries.add({
      'id': id,
      'visibility': visibility,
      'plainText': text,
      'sequence': sequence,
      'senderId': senderId,
      'senderName': 'synthetic.agent',
      'committedAt': time,
      'correctsMessageId': ?corrects,
      if (corrects != null)
        'correctsSequence': threadEntries.firstWhere(
          (entry) => entry['id'] == corrects,
        )['sequence'],
    });
    return {
      'messageId': id,
      'sequence': sequence,
      'caseRevision': revision,
      'visibility': visibility,
      'committedAt': time,
      'correctsMessageId': ?corrects,
    };
  }
}
