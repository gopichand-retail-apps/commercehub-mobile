import '../../shared/api.dart';

enum StaffRole { owner, agent, supervisor }

class Session {
  const Session({
    required this.id,
    required this.username,
    required this.businessId,
    required this.siteId,
    required this.businessName,
    required this.siteName,
    required this.role,
    required this.expiresAt,
    required this.token,
  });

  factory Session.fromJson(JsonObject data, String token) => Session(
    id: field<String>(data, 'id'),
    username: field<String>(data, 'username'),
    businessId: field<String>(data, 'businessId'),
    siteId: field<String>(data, 'siteId'),
    businessName: field<String>(data, 'businessName'),
    siteName: field<String>(data, 'siteName'),
    role: enumField(data, 'role', StaffRole.values),
    expiresAt: timestamp(data, 'expiresAt'),
    token: token,
  );

  final String id, username, businessId, siteId, businessName, siteName, token;
  final StaffRole role;
  final DateTime expiresAt;

  (String, String) get scopeKey => (token, draftKey);
  ((String, String), StaffRole) get accessKey => (scopeKey, role);

  bool hasSameProfile(Session other) =>
      accessKey == other.accessKey &&
      username == other.username &&
      businessName == other.businessName &&
      siteName == other.siteName &&
      expiresAt == other.expiresAt;

  String get draftKey => 'case-draft:$businessId:$siteId:$id';
  bool get canWorkCases => role != StaffRole.owner;
  bool get isSupervisor => role == StaffRole.supervisor;
  String get workKey => '$draftKey:work';
}
