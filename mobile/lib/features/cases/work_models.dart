import '../../shared/api.dart';
import '../../shared/content.dart';

enum CommandKind { action, message }

enum WorkAction { claim, assign, start, resolve, reopen, setPriority }

enum Outcome { solved, workaround, referred }

enum Audience { internal, public }

extension ActionLabel on WorkAction {
  CopyKey get label => switch (this) {
    WorkAction.claim => CopyKey.claim,
    WorkAction.assign => CopyKey.assign,
    WorkAction.start => CopyKey.start,
    WorkAction.resolve => CopyKey.resolve,
    WorkAction.reopen => CopyKey.reopen,
    WorkAction.setPriority => CopyKey.setPriority,
  };
}

extension OutcomeLabel on Outcome {
  CopyKey get label => switch (this) {
    Outcome.solved => CopyKey.solved,
    Outcome.workaround => CopyKey.workaround,
    Outcome.referred => CopyKey.referred,
  };
}

extension AudienceLabel on Audience {
  CopyKey get label =>
      this == Audience.internal ? CopyKey.internalNote : CopyKey.publicReply;
}

class CorrectionTarget {
  const CorrectionTarget(this.messageId, this.audience);
  final String messageId;
  final Audience audience;

  JsonObject get fields => {
    'correctsMessageId': messageId,
    'visibility': audience.name,
  };
}

class CaseOperation {
  const CaseOperation(this.caseId, this.kind, this.body, {this.operationId});

  factory CaseOperation.fromJson(JsonObject data) => CaseOperation(
    field<String>(data, 'caseId'),
    enumField(data, 'kind', CommandKind.values),
    jsonObject(data['body']),
    operationId: data['operationId'] == null
        ? null
        : field<String>(data, 'operationId'),
  );

  final String caseId;
  final CommandKind kind;
  final JsonObject body;
  final String? operationId;

  bool get pending => operationId != null;
  String get text =>
      body['plainText'] is String ? field<String>(body, 'plainText') : '';
  CorrectionTarget? get correction {
    final id = body['correctsMessageId'];
    return id == null
        ? null
        : CorrectionTarget(
            field<String>(body, 'correctsMessageId'),
            enumField(body, 'visibility', Audience.values),
          );
  }

  CaseOperation asPrivateDraft() => CaseOperation(caseId, CommandKind.message, {
    'plainText': text,
    ...?correction?.fields,
  });

  CaseOperation withId(String id) =>
      CaseOperation(caseId, kind, body, operationId: id);
  JsonObject get json => {
    'caseId': caseId,
    'kind': kind.name,
    'body': body,
    'operationId': operationId,
  };
}

class StaffMember {
  const StaffMember(this.id, this.name);
  factory StaffMember.fromJson(JsonObject data) =>
      StaffMember(field<String>(data, 'id'), field<String>(data, 'username'));
  final String id, name;
}

class StaffPage {
  const StaffPage(this.items, this.cursor);

  factory StaffPage.fromJson(JsonObject data) => StaffPage(
    List.unmodifiable(
      field<List<Object?>>(
        data,
        'items',
      ).map((row) => StaffMember.fromJson(jsonObject(row))),
    ),
    data['nextCursor'] == null ? null : field<String>(data, 'nextCursor'),
  );

  final List<StaffMember> items;
  final String? cursor;
}

class ThreadEntry {
  const ThreadEntry({
    required this.id,
    required this.sequence,
    required this.senderId,
    required this.senderName,
    required this.audience,
    required this.plainText,
    required this.committedAt,
    this.correctsSequence,
  });
  factory ThreadEntry.fromJson(JsonObject data) => ThreadEntry(
    id: field<String>(data, 'id'),
    sequence: field<int>(data, 'sequence'),
    senderId: field<String>(data, 'senderId'),
    senderName: field<String>(data, 'senderName'),
    audience: enumField(data, 'visibility', Audience.values),
    plainText: field<String>(data, 'plainText'),
    committedAt: timestamp(data, 'committedAt'),
    correctsSequence: data['correctsSequence'] == null
        ? null
        : field<int>(data, 'correctsSequence'),
  );
  final String id, senderId, senderName, plainText;
  final int sequence;
  final int? correctsSequence;
  final Audience audience;
  final DateTime committedAt;
}

class ThreadPage {
  const ThreadPage(
    this.items,
    this.cursor,
    this.previousCursor,
    this.hasMore,
    this.caseRevision,
  );
  factory ThreadPage.fromJson(JsonObject data) => ThreadPage(
    List.unmodifiable(
      field<List<Object?>>(
        data,
        'items',
      ).map((entry) => ThreadEntry.fromJson(jsonObject(entry))),
    ),
    field<String>(data, 'nextCursor'),
    data['previousCursor'] == null
        ? null
        : field<String>(data, 'previousCursor'),
    field<bool>(data, 'hasMore'),
    field<int>(data, 'caseRevision'),
  );
  final List<ThreadEntry> items;
  final String cursor;
  final String? previousCursor;
  final bool hasMore;
  final int caseRevision;
}
