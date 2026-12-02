import 'package:equatable/equatable.dart';

class GearAddOn extends Equatable {
  const GearAddOn({
    required this.id,
    required this.name,
    required this.hourlyRate,
    required this.dailyRate,
  });

  final String id;
  final String name;
  final double hourlyRate;
  final double dailyRate;

  double rateFor(String billingUnit) =>
      billingUnit == 'daily' ? dailyRate : hourlyRate;

  factory GearAddOn.fromMap(Map<String, dynamic> data) => GearAddOn(
    id: data['id'] is String ? data['id'] as String : '',
    name: data['name'] is String ? data['name'] as String : '',
    hourlyRate: (data['hourlyRate'] as num?)?.toDouble() ?? 0,
    dailyRate: (data['dailyRate'] as num?)?.toDouble() ?? 0,
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name.trim(),
    'hourlyRate': hourlyRate,
    'dailyRate': dailyRate,
  };

  @override
  List<Object?> get props => [id, name, hourlyRate, dailyRate];
}
