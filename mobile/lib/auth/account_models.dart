/// Account and school-membership domain models.
///
/// These models describe identity and membership returned by a trusted
/// authentication/API layer. They do not authenticate users by themselves.
enum SchoolRole {
  platformOwner,
  schoolAdmin,
  teacher,
  parentGuardian,
  student,
  staff,
}

enum MembershipStatus { active, suspended, pending, revoked }

class SignedInUser {
  const SignedInUser({
    required this.id,
    required this.displayName,
    required this.accountActive,
  });

  final String id;
  final String displayName;
  final bool accountActive;

  factory SignedInUser.fromJson(Map<String, Object?> json) {
    return SignedInUser(
      id: json['id'] as String,
      displayName: json['display_name'] as String? ?? '',
      accountActive: json['account_active'] as bool? ?? false,
    );
  }
}

class SchoolMembership {
  const SchoolMembership({
    required this.id,
    required this.schoolId,
    required this.schoolName,
    required this.role,
    required this.status,
  });

  final String id;
  final String schoolId;
  final String schoolName;
  final SchoolRole role;
  final MembershipStatus status;

  bool get isActive => status == MembershipStatus.active;

  factory SchoolMembership.fromJson(Map<String, Object?> json) {
    return SchoolMembership(
      id: json['id'] as String,
      schoolId: json['school_id'] as String,
      schoolName: json['school_name'] as String? ?? '',
      role: _parseRole(json['role'] as String?),
      status: _parseMembershipStatus(json['status'] as String?),
    );
  }
}

SchoolRole _parseRole(String? value) {
  switch (value) {
    case 'platform_owner':
      return SchoolRole.platformOwner;
    case 'school_admin':
      return SchoolRole.schoolAdmin;
    case 'teacher':
      return SchoolRole.teacher;
    case 'parent_guardian':
    case 'guardian':
      return SchoolRole.parentGuardian;
    case 'student':
      return SchoolRole.student;
    case 'staff':
      return SchoolRole.staff;
    default:
      throw FormatException('Unknown school role: $value');
  }
}

MembershipStatus _parseMembershipStatus(String? value) {
  switch (value) {
    case 'active':
      return MembershipStatus.active;
    case 'suspended':
      return MembershipStatus.suspended;
    case 'pending':
      return MembershipStatus.pending;
    case 'revoked':
      return MembershipStatus.revoked;
    default:
      throw FormatException('Unknown membership status: $value');
  }
}

/// A session summary supplied by the authentication adapter after sign-in.
/// Never store access tokens in this model or in the ordinary SQLite database.
class AccountContext {
  const AccountContext({
    required this.user,
    required this.memberships,
    required this.activeMembershipId,
  });

  final SignedInUser user;
  final List<SchoolMembership> memberships;
  final String? activeMembershipId;

  SchoolMembership? get activeMembership {
    for (final membership in memberships) {
      if (membership.id == activeMembershipId &&
          membership.isActive) {
        return membership;
      }
    }
    return null;
  }

  factory AccountContext.fromApiJson(Map<String, Object?> json) {
    final rawUser = json['user'];
    final rawMemberships = json['memberships'];
    if (rawUser is! Map || rawMemberships is! List) {
      throw const FormatException('Invalid account context response.');
    }
    final user = SignedInUser.fromJson(
      rawUser.map((key, value) => MapEntry(key.toString(), value)),
    );
    final memberships = rawMemberships.map((item) {
      if (item is! Map) {
        throw const FormatException('Invalid school membership response.');
      }
      return SchoolMembership.fromJson(
        item.map((key, value) => MapEntry(key.toString(), value)),
      );
    }).toList(growable: false);
    final firstActive = memberships.where((item) => item.isActive).firstOrNull;
    return AccountContext(
      user: user,
      memberships: memberships,
      activeMembershipId: firstActive?.id,
    );
  }

  bool get canEnterSchoolApp =>
      user.accountActive && activeMembership != null;

  /// Selects an active membership already returned by the trusted auth API.
  /// This is a UI/session selection only; the server still authorizes every
  /// request against its current membership and record-level policies.
  AccountContext selectMembership(String membershipId) {
    SchoolMembership? selected;
    for (final membership in memberships) {
      if (membership.id == membershipId) {
        selected = membership;
        break;
      }
    }
    if (selected == null || !selected.isActive) {
      throw ArgumentError.value(
        membershipId,
        'membershipId',
        'Membership is not available or active for this account',
      );
    }
    return AccountContext(
      user: user,
      memberships: memberships,
      activeMembershipId: membershipId,
    );
  }

  AccountContext copyWith({String? activeMembershipId}) {
    return AccountContext(
      user: user,
      memberships: memberships,
      activeMembershipId: activeMembershipId ?? this.activeMembershipId,
    );
  }
}
