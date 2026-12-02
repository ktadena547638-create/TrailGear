import 'package:equatable/equatable.dart';

class AppState extends Equatable {
  const AppState({
    this.selectedHubId = '',
    this.selectedCategory = 'All',
    this.selectedSection = 'All',
    this.selectedGearId,
    this.rentalHours = 2,
    this.startAt,
  });

  final String selectedHubId;
  final String selectedCategory;
  final String selectedSection;
  final String? selectedGearId;
  final int rentalHours;
  final DateTime? startAt;

  AppState copyWith({
    String? selectedHubId,
    String? selectedCategory,
    String? selectedSection,
    String? selectedGearId,
    bool clearSelectedGear = false,
    int? rentalHours,
    DateTime? startAt,
  }) {
    return AppState(
      selectedHubId: selectedHubId ?? this.selectedHubId,
      selectedCategory: selectedCategory ?? this.selectedCategory,
      selectedSection: selectedSection ?? this.selectedSection,
      selectedGearId: clearSelectedGear
          ? null
          : selectedGearId ?? this.selectedGearId,
      rentalHours: rentalHours ?? this.rentalHours,
      startAt: startAt ?? this.startAt,
    );
  }

  @override
  List<Object?> get props => [
    selectedHubId,
    selectedCategory,
    selectedSection,
    selectedGearId,
    rentalHours,
    startAt,
  ];
}
