import 'dart:convert';

import 'package:flutter/widgets.dart';

enum CopyKey {
  threadEntryNumber,
  correctionLink,
  correctEntry,
  correctingEntry,
  cancelCorrection,
  correctionUnavailable,
  correctionPermission,
  assigned,
  inProgress,
  resolved,
  claimedEvent,
  assignedEvent,
  startedEvent,
  reopenedEvent,
  priorityEvent,
  internalNote,
  publicReply,
  thread,
  caseTab,
  actions,
  claim,
  assign,
  start,
  resolve,
  reopen,
  setPriority,
  chooseAgent,
  searchStaff,
  firstStaffPage,
  moreStaff,
  outcome,
  solved,
  workaround,
  referred,
  reason,
  reasonValidation,
  refreshCase,
  updatedCase,
  pendingElsewhere,
  discardWork,
  discardWorkInfo,
  retryWork,
  noMessages,
  compose,
  recordMessage,
  messageRecorded,
  publicConfirmation,
  publicInfo,
  messageValidation,
  resolvedThread,
  refreshThread,
  moreEntries,
  earlierEntries,
  staleRevision,
  invalidTransition,
  supervisorRequired,
  assignedRequired,
  assigneeUnavailable,
  anyStatus,
  anyAssignment,
  mine,
  entryBy,
  caseAge,
  threadRefreshFailed,
  emptyAgentList,
  historyOutcome,
  pendingCase,
  technicalFailure,
  appName,
  environment,
  accessTitle,
  accessInfo,
  signInGoogle,
  signInMicrosoft,
  signInApple,
  signInFacebook,
  workforceRejected,
  username,
  password,
  signIn,
  signOut,
  signOutOffline,
  retry,
  back,
  loading,
  inbox,
  newCase,
  inboxInfo,
  search,
  applyFilters,
  anyPriority,
  emptyTitle,
  emptyInfo,
  noMatches,
  refresh,
  loadMore,
  selectCase,
  subject,
  category,
  priority,
  reference,
  referenceHelp,
  create,
  created,
  draft,
  saveDraft,
  discardPending,
  uncertain,
  retrySave,
  details,
  caseId,
  status,
  assignment,
  unassigned,
  context,
  unverified,
  contextOffline,
  history,
  loadEarlier,
  earlierLoaded,
  historyBeginning,
  historyRefresh,
  createdEvent,
  dateLabel,
  open,
  order,
  product,
  account,
  other,
  low,
  normal,
  high,
  urgent,
  invalidSubject,
  invalidReference,
  invalidCredentials,
  credentialsRejected,
  sessionExpired,
  agentRequired,
  caseUnavailable,
  network,
  failed,
  busy,
  conflict,
  invalidCase,
  cursorExpired,
  storageError,
  configError,
  contentError,
  resume,
  ownerTitle,
  ownerInfo,
  filters,
  privateMode,
}

const _asset = 'public/supportflow.model.json';
final _variables = RegExp(r'\{([a-zA-Z][a-zA-Z0-9]*)\}');

class Content {
  const Content._(this._locales);
  final Map<String, Map<String, String>> _locales;

  static Future<Content> load(AssetBundle bundle) async =>
      parse(await bundle.loadString(_asset));

  Iterable<Locale> get locales => _locales.keys.map(Locale.new);

  String text(
    Locale locale,
    CopyKey key, [
    Map<String, String> args = const {},
  ]) {
    final dictionary = _locales[locale.languageCode] ?? _locales['en']!;
    final message = dictionary[key.name]!;
    return message.replaceAllMapped(_variables, (match) {
      final name = match.group(1)!;
      return args[name] ??
          (throw ArgumentError('Missing content argument: $name'));
    });
  }

  static Content parse(String source) {
    if (source.length > 65536) throw const FormatException('Content too large');
    final data = jsonDecode(source);
    _rejectDuplicates(source);
    if (data is! Map<String, dynamic> ||
        data.length != 3 ||
        data['schemaVersion'] != 1 ||
        data['defaultLocale'] != 'en' ||
        data['locales'] is! Map<String, dynamic>) {
      throw const FormatException('Invalid content model');
    }

    final locales = data['locales'] as Map<String, dynamic>;
    final keys = CopyKey.values.map((key) => key.name).toSet();
    final parsed = <String, Map<String, String>>{};
    for (final entry in locales.entries) {
      final locale = entry.key;
      final value = entry.value;
      if (!RegExp(r'^[a-z]{2}$').hasMatch(locale) ||
          value is! Map<String, dynamic> ||
          value.length != keys.length ||
          !keys.every(
            (key) =>
                value[key] is String &&
                (value[key] as String).trim().isNotEmpty,
          )) {
        throw const FormatException('Invalid locale or dictionary');
      }
      parsed[locale] = Map<String, String>.from(value);
    }
    final base = parsed['en'];
    if (base == null) throw const FormatException('Missing default locale');
    for (final value in parsed.values) {
      for (final key in keys) {
        if (_placeholders(base[key]!) != _placeholders(value[key]!)) {
          throw const FormatException('Content placeholder mismatch');
        }
      }
    }
    return Content._(parsed);
  }

  static String _placeholders(String text) =>
      (_variables.allMatches(text).map((match) => match.group(1)!).toList()
            ..sort())
          .join(',');

  static void _rejectDuplicates(String source) {
    // JSON decoding already checked grammar. Tokenize strings intact so braces inside copy have no effect.
    final tokens = RegExp(r'"(?:[^"\\]|\\.)*"\s*:?|[{}]').allMatches(source);
    final seen = <Set<String>>[];
    for (final match in tokens) {
      final token = match.group(0)!;
      if (token == '{') {
        seen.add({});
      } else if (token == '}') {
        seen.removeLast();
      } else if (token.endsWith(':')) {
        final key = jsonDecode(token.substring(0, token.length - 1)) as String;
        if (!seen.last.add(key)) {
          throw const FormatException('Duplicate content key');
        }
      }
    }
  }
}

class ContentScope extends InheritedWidget {
  const ContentScope({required this.content, required super.child, super.key});
  final Content content;

  static Content of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ContentScope>()!.content;

  @override
  bool updateShouldNotify(ContentScope oldWidget) =>
      content != oldWidget.content;
}

extension LocalCopy on BuildContext {
  String copy(CopyKey key, [Map<String, String> args = const {}]) =>
      ContentScope.of(this).text(Localizations.localeOf(this), key, args);
}
