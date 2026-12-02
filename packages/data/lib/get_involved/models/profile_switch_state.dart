/// One business a person can switch to.
class BusinessSummary {
  const BusinessSummary({
    required this.id,
    required this.name,
    required this.active,
    this.referralCode,
  });

  /// The Get Involved application the business came from. This is what the
  /// switch is asked for, because the business's own account may not exist
  /// yet (it is created the first time it is used).
  final String id;
  final String name;

  /// This is the profile in use right now.
  final bool active;
  final int? referralCode;

  factory BusinessSummary.fromJson(Map<String, dynamic> json) {
    final name = (json['business_name'] as String?)?.trim();
    return BusinessSummary(
      id: json['submission_id'] as String,
      name: name == null || name.isEmpty ? 'My business' : name,
      active: json['is_active'] == true,
      referralCode: (json['referral_code'] as num?)?.toInt(),
    );
  }
}

/// Which profiles an account can use. An approved Get Involved application is
/// a business; a person can have up to [maxBusinesses].
class ProfileSwitchState {
  const ProfileSwitchState({
    required this.available,
    required this.businessActive,
    this.businessName,
    this.businesses = const [],
    this.ownerName,
  });

  /// The most businesses one person can have.
  static const maxBusinesses = 5;

  /// May this account switch between its Individual profile and a business?
  final bool available;

  /// True while a Business profile is the one in use.
  final bool businessActive;

  /// The name of the business in use, or of the first business when the
  /// Individual profile is in use.
  final String? businessName;

  /// Every approved business of the person, oldest first.
  final List<BusinessSummary> businesses;

  /// The person's own name, so the Individual option can be labelled while a
  /// business is in use (a business account has no name of its own).
  final String? ownerName;

  /// The business in use, if any.
  BusinessSummary? get activeBusiness {
    for (final b in businesses) {
      if (b.active) return b;
    }
    return null;
  }

  static const unavailable =
      ProfileSwitchState(available: false, businessActive: false);

  /// Builds the state from the rows of `get_my_profiles` (one per business).
  factory ProfileSwitchState.fromProfileRows(List<dynamic> rows) {
    final businesses = [
      for (final row in rows)
        BusinessSummary.fromJson(Map<String, dynamic>.from(row as Map)),
    ];
    if (businesses.isEmpty) return unavailable;

    final first = Map<String, dynamic>.from(rows.first as Map);
    final active = businesses.where((b) => b.active).toList();
    final owner = (first['owner_name'] as String?)?.trim();
    return ProfileSwitchState(
      available: true,
      businessActive: active.isNotEmpty,
      businessName: (active.isNotEmpty ? active.first : businesses.first).name,
      businesses: businesses,
      ownerName: owner == null || owner.isEmpty ? null : owner,
    );
  }

  /// Builds the state from the single row of the older
  /// `get_profile_switch_state` (databases without several businesses).
  factory ProfileSwitchState.fromLegacyRow(Map<String, dynamic> row) {
    final available = (row['available'] as bool?) ?? false;
    final name = row['business_name'] as String?;
    final active = row['active_profile'] == 'business';
    return ProfileSwitchState(
      available: available,
      businessActive: active,
      businessName: name,
      businesses: available
          ? [
              BusinessSummary(
                id: '',
                name: (name == null || name.trim().isEmpty)
                    ? 'My business'
                    : name.trim(),
                active: active,
              ),
            ]
          : const [],
    );
  }
}
