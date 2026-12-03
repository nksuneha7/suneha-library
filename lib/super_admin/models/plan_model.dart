import '../../services/canonical_entitlement.dart';

class PlanModel {
  final String id;
  final String name;
  final String description;
  final int studentLimit;
  final int deviceLimit;
  final double monthlyPrice;
  final double sixMonthPrice;
  final double yearlyPrice;
  final Map<String, bool> features;
  final int trialDays;
  final bool isPopular;
  final bool isActive;
  final int sortOrder;

  const PlanModel({
    required this.id,
    required this.name,
    required this.description,
    required this.studentLimit,
    required this.deviceLimit,
    required this.monthlyPrice,
    required this.sixMonthPrice,
    required this.yearlyPrice,
    required this.features,
    required this.trialDays,
    required this.isPopular,
    required this.isActive,
    required this.sortOrder,
  });

  factory PlanModel.fromMap(String id, Map<String, dynamic> map) {
    final prices = Map<String, dynamic>.from(map['prices'] ?? {});
    final features = Map<String, dynamic>.from(map['features'] ?? {});
    final limits = EntitlementLimits.fromPlanMap(map).limits;
    return PlanModel(
      id: id,
      name: _text(map['name'], fallback: id),
      description: _text(map['description']),
      studentLimit: limits.activeStudents.legacyValue,
      deviceLimit: limits.devices.legacyValue,
      monthlyPrice: _toDouble(prices['monthly'] ?? map['monthlyPrice']),
      sixMonthPrice: _toDouble(prices['sixMonth']),
      yearlyPrice: _toDouble(prices['yearly'] ?? map['yearlyPrice']),
      features: features.map((key, value) => MapEntry(key, value == true)),
      trialDays: _toInt(map['trialDays']),
      isPopular: map['isPopular'] == true,
      isActive: map['isActive'] == true,
      sortOrder: _toInt(map['sortOrder']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'description': description,
      'studentLimit': studentLimit,
      'deviceLimit': deviceLimit,
      'prices': {
        'monthly': monthlyPrice,
        'sixMonth': sixMonthPrice,
        'yearly': yearlyPrice,
      },
      'features': features,
      'trialDays': trialDays,
      'isPopular': isPopular,
      'isActive': isActive,
      'sortOrder': sortOrder,
    };
  }
}

String _text(dynamic value, {String fallback = ''}) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? fallback : text;
}

int _toInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

double _toDouble(dynamic value) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}
