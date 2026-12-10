import 'trade_persona.dart';

/// User-configured working hours schedule used to reduce review friction
/// for trips taken during regular trade working hours (e.g., Mon-Fri 06:00-17:30).
class WorkSchedule {
  final bool enabled;
  /// ISO weekdays: 1 = Monday .. 7 = Sunday.
  final Set<int> workDays;
  final int startHour;
  final int startMinute;
  final int endHour;
  final int endMinute;

  const WorkSchedule({
    this.enabled = false,
    this.workDays = const {1, 2, 3, 4, 5},
    this.startHour = 6,
    this.startMinute = 0,
    this.endHour = 17,
    this.endMinute = 30,
  });

  bool isWithinWorkHours(DateTime dt) {
    if (!enabled) return false;
    if (!workDays.contains(dt.weekday)) return false;
    final currentMinutes = dt.hour * 60 + dt.minute;
    final startMinutes = startHour * 60 + startMinute;
    final endMinutes = endHour * 60 + endMinute;
    if (endMinutes >= startMinutes) {
      return currentMinutes >= startMinutes && currentMinutes <= endMinutes;
    }
    return currentMinutes >= startMinutes || currentMinutes <= endMinutes;
  }

  WorkSchedule copyWith({
    bool? enabled,
    Set<int>? workDays,
    int? startHour,
    int? startMinute,
    int? endHour,
    int? endMinute,
  }) {
    return WorkSchedule(
      enabled: enabled ?? this.enabled,
      workDays: workDays ?? this.workDays,
      startHour: startHour ?? this.startHour,
      startMinute: startMinute ?? this.startMinute,
      endHour: endHour ?? this.endHour,
      endMinute: endMinute ?? this.endMinute,
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'workDays': workDays.toList()..sort(),
        'startHour': startHour,
        'startMinute': startMinute,
        'endHour': endHour,
        'endMinute': endMinute,
      };

  factory WorkSchedule.fromJson(Map<String, dynamic> json) {
    final rawDays = (json['workDays'] as List<dynamic>?)
        ?.whereType<num>()
        .map((n) => n.toInt())
        .where((d) => d >= 1 && d <= 7)
        .toSet();
    return WorkSchedule(
      enabled: json['enabled'] as bool? ?? false,
      workDays:
          (rawDays != null && rawDays.isNotEmpty) ? rawDays : const {1, 2, 3, 4, 5},
      startHour: (json['startHour'] as num?)?.toInt() ?? 6,
      startMinute: (json['startMinute'] as num?)?.toInt() ?? 0,
      endHour: (json['endHour'] as num?)?.toInt() ?? 17,
      endMinute: (json['endMinute'] as num?)?.toInt() ?? 30,
    );
  }
}

/// Immutable model representing the user's home base and tax profile settings.
/// Used for Home Base Geofencing (TR 2021/1) to deterministically classify
/// commute origins and destinations via precise coordinates rather than brittle strings.
class UserProfile {
  final String? taxpayerName;
  final String? abn;
  final String? homeAddress;
  final double? homeLatitude;
  final double? homeLongitude;
  final double homeRadiusMeters;
  final TradePersona tradePersona;
  final WorkSchedule workSchedule;

  const UserProfile({
    this.taxpayerName,
    this.abn,
    this.homeAddress,
    this.homeLatitude,
    this.homeLongitude,
    this.homeRadiusMeters = 200.0,
    this.tradePersona = TradePersona.otherSoleTrader,
    this.workSchedule = const WorkSchedule(),
  });

  bool get hasHomeCoordinates => homeLatitude != null && homeLongitude != null;

  UserProfile copyWith({
    String? taxpayerName,
    String? abn,
    String? homeAddress,
    double? homeLatitude,
    double? homeLongitude,
    double? homeRadiusMeters,
    TradePersona? tradePersona,
    WorkSchedule? workSchedule,
  }) {
    return UserProfile(
      taxpayerName: taxpayerName ?? this.taxpayerName,
      abn: abn ?? this.abn,
      homeAddress: homeAddress ?? this.homeAddress,
      homeLatitude: homeLatitude ?? this.homeLatitude,
      homeLongitude: homeLongitude ?? this.homeLongitude,
      homeRadiusMeters: homeRadiusMeters ?? this.homeRadiusMeters,
      tradePersona: tradePersona ?? this.tradePersona,
      workSchedule: workSchedule ?? this.workSchedule,
    );
  }

  Map<String, dynamic> toJson() => {
        if (taxpayerName != null) 'taxpayerName': taxpayerName,
        if (abn != null) 'abn': abn,
        if (homeAddress != null) 'homeAddress': homeAddress,
        if (homeLatitude != null) 'homeLatitude': homeLatitude,
        if (homeLongitude != null) 'homeLongitude': homeLongitude,
        'homeRadiusMeters': homeRadiusMeters,
        'tradePersona': tradePersona.id,
        'workSchedule': workSchedule.toJson(),
      };

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    final rawSchedule = json['workSchedule'] ?? json['work_schedule'];
    return UserProfile(
      taxpayerName:
          json['taxpayerName'] as String? ?? json['taxpayer_name'] as String?,
      abn: json['abn'] as String?,
      homeAddress:
          json['homeAddress'] as String? ?? json['home_address'] as String?,
      homeLatitude: (json['homeLatitude'] ?? json['home_latitude']) != null
          ? (json['homeLatitude'] ?? json['home_latitude'] as num).toDouble()
          : null,
      homeLongitude: (json['homeLongitude'] ?? json['home_longitude']) != null
          ? (json['homeLongitude'] ?? json['home_longitude'] as num).toDouble()
          : null,
      homeRadiusMeters:
          (json['homeRadiusMeters'] ?? json['home_radius_meters'] as num?)
                  ?.toDouble() ??
              200.0,
      tradePersona: TradePersonaMetadata.fromId(
          (json['tradePersona'] ?? json['trade_persona']) as String?),
      workSchedule: rawSchedule is Map<String, dynamic>
          ? WorkSchedule.fromJson(rawSchedule)
          : const WorkSchedule(),
    );
  }
}
