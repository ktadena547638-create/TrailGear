// Manages renter catalog filter selections and chosen rental duration.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/app_state.dart';

// Updates selected hub, category, section, and rental time in AppState.
class AppStateController extends Notifier<AppState> {
  @override
  AppState build() => const AppState();

  void selectHub(String id) => state = state.copyWith(selectedHubId: id);

  void selectCategory(String category) =>
      state = state.copyWith(selectedCategory: category);

  void selectSection(String section) =>
      state = state.copyWith(selectedSection: section);

  // Clears hub, category, and section filters back to showing all gear.
  void resetFilters() => state = state.copyWith(
    selectedHubId: '',
    selectedCategory: 'All',
    selectedSection: 'All',
  );

  void selectGear(String id) => state = state.copyWith(selectedGearId: id);

  void setRentalHours(int hours) => state = state.copyWith(rentalHours: hours);

  void setStartAt(DateTime time) => state = state.copyWith(startAt: time);
}

// Exposes the AppStateController to widgets watching catalog filters.
final appStateProvider = NotifierProvider<AppStateController, AppState>(
  AppStateController.new,
);
