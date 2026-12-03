import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/hub.dart';
import '../providers/admin_service_provider.dart';
import '../providers/auth_service_provider.dart';
import '../providers/gear_provider.dart';
import '../providers/hub_service_provider.dart';
import '../providers/hubs_provider.dart';
import '../providers/vendor_bookings_provider.dart';
import '../theme/app_colors.dart';
import '../utils/error_mapper.dart';
import '../utils/fleet_metrics.dart';
import '../widgets/dialogs/hub_editor_dialog.dart';
import '../widgets/profile_avatar.dart';
import '../widgets/topo_header.dart';
import '../widgets/vendor_metric_card.dart';

class AdminDashboardScreen extends ConsumerStatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  ConsumerState<AdminDashboardScreen> createState() =>
      _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends ConsumerState<AdminDashboardScreen> {
  int _periodDays = 30;
  late Future<Map<String, dynamic>> _dashboard;
  String _userSearch = '';
  String _roleFilter = 'all';

  @override
  void initState() {
    super.initState();
    _dashboard = ref.read(adminServiceProvider).getDashboard(_periodDays);
  }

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

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Admin'),
          actions: [
            IconButton(
              tooltip: 'Manage gear',
              onPressed: () => context.push('/vendor/manage'),
              icon: const Icon(Icons.inventory_2_outlined),
            ),
            TextButton.icon(
              onPressed: () => context.go('/vendor'),
              style: TextButton.styleFrom(
                foregroundColor: kPureWhite,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: const Icon(Icons.storefront_outlined, size: 18),
              label: const Text('Vendor', style: TextStyle(fontSize: 12)),
            ),
            TextButton.icon(
              onPressed: () => context.go('/renter'),
              style: TextButton.styleFrom(
                foregroundColor: kPureWhite,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: const Icon(Icons.explore_outlined, size: 18),
              label: const Text('Renter', style: TextStyle(fontSize: 12)),
            ),
            IconButton(
              tooltip: 'Profile',
              onPressed: () => context.push('/profile'),
              icon: const Icon(Icons.person_outline),
            ),
            IconButton(
              tooltip: 'Sign out',
              onPressed: _signOut,
              icon: const Icon(Icons.logout),
            ),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: kPureWhite,
            unselectedLabelColor: Color(0xCCFFFFFF),
            indicatorColor: kSafetyOrange,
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
        final data = snapshot.data!;
        final conditions = Map<String, dynamic>.from(
          data['conditions'] as Map? ?? const {},
        );
        return RefreshIndicator(
          onRefresh: () async {
            _selectPeriod(_periodDays);
            await _dashboard;
          },
          child: ListView(
            children: [
              const TopoHeader(
                title: 'TrailGear overview',
                subtitle: 'Super-Admin control center',
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<int>(
                      initialValue: _periodDays,
                      decoration: const InputDecoration(
                        labelText: 'Rental reporting period',
                      ),
                      items: const [
                        DropdownMenuItem(value: 7, child: Text('Last 7 days')),
                        DropdownMenuItem(value: 30, child: Text('Last 30 days')),
                        DropdownMenuItem(value: 90, child: Text('Last 90 days')),
                        DropdownMenuItem(
                          value: 365,
                          child: Text('Last 12 months'),
                        ),
                      ],
                      onChanged: (value) {
                        if (value != null) _selectPeriod(value);
                      },
                    ),
                    const SizedBox(height: 12),
                    _buildLiveFleetBreakdown(),
                    const SizedBox(height: 12),
                    _metric(
                      'Completed rentals',
                      '${data['completedRentals'] ?? 0}',
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Most used gear',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                    ),
                    _usageList(
                      data['mostUsed'],
                      empty: 'No completed rentals in this period.',
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Least used gear',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                    ),
                    _usageList(
                      data['leastUsed'],
                      empty: 'No additional items to compare',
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
                        _condition('Good', conditions['good']),
                        _condition('Fair / Worn', conditions['fairWorn']),
                        _condition('Damaged', conditions['damaged']),
                        _condition('Under repair', conditions['underRepair']),
                        _condition('Retired', conditions['retired']),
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

  Widget _buildUsersTab() {
    final hubs = ref.watch(hubsProvider).asData?.value ?? const <Hub>[];
    final hubNames = {for (final h in hubs) h.id: h.name};
    final usersStream = ref.read(adminServiceProvider).watchUsers();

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
            stream: usersStream,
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
              ref.read(adminServiceProvider).backfillMissingPublicIds(allUsers);
              final roleCounts = <String, int>{
                'all': allUsers.length,
                'admin': 0,
                'vendor': 0,
                'staff': 0,
                'renter': 0,
              };
              for (final u in allUsers) {
                final r = (u['role'] as String? ?? 'renter').toLowerCase();
                if (roleCounts.containsKey(r)) {
                  roleCounts[r] = roleCounts[r]! + 1;
                }
              }
              final query = _userSearch.replaceFirst(RegExp(r'^[#@]+'), '');
              final filtered = allUsers.where((u) {
                final role = (u['role'] as String? ?? 'renter').toLowerCase();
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
                ('vendor', 'Vendors'),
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
                  final role = user['role'] as String? ?? 'renter';
                  final isBlacklisted =
                      user['isBlacklisted'] == true ||
                      user['status'] == 'blacklisted';
                  final assignedHubId = user['assignedHubId'] as String?;
                  final assignedHubName = assignedHubId != null
                      ? hubNames[assignedHubId] ?? assignedHubId
                      : null;
                  final photoUrl = user['selfieUrl'] as String?;

                  return Card(
                    color: kPureWhite,
                    margin: const EdgeInsets.only(bottom: 10),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Row(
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
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15,
                                        ),
                                      ),
                                    ),
                                    if (publicId.isNotEmpty) ...[
                                      const SizedBox(width: 6),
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
                                    ],
                                    if (isBlacklisted) ...[
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: kAlertRed.withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                        child: const Text(
                                          'Blacklisted',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: kAlertRed,
                                          ),
                                        ),
                                      ),
                                    ],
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
                                    if ((role == 'vendor' || role == 'staff') &&
                                        assignedHubName != null)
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

    var selectedRole = user['role'] as String? ?? 'renter';
    if (!const {'renter', 'staff', 'vendor', 'admin'}.contains(selectedRole)) {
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
              await ref.read(adminServiceProvider).updateUserRole(
                targetUid: uid,
                role: selectedRole,
                currentAdminUid: currentAdminUid,
                assignedHubId: selectedHubId,
              );
              if (sheetContext.mounted) Navigator.pop(sheetContext);
              if (mounted) {
                ScaffoldMessenger.of(this.context).showSnackBar(
                  SnackBar(content: Text('Updated $name to $selectedRole.')),
                );
              }
            } catch (error) {
              setSheetState(() => busy = false);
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

          Future<void> toggleBlacklist(bool nextValue) async {
            if (busy) return;
            setSheetState(() => busy = true);
            try {
              await ref.read(adminServiceProvider).setUserBlacklisted(
                targetUid: uid,
                isBlacklisted: nextValue,
                currentAdminUid: currentAdminUid,
              );
              setSheetState(() {
                isBlacklisted = nextValue;
                busy = false;
              });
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
              setSheetState(() => busy = false);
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
                  'This will delete $name\'s profile from TrailGear and block their access. This cannot be undone.',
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
              setSheetState(() => busy = false);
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
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 17,
                                      ),
                                    ),
                                  ),
                                  if (publicId.isNotEmpty) ...[
                                    const SizedBox(width: 6),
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
                                  ],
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
                        DropdownMenuItem(value: 'vendor', child: Text('Vendor')),
                        DropdownMenuItem(value: 'admin', child: Text('Admin')),
                      ],
                      onChanged: busy
                          ? null
                          : (value) {
                              if (value != null) {
                                setSheetState(() {
                                  selectedRole = value;
                                  if (value != 'vendor' && value != 'staff') {
                                    selectedHubId = null;
                                  }
                                });
                              }
                            },
                    ),
                    if (selectedRole == 'vendor' || selectedRole == 'staff') ...[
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
                        isBlacklisted
                            ? 'Suspended — cannot sign in or access TrailGear'
                            : 'Active — normal access allowed',
                      ),
                      activeThumbColor: kAlertRed,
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
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
          children: [
            FilledButton.icon(
              onPressed: _createHub,
              icon: const Icon(Icons.add_location_alt_outlined),
              label: const Text('Add rental hub'),
            ),
            const SizedBox(height: 14),
            if (hubs.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: Text('No hubs yet. Add your first Davao City hub.'),
                ),
              )
            else
              for (final hub in hubs)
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
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () => _editHub(hub),
                              icon: const Icon(Icons.edit_outlined, size: 16),
                              label: const Text('Edit'),
                            ),
                            PopupMenuButton<String>(
                              onSelected: (status) =>
                                  _changeHubStatus(hub, status),
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: 'active',
                                  child: Text('Set Active'),
                                ),
                                PopupMenuItem(
                                  value: 'renovation',
                                  child: Text('Set Under Renovation'),
                                ),
                                PopupMenuItem(
                                  value: 'closed',
                                  child: Text('Set Closed'),
                                ),
                              ],
                              child: OutlinedButton.icon(
                                onPressed: null,
                                icon: const Icon(Icons.sync_alt, size: 16),
                                label: const Text('Status'),
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () => _deleteHub(hub),
                              style: TextButton.styleFrom(
                                foregroundColor: kAlertRed,
                              ),
                              icon: const Icon(Icons.delete_outline, size: 16),
                              label: const Text('Delete'),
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
    final color = switch (hub.status) {
      'active' => kSuccessGreen,
      'renovation' => kSafetyOrange,
      _ => kAlertRed,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color),
      ),
      child: Text(
        hub.statusLabel,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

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

  Widget _buildLiveFleetBreakdown() {
    final gears = ref.watch(gearProvider).asData?.value ?? const [];
    final bookings =
        ref.watch(vendorBookingsProvider).asData?.value ?? const [];
    final metrics = FleetMetrics.compute(gears: gears, bookings: bookings);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Live fleet & rental status',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            VendorMetricCard(
              label: 'Ready to Rent',
              value: '${metrics.readyToRent}',
            ),
            const SizedBox(width: 8),
            VendorMetricCard(
              label: 'For Pickup',
              value: '${metrics.forPickup}',
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            VendorMetricCard(
              label: 'In Use',
              value: '${metrics.inUse}',
            ),
            const SizedBox(width: 8),
            VendorMetricCard(
              label: 'Inactive / In Repair',
              value: '${metrics.inactiveOrInRepair}',
            ),
          ],
        ),
      ],
    );
  }

  Widget _metric(String label, String value) => Card(
    color: kPureWhite,
    child: ListTile(
      title: Text(label),
      trailing: Text(
        value,
        style: const TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.bold,
          color: kPineGreen,
        ),
      ),
    ),
  );

  Widget _usageList(dynamic value, {required String empty}) {
    final entries = value is List ? value : const [];
    if (entries.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Text(empty, style: const TextStyle(color: kSlateMoss)),
      );
    }
    return Column(
      children: entries.map((entry) {
        final item = Map<String, dynamic>.from(entry as Map);
        final rawName = (item['name'] as String? ?? '').trim();
        final title = rawName.isEmpty ? 'Unnamed Gear' : rawName;
        return Card(
          color: kPureWhite,
          margin: const EdgeInsets.only(top: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: kStoneBorder),
          ),
          child: ListTile(
            title: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            trailing: Text(
              '${item['completedRentals'] ?? 0} rentals',
              style: const TextStyle(color: kSlateMoss),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _condition(String label, dynamic count) =>
      Chip(label: Text('$label: ${count ?? 0}'), backgroundColor: kLightGreen);
}
