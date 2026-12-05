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
  String activeToken = fakeToken;
  String identity = 'agent-id';
  String siteId = 'site-id';
  String siteName = 'North Desk';
  final expiresAt = DateTime.now().add(const Duration(hours: 1)).toUtc();
  final staff = <JsonObject>[];
  Future<void>? waitForThread;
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
  ApiFailure? blockThreadOnce;
  final threadEntries = <JsonObject>[];
  final messageAttempts = <String>[];
  final messageReceipts = <String, JsonObject>{};
  final history = <JsonObject>[];
  final historyRequests = <String>[];
  ApiFailure? blockHistoryOnce;

  JsonObject get session => {
    'id': identity,
    'username': 'synthetic.agent',
    'businessId': 'business-id',
    'siteId': siteId,
    'businessName': 'Synthetic Support Desk',
    'siteName': siteName,
    'role': role,
    'expiresAt': expiresAt.toIso8601String(),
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
      return {'token': activeToken, 'session': session};
    }
    if (token != activeToken) throw const ApiFailure('session_required', 401);
    if (path == '/v1/session') {
      await waitForSessionCheck;
      if (revoked) throw const ApiFailure('session_required', 401);
      return method == 'DELETE' ? {} : session;
    }
    if (path == '/v1/site/agents') {
      final search = query?['q'] ?? '';
      final from = int.tryParse(query?['cursor'] ?? '') ?? 0;
      final matches = staff
          .where((member) => field<String>(member, 'username').contains(search))
          .toList();
      final end = (from + 50).clamp(from, matches.length);
      return {
        'items': matches.sublist(from, end),
        'nextCursor': end < matches.length ? end.toString() : null,
      };
    }
    if (path.endsWith('/messages')) {
      if (method == 'POST') return _send(body!);
      await waitForThread;
      return _thread(query);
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
        'claim' || 'assign' => 'assigned',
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
        'assigneeId':
            body['assigneeId'] ?? (status == 'open' ? null : 'agent-id'),
        'assigneeName': action == 'assign'
            ? staff.singleWhere(
                (member) => member['id'] == body['assigneeId'],
              )['username']
            : status == 'open'
            ? null
            : 'synthetic.agent',
      };
      history.add({
        'kind': action == 'claim'
            ? 'claimed'
            : action == 'start'
            ? 'started'
            : action == 'assign'
            ? 'assigned'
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
    if (blockThreadOnce case final error?) {
      blockThreadOnce = null;
      throw error;
    }
    final after = int.tryParse(query?['after'] ?? '') ?? 0;
    final before = int.tryParse(query?['before'] ?? '');
    final limit = int.tryParse(query?['limit'] ?? '') ?? 25;
    final backwards = before != null || query?['latest'] == 'true';
    final start = backwards
        ? ((before ?? threadEntries.length + 1) - 1 - limit).clamp(
            0,
            threadEntries.length,
          )
        : after;
    final end = backwards
        ? (before ?? threadEntries.length + 1) - 1
        : (start + limit).clamp(start, threadEntries.length);
    return {
      'items': threadEntries.sublist(start, end),
      'nextCursor': end.toString(),
      'previousCursor': start == 0 ? null : (start + 1).toString(),
      'hasMore': end < threadEntries.length,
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
