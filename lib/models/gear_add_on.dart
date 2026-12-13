// Defines optional accessories that renters can add to a gear booking.
import 'package:equatable/equatable.dart';

// Represents an add-on item (such as a helmet or lock) with hourly and daily rates.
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

  // Returns the matching rate based on whether the booking is daily or hourly.
  double rateFor(String billingUnit) =>
      billingUnit == 'daily' ? dailyRate : hourlyRate;

  // Builds a GearAddOn from a Firestore map.
  factory GearAddOn.fromMap(Map<String, dynamic> data) => GearAddOn(
    id: data['id'] is String ? data['id'] as String : '',
    name: data['name'] is String ? data['name'] as String : '',
    hourlyRate: (data['hourlyRate'] as num?)?.toDouble() ?? 0,
    dailyRate: (data['dailyRate'] as num?)?.toDouble() ?? 0,
  );

  // Converts this add-on into a plain map for saving to Firestore.
  Map<String, Object?> toMap() => {
    'id': id,
    'name': name.trim(),
    'hourlyRate': hourlyRate,
    'dailyRate': dailyRate,
  };

  @override
  List<Object?> get props => [id, name, hourlyRate, dailyRate];
}
