import '../../shared/api.dart';
import '../../shared/content.dart';

enum Category { order, product, account, other }

enum Priority { low, normal, high, urgent }

enum CaseStatus { open, assigned, inProgress, resolved }

enum AssignmentFilter { mine, unassigned }

extension CaseStatusText on CaseStatus {
  CopyKey get label => switch (this) {
    CaseStatus.open => CopyKey.open,
    CaseStatus.assigned => CopyKey.assigned,
    CaseStatus.inProgress => CopyKey.inProgress,
    CaseStatus.resolved => CopyKey.resolved,
  };
}

extension CategoryText on Category {
  CopyKey get label => switch (this) {
    Category.order => CopyKey.order,
    Category.product => CopyKey.product,
    Category.account => CopyKey.account,
    Category.other => CopyKey.other,
  };
}

extension PriorityText on Priority {
  CopyKey get label => switch (this) {
    Priority.low => CopyKey.low,
    Priority.normal => CopyKey.normal,
    Priority.high => CopyKey.high,
    Priority.urgent => CopyKey.urgent,
  };
}

class CaseSummary {
  const CaseSummary({
    required this.id,
    required this.subject,
    required this.category,
    required this.priority,
    required this.status,
    required this.updatedAt,
    required this.creatorId,
    required this.revision,
    required this.orderReference,
    this.assigneeId,
    this.assigneeName,
  });

  factory CaseSummary.fromJson(JsonObject data) {
    if (field<String>(data, 'source') != 'manual' ||
        field<int>(data, 'revision') < 1) {
      throw const ApiFailure('invalid_response');
    }
    return CaseSummary(
      id: field<String>(data, 'id'),
      subject: field<String>(data, 'subject'),
      category: enumField(data, 'category', Category.values),
      priority: enumField(data, 'priority', Priority.values),
      status: enumField(data, 'status', CaseStatus.values),
      updatedAt: timestamp(data, 'updatedAt'),
      creatorId: field<String>(data, 'creatorId'),
      revision: field<int>(data, 'revision'),
      orderReference: nullableString(data, 'orderReference'),
      assigneeId: data.containsKey('assigneeId')
          ? nullableString(data, 'assigneeId')
          : null,
      assigneeName: data.containsKey('assigneeName')
          ? nullableString(data, 'assigneeName')
          : null,
    );
  }
  final String id, subject, creatorId;
  final Category category;
  final Priority priority;
  final CaseStatus status;
  final DateTime updatedAt;
  final int revision;
  final String? orderReference, assigneeId, assigneeName;
}

String? nullableString(JsonObject data, String name) =>
    data.containsKey(name) && data[name] == null
    ? null
    : field<String>(data, name);

class CasePage {
  const CasePage(this.items, this.cursor);

  factory CasePage.fromJson(JsonObject data) => CasePage(
    List.unmodifiable(
      field<List<Object?>>(
        data,
        'items',
      ).map((row) => CaseSummary.fromJson(jsonObject(row))),
    ),
    nullableString(data, 'nextCursor'),
  );

  final List<CaseSummary> items;
  final String? cursor;
}

class CaseDetail {
  const CaseDetail(this.item, this.history);

  factory CaseDetail.fromJson(JsonObject data) => CaseDetail(
    CaseSummary.fromJson(jsonObject(data['item'])),
    CaseHistoryPage.fromJson(data),
  );

  final CaseSummary item;
  final CaseHistoryPage history;
}

class CaseHistoryPage {
  const CaseHistoryPage(this.events, this.cursor);

  factory CaseHistoryPage.fromJson(JsonObject data) {
    final events = field<List<Object?>>(data, 'events')
        .map((event) => CaseEvent.fromJson(jsonObject(event)))
        .toList(growable: false);
    if (events.isEmpty || events.first.revision < 1) {
      throw const ApiFailure('invalid_response');
    }
    for (var index = 1; index < events.length; index++) {
      if (events[index].revision <= events[index - 1].revision) {
        throw const ApiFailure('invalid_response');
      }
    }
    return CaseHistoryPage(
      List.unmodifiable(events),
      data.containsKey('nextEventCursor')
          ? nullableString(data, 'nextEventCursor')
          : null,
    );
  }

  final List<CaseEvent> events;
  final String? cursor;
}

enum EventKind {
  created,
  claimed,
  assigned,
  started,
  resolved,
  reopened,
  prioritized,
  messageAdded,
}

class CaseEvent {
  const CaseEvent(this.kind, this.revision, this.recordedAt, this.details);
  factory CaseEvent.fromJson(JsonObject data) => CaseEvent(
    enumField(data, 'kind', EventKind.values),
    field<int>(data, 'revision'),
    timestamp(data, 'recordedAt'),
    data['details'] == null ? const {} : jsonObject(data['details']),
  );
  final EventKind kind;
  final int revision;
  final DateTime recordedAt;
  final JsonObject details;

  CopyKey get label => switch (kind) {
    EventKind.created => CopyKey.createdEvent,
    EventKind.claimed => CopyKey.claimedEvent,
    EventKind.assigned => CopyKey.assignedEvent,
    EventKind.started => CopyKey.startedEvent,
    EventKind.resolved => CopyKey.resolved,
    EventKind.reopened => CopyKey.reopenedEvent,
    EventKind.prioritized => CopyKey.priorityEvent,
    EventKind.messageAdded =>
      details['visibility'] == 'internal'
          ? CopyKey.internalNote
          : CopyKey.publicReply,
  };
}

class CaseFilter {
  const CaseFilter({
    this.search = '',
    this.priority,
    this.status,
    this.assignment,
  });
  final String search;
  final Priority? priority;
  final CaseStatus? status;
  final AssignmentFilter? assignment;
  bool get active =>
      search.isNotEmpty ||
      priority != null ||
      status != null ||
      assignment != null;
  Map<String, String> query(String? cursor) => {
    if (search.isNotEmpty) 'q': search,
    if (priority != null) 'priority': priority!.name,
    if (status != null) 'status': status!.name,
    if (assignment != null) 'assignment': assignment!.name,
    'cursor': ?cursor,
  };
}

class CaseDraft {
  const CaseDraft({
    this.subject = '',
    this.category = Category.other,
    this.priority = Priority.normal,
    this.orderReference = '',
    this.operationId,
  });

  factory CaseDraft.fromJson(JsonObject data) => CaseDraft(
    subject: field<String>(data, 'subject'),
    category: enumField(data, 'category', Category.values),
    priority: enumField(data, 'priority', Priority.values),
    orderReference: field<String>(data, 'orderReference'),
    operationId: nullableString(data, 'operationId'),
  );

  final String subject, orderReference;
  final Category category;
  final Priority priority;
  final String? operationId;

  JsonObject get payload => {
    'subject': subject.trim(),
    'category': category.name,
    'priority': priority.name,
    if (orderReference.trim().isNotEmpty)
      'orderReference': orderReference.trim(),
  };

  JsonObject get saved => {
    'subject': subject,
    'category': category.name,
    'priority': priority.name,
    'orderReference': orderReference,
    'operationId': operationId,
  };

  CaseDraft withOperation(String? id) => CaseDraft(
    subject: subject,
    category: category,
    priority: priority,
    orderReference: orderReference,
    operationId: id,
  );
}
