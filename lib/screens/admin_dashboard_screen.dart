// Admin control center for fleet analytics, sales reports, user roles, and hub management.
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/booking.dart';
import '../models/gear_item.dart';
import '../models/hub.dart';
import '../providers/admin_service_provider.dart';
import '../providers/auth_service_provider.dart';
import '../providers/gear_provider.dart';
import '../providers/hub_service_provider.dart';
import '../providers/hubs_provider.dart';
import '../providers/notification_service_provider.dart';
import '../providers/user_profile_provider.dart';
import '../providers/vendor_bookings_provider.dart';
import '../services/sample_data_service.dart';
import '../theme/app_colors.dart';
import '../utils/currency.dart';
import '../utils/date_format.dart';
import '../utils/error_mapper.dart';
import '../utils/fleet_metrics.dart';
import '../utils/sales_metrics.dart';
import '../widgets/dialogs/hub_editor_dialog.dart';
import '../widgets/export_sales_dialog.dart';
import '../widgets/fleet_drilldown_sheet.dart';
import '../widgets/gear_details_sheet.dart';
import '../widgets/gear_reviews_panel.dart';
import '../widgets/gear_thumbnail.dart';
import '../widgets/hub_map.dart';
import '../widgets/live_fleet_map_card.dart';
import '../widgets/notifications_sheet.dart';
import '../widgets/profile_avatar.dart';
import '../widgets/sales_calendar_section.dart';
import '../widgets/status_badge.dart';
import '../widgets/topo_header.dart';
import '../widgets/vendor_metric_card.dart';

// Hosts the three-tab Admin Dashboard (Overview, Users & Roles, Manage Hubs).
class AdminDashboardScreen extends ConsumerStatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  ConsumerState<AdminDashboardScreen> createState() =>
      _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends ConsumerState<AdminDashboardScreen> {
  int _periodDays = 30;
  late Future<Map<String, dynamic>> _dashboard;
  late final Stream<List<Map<String, dynamic>>> _usersStream;
  String _selectedHubId = '';
  String _userSearch = '';
  String _roleFilter = 'all';
  String _hubSearch = '';
  final TextEditingController _hubSearchController = TextEditingController();
  bool _didBackfillPublicIds = false;
  late DateTime _selectedDay;
  late int _displayYear;
  late int _displayMonth;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedDay = DateTime(now.year, now.month, now.day);
    _displayYear = now.year;
    _displayMonth = now.month;
    _dashboard = ref.read(adminServiceProvider).getDashboard(_periodDays);
    _usersStream = ref.read(adminServiceProvider).watchUsers();
  }

  @override
  void dispose() {
    _hubSearchController.dispose();
    super.dispose();
  }

  // Reloads usage and condition analytics for the chosen day range (7, 30, or 90 days).
  void _selectPeriod(int value) {
    setState(() {
      _periodDays = value;
      _dashboard = ref.read(adminServiceProvider).getDashboard(value);
    });
  }

  Future<void> _signOut() async {
    try {
      await ref.read(authServiceProvider).signOut();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Sign out failed: ${ErrorMapper.message(error)}')),
        );
      }
    }
  }

  Future<void> _loadSampleData() async {
    try {
      final result = await SampleDataService().loadSampleFleetAndOrders();
      if (!mounted) return;
      _selectPeriod(_periodDays);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Loaded ${result.hubs} Davao hubs, ${result.gear} gear items, and ${result.bookings} orders.',
          ),
          backgroundColor: kSuccessGreen,
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Could not load sample data: ${ErrorMapper.message(error)}',
            ),
            backgroundColor: kAlertRed,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Admin'),
          actions: [
            const NotificationsBellButton(),
            IconButton(
              tooltip: 'Manage gear',
              onPressed: () => context.push('/vendor/manage'),
              icon: const Icon(Icons.inventory_2_outlined),
            ),
            IconButton(
              tooltip: 'Profile',
              onPressed: () => context.push('/profile'),
              icon: const Icon(Icons.person_outline),
            ),
            PopupMenuButton<String>(
              tooltip: 'More actions',
              icon: const Icon(Icons.more_vert),
              onSelected: (value) {
                if (value == 'vendor') context.go('/vendor');
                if (value == 'renter') context.go('/renter');
                if (value == 'signout') _signOut();
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'vendor',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.storefront_outlined, color: kPineGreen),
                    title: Text('Switch to Staff'),
                  ),
                ),
                PopupMenuItem(
                  value: 'renter',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.explore_outlined, color: kPineGreen),
                    title: Text('Switch to Renter'),
                  ),
                ),
                PopupMenuDivider(),
                PopupMenuItem(
                  value: 'signout',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.logout, color: kAlertRed),
                    title: Text('Sign out'),
                  ),
                ),
              ],
            ),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: kPureWhite,
            unselectedLabelColor: Color(0xCCFFFFFF),
            indicatorColor: kPureWhite,
            tabs: [
              Tab(text: 'Overview'),
              Tab(text: 'Users & Roles'),
              Tab(text: 'Manage Hubs'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _buildOverviewTab(),
            _buildUsersTab(),
            _buildHubsTab(),
          ],
        ),
      ),
    );
  }

  /// Computes most/least used gear lists from the hub-filtered gear and bookings.
  (List<Map<String, dynamic>>, List<Map<String, dynamic>>) _computeGearUsage(
    List<GearItem> gears,
    List<Booking> periodBookings,
  ) {
    final gearNames = <String, String>{};
    final rentalCounts = <String, int>{};
    for (final g in gears) {
      gearNames[g.id] = g.name.trim().isEmpty ? 'Unnamed Gear' : g.name.trim();
      rentalCounts[g.id] = 0;
    }
    var completedCount = 0;
    for (final b in periodBookings) {
      if (b.status != BookingStatus.returned) continue;
      completedCount++;
      if (b.gearId.isNotEmpty) {
        gearNames.putIfAbsent(
          b.gearId,
          () => b.gearName.trim().isEmpty ? 'Unnamed Gear' : b.gearName.trim(),
        );
        rentalCounts[b.gearId] = (rentalCounts[b.gearId] ?? 0) + 1;
      }
    }
    if (completedCount == 0 || rentalCounts.isEmpty) {
      return (const [], const []);
    }
    final entries =
        rentalCounts.entries
            .map(
              (e) => <String, dynamic>{
                'gearId': e.key,
                'name': gearNames[e.key] ?? 'Unnamed Gear',
                'completedRentals': e.value,
              },
            )
            .toList()
          ..sort((a, b) {
            final cmp = (b['completedRentals'] as int).compareTo(
              a['completedRentals'] as int,
            );
            if (cmp != 0) return cmp;
            return (a['name'] as String).toLowerCase().compareTo(
              (b['name'] as String).toLowerCase(),
            );
          });

    final highest = entries.first['completedRentals'] as int;
    final lowest = entries.last['completedRentals'] as int;
    final mostUsed = highest > 0
        ? entries.where((e) => e['completedRentals'] == highest).toList()
        : const <Map<String, dynamic>>[];
    final leastUsed = highest == lowest
        ? const <Map<String, dynamic>>[]
        : (entries.where((e) => e['completedRentals'] == lowest).toList()
            ..sort(
              (a, b) => (a['name'] as String).toLowerCase().compareTo(
                (b['name'] as String).toLowerCase(),
              ),
            ));
    return (mostUsed, leastUsed);
  }

  // Renders fleet metrics, sales calendar, live map, and usage analytics for the Overview tab.
  Widget _buildOverviewTab() {
    return FutureBuilder<Map<String, dynamic>>(
      future: _dashboard,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Could not load admin data: ${ErrorMapper.message(snapshot.error!)}',
              ),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final allHubs = ref.watch(hubsProvider).asData?.value ?? const <Hub>[];
        final allBookings =
            ref.watch(vendorBookingsProvider).asData?.value ??
            const <Booking>[];
        final allGears =
            ref.watch(gearProvider).asData?.value ?? const <GearItem>[];

        final activeHubFilter =
            _selectedHubId.isNotEmpty &&
                allHubs.any((h) => h.id == _selectedHubId)
            ? _selectedHubId
            : '';

        final filteredHubs = activeHubFilter.isEmpty
            ? allHubs
            : allHubs.where((h) => h.id == activeHubFilter).toList();
        final filteredGears = activeHubFilter.isEmpty
            ? allGears
            : allGears.where((g) => g.hubId == activeHubFilter).toList();
        final filteredBookings = activeHubFilter.isEmpty
            ? allBookings
            : allBookings.where((b) => b.hubId == activeHubFilter).toList();

        final cutoff = DateTime.now().subtract(Duration(days: _periodDays));
        final periodBookings = filteredBookings.where((b) {
          final d = b.returnedAt ?? b.createdAt ?? b.startAt;
          return !d.isBefore(cutoff);
        }).toList();
        final periodSales = SalesSummary.fromBookings(periodBookings);
        final fleetMetrics = FleetMetrics.compute(
          gears: filteredGears,
          bookings: filteredBookings,
        );
        final totalActiveUnits =
            fleetMetrics.readyToRent +
            fleetMetrics.forPickup +
            fleetMetrics.inUse;
        final utilizationPct = totalActiveUnits == 0
            ? 0.0
            : ((fleetMetrics.forPickup + fleetMetrics.inUse) /
                      totalActiveUnits) *
                  100;
        final activeRentals = filteredBookings
            .where((b) => b.status == BookingStatus.active)
            .toList();
        final (mostUsed, leastUsed) = _computeGearUsage(
          filteredGears,
          periodBookings,
        );

        return RefreshIndicator(
          onRefresh: () async {
            _selectPeriod(_periodDays);
            await _dashboard;
          },
          child: ListView(
            children: [
              SizedBox(
                width: double.infinity,
                child: Stack(
                  children: [
                    const TopoHeader(
                      title: 'TrailGear overview',
                      subtitle: 'Admin control center',
                    ),
                    if (ref.watch(userProfileProvider).asData?.value['role'] ==
                        'admin')
                      Positioned(
                        top: 8,
                        right: 8,
                        child: IconButton(
                          tooltip: 'Load sample data',
                          onPressed: _loadSampleData,
                          iconSize: 18,
                          visualDensity: VisualDensity.compact,
                          color: kPureWhite.withValues(alpha: 0.72),
                          icon: const Icon(Icons.dataset_outlined),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: activeHubFilter,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Filter by hub',
                        prefixIcon: Icon(
                          Icons.location_on_outlined,
                          color: kPineGreen,
                        ),
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('All Hubs'),
                        ),
                        ...allHubs.map(
                          (hub) => DropdownMenuItem(
                            value: hub.id,
                            child: Text(
                              hub.isActive
                                  ? hub.name
                                  : '${hub.name} (${hub.statusLabel})',
                            ),
                          ),
                        ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          setState(() => _selectedHubId = value);
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            initialValue: _periodDays,
                            decoration: const InputDecoration(
                              labelText: 'Rental reporting period',
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 7,
                                child: Text('Last 7 days'),
                              ),
                              DropdownMenuItem(
                                value: 30,
                                child: Text('Last 30 days'),
                              ),
                              DropdownMenuItem(
                                value: 90,
                                child: Text('Last 90 days'),
                              ),
                              DropdownMenuItem(
                                value: 365,
                                child: Text('Last 12 months'),
                              ),
                            ],
                            onChanged: (value) {
                              if (value != null) _selectPeriod(value);
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          height: 48,
                          child: OutlinedButton.icon(
                            onPressed: () => showExportSalesDialog(
                              context,
                              allBookings: filteredBookings,
                              selectedDay: _selectedDay,
                              selectedYear: _displayYear,
                              selectedMonth: _displayMonth,
                              reportingPeriodDays: _periodDays,
                              includeAllTime: true,
                            ),
                            style: OutlinedButton.styleFrom(
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            icon: const Icon(Icons.download_rounded, size: 18),
                            label: const Text('Export'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    LiveFleetMapCard(
                      hubs: filteredHubs,
                      activeRentals: activeRentals,
                    ),
                    const SizedBox(height: 12),
                    _buildLiveFleetBreakdown(
                      gears: filteredGears,
                      bookings: filteredBookings,
                      metrics: fleetMetrics,
                    ),
                    const SizedBox(height: 12),
                    _buildAdminSalesOverviewCard(
                      periodSales: periodSales,
                      utilizationPct: utilizationPct,
                    ),
                    const SizedBox(height: 12),
                    SalesCalendarSection(
                      bookings: filteredBookings,
                      selectedDay: _selectedDay,
                      displayYear: _displayYear,
                      displayMonth: _displayMonth,
                      onSelectDay: (day) => setState(() => _selectedDay = day),
                      onChangeMonth: (year, month) => setState(() {
                        _displayYear = year;
                        _displayMonth = month;
                      }),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Most used gear',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                    ),
                    _usageList(
                      mostUsed,
                      empty: 'No completed rentals in this period.',
                      gears: filteredGears,
                      bookings: filteredBookings,
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Least used gear',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                    ),
                    _usageList(
                      leastUsed,
                      empty: 'No additional items to compare',
                      gears: filteredGears,
                      bookings: filteredBookings,
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      'Fleet condition',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _condition(
                          'Good',
                          filteredGears
                              .where((g) => g.condition == 'good')
                              .toList(),
                        ),
                        _condition(
                          'Fair / Worn',
                          filteredGears
                              .where((g) => g.condition == 'fair_worn')
                              .toList(),
                        ),
                        _condition(
                          'Damaged',
                          filteredGears
                              .where((g) => g.condition == 'damaged')
                              .toList(),
                        ),
                        _condition(
                          'Under repair',
                          filteredGears
                              .where(
                                (g) =>
                                    g.underRepair ||
                                    g.condition == 'under_repair',
                              )
                              .toList(),
                        ),
                        _condition(
                          'Retired',
                          filteredGears
                              .where((g) => g.condition == 'retired')
                              .toList(),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // Renders searchable user accounts with role assignment, hub linking, and blacklist actions.
  Widget _buildUsersTab() {
    final hubs = ref.watch(hubsProvider).asData?.value ?? const <Hub>[];
    final hubNames = {for (final h in hubs) h.id: h.name};

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Search by name, @username, email, or 6-digit ID',
            ),
            onChanged: (value) =>
                setState(() => _userSearch = value.trim().toLowerCase()),
          ),
        ),
        Expanded(
          child: StreamBuilder<List<Map<String, dynamic>>>(
            stream: _usersStream,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'Could not load users: ${ErrorMapper.message(snapshot.error!)}',
                    ),
                  ),
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final allUsers = snapshot.data!
                  .where((u) => u['isDeleted'] != true)
                  .toList();
              if (!_didBackfillPublicIds) {
                _didBackfillPublicIds = true;
                final adminService = ref.read(adminServiceProvider);
                adminService.backfillMissingPublicIds(allUsers);
                adminService.migrateLegacyVendorRoles(allUsers);
              }
              final roleCounts = <String, int>{
                'all': allUsers.length,
                'admin': 0,
                'staff': 0,
                'renter': 0,
              };
              for (final u in allUsers) {
                final raw = (u['role'] as String? ?? 'renter').toLowerCase();
                final r = raw == 'vendor' ? 'staff' : raw;
                if (roleCounts.containsKey(r)) {
                  roleCounts[r] = roleCounts[r]! + 1;
                }
              }
              final query = _userSearch.replaceFirst(RegExp(r'^[#@]+'), '');
              final filtered = allUsers.where((u) {
                final rawRole = (u['role'] as String? ?? 'renter').toLowerCase();
                final role = rawRole == 'vendor' ? 'staff' : rawRole;
                if (_roleFilter != 'all' && role != _roleFilter) {
                  return false;
                }
                if (_userSearch.isEmpty) return true;
                final name = (u['displayName'] as String? ?? '').toLowerCase();
                final username = (u['username'] as String? ?? '').toLowerCase();
                final email = (u['email'] as String? ?? '').toLowerCase();
                final publicId = (u['publicId'] as String? ?? '').toLowerCase();
                return name.contains(_userSearch) ||
                    username.contains(query) ||
                    email.contains(_userSearch) ||
                    publicId.contains(query) ||
                    role.contains(_userSearch);
              }).toList()
                ..sort((a, b) => (a['displayName'] as String? ?? '')
                    .toLowerCase()
                    .compareTo((b['displayName'] as String? ?? '').toLowerCase()));

              const filterTabs = [
                ('all', 'All'),
                ('admin', 'Admin'),
                ('staff', 'Staff'),
                ('renter', 'Renters'),
              ];

              return Column(
                children: [
                  SizedBox(
                    height: 44,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      itemCount: filterTabs.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final (value, label) = filterTabs[index];
                        final selected = _roleFilter == value;
                        final count = roleCounts[value] ?? 0;
                        return ChoiceChip(
                          label: Text('$label ($count)'),
                          selected: selected,
                          selectedColor: kPineGreen,
                          backgroundColor: kPureWhite,
                          labelStyle: TextStyle(
                            color: selected ? kPureWhite : kTrailCharcoal,
                            fontWeight: FontWeight.w600,
                            fontSize: 12.5,
                          ),
                          side: BorderSide(
                            color: selected ? kPineGreen : kStoneBorder,
                          ),
                          shape: const StadiumBorder(),
                          showCheckmark: false,
                          onSelected: (_) =>
                              setState(() => _roleFilter = value),
                        );
                      },
                    ),
                  ),
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(
                            child: Text('No users match your filter.'),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                            itemCount: filtered.length,
                            itemBuilder: (context, index) {
                  final user = filtered[index];
                  final name = user['displayName'] as String? ?? 'TrailGear user';
                  final username = user['username'] as String? ?? '';
                  final email = user['email'] as String? ?? '';
                  final publicId = user['publicId'] as String? ?? '';
                  final rawRole = (user['role'] as String? ?? 'renter').toLowerCase();
                  final role = rawRole == 'vendor' ? 'staff' : rawRole;
                  final isBlacklisted =
                      user['isBlacklisted'] == true ||
                      user['status'] == 'blacklisted';
                  final assignedHubId = user['assignedHubId'] as String?;
                  final assignedHubName = assignedHubId != null
                      ? hubNames[assignedHubId] ?? assignedHubId
                      : null;
                  final photoUrl = user['selfieUrl'] as String?;

                  return Card(
                    color: isBlacklisted
                        ? kAlertRed.withValues(alpha: 0.04)
                        : kPureWhite,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: isBlacklisted
                            ? kAlertRed.withValues(alpha: 0.45)
                            : kStoneBorder,
                      ),
                    ),
                    margin: const EdgeInsets.only(bottom: 10),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ProfileAvatar(
                            name: name,
                            photoUrl: photoUrl,
                            radius: 22,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15,
                                        color: kTrailCharcoal,
                                      ),
                                    ),
                                    if (publicId.isNotEmpty)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: kLightGreen,
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(color: kStoneBorder),
                                        ),
                                        child: Text(
                                          '#$publicId',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: kPineGreen,
                                          ),
                                        ),
                                      ),
                                    if (isBlacklisted)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: kAlertRed,
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                        child: const Text(
                                          'Blacklisted',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: kPureWhite,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  [
                                    if (username.isNotEmpty) '@$username',
                                    if (email.isNotEmpty) email,
                                  ].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: kSlateMoss,
                                    fontSize: 12.5,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  [
                                    'Role: $role',
                                    if (role == 'staff' && assignedHubName != null)
                                      'Hub: $assignedHubName',
                                  ].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: kPineGreen,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: () => _openManageUserSheet(user, hubs),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              minimumSize: const Size(0, 36),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text('Manage'),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Future<void> _openManageUserSheet(
    Map<String, dynamic> user,
    List<Hub> hubs,
  ) async {
    final uid = user['uid'] as String? ?? '';
    final name = user['displayName'] as String? ?? 'User';
    final username = user['username'] as String? ?? '';
    final email = user['email'] as String? ?? '';
    final publicId = user['publicId'] as String? ?? '';
    final photoUrl = user['selfieUrl'] as String?;
    final currentAdminUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    final isSelf = uid == currentAdminUid;

    var selectedRole = (user['role'] as String? ?? 'renter').toLowerCase();
    if (selectedRole == 'vendor') selectedRole = 'staff';
    if (!const {'renter', 'staff', 'admin'}.contains(selectedRole)) {
      selectedRole = 'renter';
    }
    var selectedHubId = user['assignedHubId'] as String?;
    if (selectedHubId != null && !hubs.any((h) => h.id == selectedHubId)) {
      selectedHubId = null;
    }
    var isBlacklisted =
        user['isBlacklisted'] == true || user['status'] == 'blacklisted';
    var busy = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          Future<void> saveRole() async {
            if (busy) return;
            setSheetState(() => busy = true);
            try {
              await ref
                  .read(adminServiceProvider)
                  .updateUserRole(
                    targetUid: uid,
                    role: selectedRole,
                    currentAdminUid: currentAdminUid,
                    assignedHubId: selectedHubId,
                  )
                  .timeout(
                    const Duration(seconds: 12),
                    onTimeout: () => throw StateError(
                      'Role update timed out. Please try again.',
                    ),
                  );
              await ref
                  .read(notificationServiceProvider)
                  .logSystemNotification(
                    title: 'User role updated',
                    message: '$name role changed to $selectedRole.',
                    type: 'role_updated',
                    targetRole: 'admin_only',
                    targetUid: uid,
                    targetUserId: uid,
                    hubId: selectedHubId,
                  );
              if (sheetContext.mounted) Navigator.pop(sheetContext);
              if (mounted) {
                ScaffoldMessenger.of(this.context).showSnackBar(
                  SnackBar(content: Text('Updated $name to $selectedRole.')),
                );
              }
            } catch (error) {
              if (mounted) {
                ScaffoldMessenger.of(this.context).showSnackBar(
                  SnackBar(
                    content: Text(ErrorMapper.message(error)),
                    backgroundColor: kAlertRed,
                  ),
                );
              }
            } finally {
              if (sheetContext.mounted) {
                setSheetState(() => busy = false);
              }
            }
          }

          Future<void> toggleBlacklist(bool nextValue) async {
            if (busy) return;
            setSheetState(() => busy = true);
            try {
              await ref.read(adminServiceProvider).setUserBlacklisted(
                targetUid: uid,
                isBlacklisted: nextValue,
                currentAdminUid: currentAdminUid,
              );
              if (sheetContext.mounted) {
                setSheetState(() {
                  isBlacklisted = nextValue;
                  busy = false;
                });
              }
              if (mounted) {
                ScaffoldMessenger.of(this.context).showSnackBar(
                  SnackBar(
                    content: Text(
                      nextValue
                          ? '$name has been blacklisted.'
                          : '$name has been unblacklisted.',
                    ),
                  ),
                );
              }
            } catch (error) {
              if (sheetContext.mounted) {
                setSheetState(() => busy = false);
              }
              if (mounted) {
                ScaffoldMessenger.of(this.context).showSnackBar(
                  SnackBar(
                    content: Text(ErrorMapper.message(error)),
                    backgroundColor: kAlertRed,
                  ),
                );
              }
            }
          }

          Future<void> removeAccount() async {
            if (busy) return;
            final confirmed = await showDialog<bool>(
              context: context,
              builder: (dialogContext) => AlertDialog(
                title: const Text('Remove account?'),
                content: Text(
                  'This deletes $name\'s TrailGear profile and notifications. On the free Spark plan, full login-email deletion requires Firebase Console → Authentication → Users (or an optional Cloud Function backend); otherwise signing in again creates a fresh renter profile. To block them from signing back in, use "Blacklist account" instead.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext, false),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: kAlertRed),
                    onPressed: () => Navigator.pop(dialogContext, true),
                    child: const Text('Remove'),
                  ),
                ],
              ),
            );
            if (confirmed != true) return;
            if (!sheetContext.mounted) return;
            setSheetState(() => busy = true);
            try {
              await ref.read(adminServiceProvider).removeUserAccount(
                targetUid: uid,
                currentAdminUid: currentAdminUid,
              );
              if (sheetContext.mounted) Navigator.pop(sheetContext);
              if (mounted) {
                ScaffoldMessenger.of(this.context).showSnackBar(
                  SnackBar(content: Text('Removed account for $name.')),
                );
              }
            } catch (error) {
              if (sheetContext.mounted) {
                setSheetState(() => busy = false);
              }
              if (mounted) {
                ScaffoldMessenger.of(this.context).showSnackBar(
                  SnackBar(
                    content: Text(ErrorMapper.message(error)),
                    backgroundColor: kAlertRed,
                  ),
                );
              }
            }
          }

          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                20 + MediaQuery.of(context).viewInsets.bottom,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: kStoneBorder,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        ProfileAvatar(
                          name: name,
                          photoUrl: photoUrl,
                          radius: 24,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 17,
                                    ),
                                  ),
                                  if (publicId.isNotEmpty)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: kLightGreen,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        '#$publicId',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: kPineGreen,
                                        ),
                                      ),
                                    ),
                                  if (isBlacklisted)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: kAlertRed,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: const Text(
                                        'Blacklisted',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: kPureWhite,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              if (username.isNotEmpty || email.isNotEmpty)
                                Text(
                                  [
                                    if (username.isNotEmpty) '@$username',
                                    if (email.isNotEmpty) email,
                                  ].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: kSlateMoss,
                                    fontSize: 12.5,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    DropdownButtonFormField<String>(
                      initialValue: selectedRole,
                      decoration: const InputDecoration(
                        labelText: 'Account role',
                      ),
                      items: const [
                        DropdownMenuItem(value: 'renter', child: Text('Renter')),
                        DropdownMenuItem(value: 'staff', child: Text('Staff')),
                        DropdownMenuItem(value: 'admin', child: Text('Admin')),
                      ],
                      onChanged: busy
                          ? null
                          : (value) {
                              if (value != null) {
                                setSheetState(() {
                                  selectedRole = value;
                                  if (value != 'staff') {
                                    selectedHubId = null;
                                  }
                                });
                              }
                            },
                    ),
                    if (selectedRole == 'staff') ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String?>(
                        initialValue: selectedHubId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Assigned hub (optional)',
                        ),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('No hub assigned'),
                          ),
                          ...hubs.map(
                            (h) => DropdownMenuItem<String?>(
                              value: h.id,
                              child: Text(h.name),
                            ),
                          ),
                        ],
                        onChanged: busy
                            ? null
                            : (value) =>
                                setSheetState(() => selectedHubId = value),
                      ),
                    ],
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: busy ? null : saveRole,
                      child: const Text('Save role'),
                    ),
                    const Divider(height: 28),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Blacklist account',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        isSelf
                            ? 'Your own admin account cannot be blacklisted'
                            : isBlacklisted
                            ? 'Suspended — cannot sign in or access TrailGear'
                            : 'Active — normal access allowed',
                      ),
                      activeThumbColor: kPureWhite,
                      activeTrackColor: kAlertRed,
                      value: isBlacklisted,
                      onChanged: (busy || isSelf) ? null : toggleBlacklist,
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: (busy || isSelf) ? null : removeAccount,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: kAlertRed,
                        side: BorderSide(
                          color: isSelf ? kStoneBorder : kAlertRed,
                        ),
                      ),
                      icon: const Icon(Icons.person_remove_outlined),
                      label: Text(
                        isSelf
                            ? 'Cannot remove own admin account'
                            : 'Remove Account',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  // Renders the hub map, hub status controls, and create/edit/delete hub actions.
  Widget _buildHubsTab() {
    final hubsAsync = ref.watch(hubsProvider);
    return hubsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Could not load hubs: ${ErrorMapper.message(error)}'),
        ),
      ),
      data: (hubs) {
        final query = _hubSearch.trim().toLowerCase();
        final filteredHubs = query.isEmpty
            ? hubs
            : hubs.where((hub) {
                final statusText =
                    '${hub.status.toLowerCase()} ${hub.statusLabel.toLowerCase()}${hub.isActive ? '' : ' paused'}';
                return hub.name.toLowerCase().contains(query) ||
                    hub.address.toLowerCase().contains(query) ||
                    statusText.contains(query);
              }).toList();

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
          children: [
            FilledButton.icon(
              onPressed: _createHub,
              icon: const Icon(Icons.add_location_alt_outlined),
              label: const Text('Add rental hub'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _hubSearchController,
              onChanged: (value) => setState(() => _hubSearch = value),
              decoration: InputDecoration(
                hintText: 'Search hubs by name, address, or status',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _hubSearch.isNotEmpty
                    ? IconButton(
                        tooltip: 'Clear search',
                        onPressed: () {
                          _hubSearchController.clear();
                          setState(() => _hubSearch = '');
                        },
                        icon: const Icon(Icons.close),
                      )
                    : null,
                filled: true,
                fillColor: kPureWhite,
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: kStoneBorder),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: kStoneBorder),
                ),
              ),
            ),
            const SizedBox(height: 14),
            if (hubs.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: Text('No hubs yet. Add your first Davao City hub.'),
                ),
              )
            else if (filteredHubs.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: Text(
                    'No hubs match your search.',
                    style: TextStyle(color: kSlateMoss),
                  ),
                ),
              )
            else
              for (final hub in filteredHubs)
                Card(
                  color: kPureWhite,
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                hub.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                              ),
                            ),
                            _hubStatusChip(hub),
                          ],
                        ),
                        const SizedBox(height: 4),
                        if (hub.address.isNotEmpty)
                          Text(
                            hub.address,
                            style: const TextStyle(color: kSlateMoss),
                          ),
                        Text(
                          'Hours: ${hub.operatingHours} · (${hub.latitude.toStringAsFixed(4)}, ${hub.longitude.toStringAsFixed(4)})',
                          style: const TextStyle(color: kSlateMoss, fontSize: 12),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: SizedBox(
                                height: 40,
                                child: FilledButton.icon(
                                  onPressed: () => _openHubDetailsSheet(hub),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: kPineGreen,
                                    foregroundColor: kPureWhite,
                                  ),
                                  icon: const Icon(
                                    Icons.visibility_outlined,
                                    size: 16,
                                  ),
                                  label: const Text('View Details'),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: SizedBox(
                                height: 40,
                                child: OutlinedButton.icon(
                                  onPressed: () => _editHub(hub),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: kPineGreen,
                                    side: const BorderSide(color: kPineGreen),
                                  ),
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 16,
                                  ),
                                  label: const Text('Edit Hub'),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
          ],
        );
      },
    );
  }

  Widget _hubStatusChip(Hub hub) {
    final (bgColor, fgColor) = switch (hub.status) {
      'active' => (const Color(0xFFE6F4EA), const Color(0xFF1B4332)),
      'renovation' => (const Color(0xFFFEF3C7), const Color(0xFFB45309)),
      _ => (const Color(0xFFFDECEA), const Color(0xFFB42318)),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: fgColor),
      ),
      child: Text(
        hub.statusLabel,
        style: TextStyle(
          color: fgColor,
          fontSize: 11,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Future<void> _openHubDetailsSheet(Hub hub) async {
    final allGears =
        ref.read(gearProvider).asData?.value ?? const <GearItem>[];
    final assignedGears = allGears.where((g) => g.hubId == hub.id).toList();
    final assignedGearCount = assignedGears.length;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kPureWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.78,
        minChildSize: 0.5,
        maxChildSize: 0.94,
        builder: (_, scrollController) => SafeArea(
          top: false,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: kStoneBorder,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            hub.name,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: kTrailCharcoal,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _hubStatusChip(hub),
                      ],
                    ),
                    const SizedBox(height: 14),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: HubMap(
                        hubs: [hub],
                        selectedHubId: hub.id,
                        onSelect: (_) {},
                      ),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: kChalkWhite,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: kStoneBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _hubDetailRow(
                            Icons.location_on_outlined,
                            'Address',
                            hub.address.isEmpty
                                ? 'No address recorded'
                                : hub.address,
                          ),
                          const SizedBox(height: 10),
                          _hubDetailRow(
                            Icons.schedule_outlined,
                            'Operating Hours',
                            hub.operatingHours,
                          ),
                          const SizedBox(height: 10),
                          _hubDetailRow(
                            Icons.my_location_outlined,
                            'Coordinates',
                            '${hub.latitude.toStringAsFixed(5)}, ${hub.longitude.toStringAsFixed(5)}',
                          ),
                          const SizedBox(height: 10),
                          _hubDetailRow(
                            Icons.inventory_2_outlined,
                            'Assigned Gear',
                            '$assignedGearCount ${assignedGearCount == 1 ? 'listing' : 'listings'}',
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (assignedGears.isNotEmpty) ...[
                      const Text(
                        'Assigned Gear',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: kTrailCharcoal,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ...assignedGears.take(8).map(
                        (gear) => Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: kChalkWhite,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: kStoneBorder),
                          ),
                          child: Row(
                            children: [
                              Icon(gear.icon, size: 18, color: kPineGreen),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  gear.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              Text(
                                '${gear.stockCount} ${gear.stockCount == 1 ? 'unit' : 'units'} · ${gear.condition}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: kSlateMoss,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    const Text(
                      'Quick Actions',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: kTrailCharcoal,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: () {
                            Navigator.pop(sheetContext);
                            _changeHubStatus(
                              hub,
                              hub.isActive ? 'closed' : 'active',
                            );
                          },
                          style: FilledButton.styleFrom(
                            backgroundColor: kPineGreen,
                            foregroundColor: kPureWhite,
                          ),
                          icon: Icon(
                            hub.isActive
                                ? Icons.pause_circle_outline
                                : Icons.check_circle_outline,
                            size: 18,
                          ),
                          label: Text(
                            hub.isActive ? 'Set Closed' : 'Set Active',
                          ),
                        ),
                        if (hub.status != 'renovation')
                          OutlinedButton.icon(
                            onPressed: () {
                              Navigator.pop(sheetContext);
                              _changeHubStatus(hub, 'renovation');
                            },
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFFB45309),
                              side: const BorderSide(color: Color(0xFFB45309)),
                            ),
                            icon: const Icon(
                              Icons.construction_outlined,
                              size: 18,
                            ),
                            label: const Text('Maintenance'),
                          ),
                        OutlinedButton.icon(
                          onPressed: () {
                            Navigator.pop(sheetContext);
                            _editHub(hub);
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: kPineGreen,
                            side: const BorderSide(color: kPineGreen),
                          ),
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: const Text('Edit'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () {
                            Navigator.pop(sheetContext);
                            _deleteHub(hub);
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFB42318),
                            side: const BorderSide(color: Color(0xFFB42318)),
                          ),
                          icon: const Icon(Icons.delete_outline, size: 18),
                          label: const Text('Delete'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _hubDetailRow(IconData icon, String label, String value) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(icon, size: 18, color: kPineGreen),
      const SizedBox(width: 10),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 11.5, color: kSlateMoss),
            ),
            const SizedBox(height: 1),
            Text(
              value,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: kTrailCharcoal,
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Future<void> _createHub() async {
    final created = await showDialog<Hub>(
      context: context,
      builder: (_) => const HubEditorDialog(),
    );
    if (created == null || !mounted) return;
    try {
      await ref.read(hubServiceProvider).createHub(created);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Hub "${created.name}" created.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not create hub: ${ErrorMapper.message(error)}'),
            backgroundColor: kAlertRed,
          ),
        );
      }
    }
  }

  Future<void> _editHub(Hub previous) async {
    final updated = await showDialog<Hub>(
      context: context,
      builder: (_) => HubEditorDialog(hub: previous),
    );
    if (updated == null || !mounted) return;
    await _applyHubUpdate(updated, previous: previous);
  }

  Future<void> _changeHubStatus(Hub previous, String newStatus) async {
    if (previous.status == newStatus) return;
    await _applyHubUpdate(
      previous.copyWith(status: newStatus),
      previous: previous,
    );
  }

  Future<void> _applyHubUpdate(Hub updated, {required Hub previous}) async {
    final hubService = ref.read(hubServiceProvider);
    try {
      final becomingInactive =
          previous.isActive && !updated.isActive;
      if (becomingInactive) {
        final openCount = await hubService.countOpenBookingsForHub(previous.id);
        if (openCount > 0 && mounted) {
          final proceed = await showDialog<bool>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: const Text('Open bookings at this hub'),
              content: Text(
                'There are $openCount pending, paid, or active booking(s) at ${previous.name}. '
                'Setting this hub to ${updated.statusLabel} will automatically pause active gear here. Continue?',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: const Text('Continue'),
                ),
              ],
            ),
          );
          if (proceed != true) return;
        }
      }

      await hubService.updateHub(updated, previous: previous);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Hub "${updated.name}" updated.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not update hub: ${ErrorMapper.message(error)}'),
            backgroundColor: kAlertRed,
          ),
        );
      }
    }
  }

  Future<void> _deleteHub(Hub hub) async {
    final hubService = ref.read(hubServiceProvider);
    try {
      final inProgress = await hubService.countInProgressBookingsForHub(hub.id);
      if (!mounted) return;
      if (inProgress > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Cannot delete ${hub.name}: $inProgress paid or active rental(s) are in progress.',
            ),
            backgroundColor: kAlertRed,
          ),
        );
        return;
      }

      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('Delete ${hub.name}?'),
          content: const Text(
            'This will delete the hub, clear hub assignments on linked vendors, '
            'and mark its gear as retired and unrentable while keeping past receipts and booking history intact.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: kAlertRed),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Delete hub'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;

      await hubService.deleteHub(hub.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Hub "${hub.name}" deleted.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not delete hub: ${ErrorMapper.message(error)}'),
            backgroundColor: kAlertRed,
          ),
        );
      }
    }
  }

  // Displays the four clickable fleet status cards that open a drilldown list.
  Widget _buildLiveFleetBreakdown({
    required List<GearItem> gears,
    required List<Booking> bookings,
    required FleetMetrics metrics,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Live fleet counts',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            VendorMetricCard(
              label: 'Ready to Rent',
              value: '${metrics.readyToRent}',
              onTap: () => showFleetStatusDrilldownSheet(
                context,
                title: 'Ready to Rent',
                gears: gears,
                bookings: bookings,
                filter: FleetStatusFilter.readyToRent,
              ),
            ),
            const SizedBox(width: 8),
            VendorMetricCard(
              label: 'For Pickup',
              value: '${metrics.forPickup}',
              onTap: () => showFleetStatusDrilldownSheet(
                context,
                title: 'For Pickup',
                gears: gears,
                bookings: bookings,
                filter: FleetStatusFilter.forPickup,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            VendorMetricCard(
              label: 'In Use',
              value: '${metrics.inUse}',
              onTap: () => showFleetStatusDrilldownSheet(
                context,
                title: 'In Use',
                gears: gears,
                bookings: bookings,
                filter: FleetStatusFilter.inUse,
              ),
            ),
            const SizedBox(width: 8),
            VendorMetricCard(
              label: 'Inactive / In Repair',
              value: '${metrics.inactiveOrInRepair}',
              onTap: () => showFleetStatusDrilldownSheet(
                context,
                title: 'Inactive / In Repair',
                gears: gears,
                bookings: bookings,
                filter: FleetStatusFilter.inactiveOrInRepair,
              ),
            ),
          ],
        ),
      ],
    );
  }

  // Summarizes gross sales, average order value, and order breakdown for the selected scope.
  Widget _buildAdminSalesOverviewCard({
    required SalesSummary periodSales,
    required double utilizationPct,
  }) {
    final totalStatusCount =
        periodSales.activeOrders +
        periodSales.paidForPickupOrders +
        periodSales.completedOrders +
        periodSales.cancelledOrders +
        periodSales.expiredOrders +
        periodSales.failedOrders;
    final totalRevenue =
        periodSales.baseRentalSales + periodSales.addOnSales;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kPureWhite,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kStoneBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.analytics_outlined, size: 18, color: kPineGreen),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Rental Status & Analytics',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: kTrailCharcoal,
                  ),
                ),
              ),
              Text(
                formatPhp(periodSales.totalGrossSales),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: kPineGreen,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Divider(height: 1, color: kStoneBorder),
          const SizedBox(height: 10),
          const Text(
            'Order Status Distribution',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.bold,
              color: kTrailCharcoal,
            ),
          ),
          const SizedBox(height: 6),
          _proportionalBar(
            total: totalStatusCount,
            segments: [
              (periodSales.activeOrders.toDouble(), kPineGreen),
              (periodSales.paidForPickupOrders.toDouble(), const Color(0xFF40916C)),
              (periodSales.completedOrders.toDouble(), const Color(0xFF74C69D)),
              (periodSales.cancelledOrders.toDouble(), kWarningAmber),
              (periodSales.expiredOrders.toDouble(), const Color(0xFF94A3B8)),
              (periodSales.failedOrders.toDouble(), kAlertRed),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Revenue vs. Add-Ons',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.bold,
              color: kTrailCharcoal,
            ),
          ),
          const SizedBox(height: 6),
          _proportionalBar(
            total: totalRevenue <= 0 ? 0 : 1,
            segments: totalRevenue <= 0
                ? const []
                : [
                    (periodSales.baseRentalSales / totalRevenue, kPineGreen),
                    (periodSales.addOnSales / totalRevenue, const Color(0xFF52B788)),
                  ],
          ),
          const SizedBox(height: 12),
          _adminSummaryRow(
            'Base Rental Revenue',
            formatPhp(periodSales.baseRentalSales),
          ),
          _adminSummaryRow(
            'Add-On Revenue',
            formatPhp(periodSales.addOnSales),
          ),
          _adminSummaryRow('Total Orders', '${periodSales.totalOrders}'),
          _adminSummaryRow(
            'Active Rentals (In Use)',
            '${periodSales.activeOrders}',
          ),
          _adminSummaryRow(
            'For Pickup (Paid)',
            '${periodSales.paidForPickupOrders}',
          ),
          _adminSummaryRow(
            'Completed Rentals',
            '${periodSales.completedOrders}',
          ),
          _adminSummaryRow(
            'Cancelled Orders',
            '${periodSales.cancelledOrders}',
          ),
          _adminSummaryRow(
            'Expired Orders',
            '${periodSales.expiredOrders}',
          ),
          _adminSummaryRow(
            'Failed Orders',
            '${periodSales.failedOrders}',
          ),
          _adminSummaryRow(
            'Fleet Utilization',
            '${utilizationPct.toStringAsFixed(1)}%',
            isLast: true,
          ),
        ],
      ),
    );
  }

  Widget _proportionalBar({
    required num total,
    required List<(double value, Color color)> segments,
  }) {
    final activeSegments = segments.where((s) => s.$1 > 0).toList();
    if (total <= 0 || activeSegments.isEmpty) {
      return Container(
        height: 10,
        decoration: BoxDecoration(
          color: kLightGreen,
          borderRadius: BorderRadius.circular(6),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        height: 10,
        child: Row(
          children: activeSegments
              .map(
                (s) => Expanded(
                  flex: (s.$1 * 1000).round().clamp(1, 100000),
                  child: Container(color: s.$2),
                ),
              )
              .toList(),
        ),
      ),
    );
  }

  Widget _adminSummaryRow(String label, String value, {bool isLast = false}) =>
      Padding(
        padding: EdgeInsets.only(bottom: isLast ? 0 : 6),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 13, color: kSlateMoss),
            ),
            Text(
              value,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: kTrailCharcoal,
              ),
            ),
          ],
        ),
      );

  Widget _usageList(
    dynamic value, {
    required String empty,
    required List<GearItem> gears,
    required List<Booking> bookings,
  }) {
    final entries = value is List ? value : const [];
    if (entries.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Text(empty, style: const TextStyle(color: kSlateMoss)),
      );
    }
    final gearById = {for (final g in gears) g.id: g};
    return Column(
      children: entries.map((entry) {
        final item = Map<String, dynamic>.from(entry as Map);
        final gearId = (item['gearId'] as String? ?? '').trim();
        final rawName = (item['name'] as String? ?? '').trim();
        final title = rawName.isEmpty ? 'Unnamed Gear' : rawName;
        final completedCount = (item['completedRentals'] as num?)?.toInt() ?? 0;

        return Card(
          color: kPureWhite,
          margin: const EdgeInsets.only(top: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: kStoneBorder),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _openGearPerformanceSheet(
              gearId: gearId,
              fallbackName: title,
              completedRentals: completedCount,
              gear: gearById[gearId],
              allBookings: bookings,
            ),
            child: ListTile(
              title: Text(
                title,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$completedCount rentals',
                    style: const TextStyle(color: kSlateMoss),
                  ),
                  const SizedBox(width: 4),
                  const Icon(Icons.chevron_right, color: kPineGreen, size: 20),
                ],
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Future<void> _openGearPerformanceSheet({
    required String gearId,
    required String fallbackName,
    required int completedRentals,
    required GearItem? gear,
    required List<Booking> allBookings,
  }) async {
    if (gear == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('This gear item is no longer available.'),
          ),
        );
      }
      return;
    }

    final gearBookings = allBookings
        .where((b) => b.gearId == gearId)
        .toList()
      ..sort((a, b) => bookingActivityDate(b).compareTo(bookingActivityDate(a)));

    var totalRevenue = 0.0;
    for (final b in gearBookings) {
      if (isRevenueBooking(b)) {
        totalRevenue += b.totalAmount;
      }
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kPureWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.85,
        minChildSize: 0.55,
        maxChildSize: 0.95,
        builder: (_, scrollController) => SafeArea(
          top: false,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: kStoneBorder,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                  children: [
                    GearThumbnail(
                      photoUrl: gear.photoUrl,
                      fallbackIcon: gear.icon,
                      isDetailView: true,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      gear.name.trim().isEmpty ? fallbackName : gear.name,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: kTrailCharcoal,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${gear.category} · ${gear.hubName} · ${gear.condition} · ${gear.stockCount} ${gear.stockCount == 1 ? 'unit' : 'units'}',
                      style: const TextStyle(fontSize: 13, color: kSlateMoss),
                    ),
                    if (gear.specifications.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Specs: ${gear.specifications.trim()}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: kSlateMoss,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(sheetContext);
                          if (mounted) {
                            showGearDetailsSheet(
                              context,
                              gear,
                              isManageView: true,
                            );
                          }
                        },
                        icon: const Icon(Icons.tune_outlined, size: 18),
                        label: const Text('Manage Gear'),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: _perfStatCard(
                            'Total Rentals',
                            '${gearBookings.isEmpty ? completedRentals : gearBookings.length}',
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _perfStatCard(
                            'Total Revenue',
                            formatPhp(totalRevenue),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    CustomerReviewsCard(
                      gearId: gear.id,
                      gearName: gear.name,
                      averageRating: gear.averageRating,
                      reviewCount: gear.reviewCount,
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Recent Rental History',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: kTrailCharcoal,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (gearBookings.isEmpty)
                      const Text(
                        'No rental history recorded for this item yet.',
                        style: TextStyle(color: kSlateMoss, fontSize: 13),
                      )
                    else
                      ...gearBookings.take(10).map(
                        (b) => Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: kChalkWhite,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: kStoneBorder),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      b.renterName,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13.5,
                                        color: kTrailCharcoal,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    formatPhp(b.totalAmount),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13.5,
                                      color: kPineGreen,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${formatReadableDate(bookingActivityDate(b))} · ${b.rentalUnits} ${b.billingUnit == 'daily' ? 'day(s)' : 'hr(s)'}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: kSlateMoss,
                                ),
                              ),
                              const SizedBox(height: 6),
                              StatusBadge(status: b.status),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _perfStatCard(String label, String value) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: kLightGreen,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: kStoneBorder),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 11.5, color: kSlateMoss),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.bold,
            color: kPineGreen,
          ),
        ),
      ],
    ),
  );

  Widget _condition(String label, List<GearItem> matchingGears) => ActionChip(
    label: Text('$label: ${matchingGears.length}'),
    backgroundColor: kLightGreen,
    side: BorderSide(color: kPineGreen.withValues(alpha: 0.25)),
    avatar: const Icon(Icons.chevron_right, size: 16, color: kPineGreen),
    onPressed: () => showConditionDrilldownSheet(
      context,
      title: '$label Gear',
      gears: matchingGears,
    ),
  );
}
