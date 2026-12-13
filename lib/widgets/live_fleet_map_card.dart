// Admin map card showing rental hubs and exact renter GPS locations with filter toggles.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';

import '../config/env.dart';
import '../models/booking.dart';
import '../models/hub.dart';
import '../providers/notification_service_provider.dart';
import '../theme/app_colors.dart';
import 'offline_hub_map.dart';
import 'order_receipt_modal.dart';

enum LiveFleetMapFilter { both, hubsOnly, rentedOnly }

/// Interactive Live Fleet GPS & Hub Map card for the Admin Overview.
class LiveFleetMapCard extends ConsumerStatefulWidget {
  const LiveFleetMapCard({
    required this.hubs,
    required this.activeRentals,
    super.key,
  });

  final List<Hub> hubs;
  final List<Booking> activeRentals;

  @override
  ConsumerState<LiveFleetMapCard> createState() => _LiveFleetMapCardState();
}

class _LiveFleetMapCardState extends ConsumerState<LiveFleetMapCard> {
  LiveFleetMapFilter _filter = LiveFleetMapFilter.both;
  final Set<String> _alertedMissingGpsIds = {};

  bool _hasFreshGps(Booking rental) {
    if (rental.renterLat == null || rental.renterLng == null) return false;
    final updatedAt = rental.renterLocationUpdatedAt;
    if (updatedAt == null) return true;
    return DateTime.now().difference(updatedAt) <= const Duration(minutes: 5);
  }

  void _notifyUnlocatableRenters(List<Booking> unlocatable) {
    if (unlocatable.isEmpty) return;
    final notifier = ref.read(notificationServiceProvider);
    for (final booking in unlocatable) {
      if (_alertedMissingGpsIds.contains(booking.id)) continue;
      _alertedMissingGpsIds.add(booking.id);
      final shortId = booking.id.length > 6
          ? booking.id.substring(0, 6).toUpperCase()
          : booking.id.toUpperCase();
      notifier.logSystemNotification(
        title: 'Missing renter GPS',
        message:
            "Can't find renter: ${booking.renterName} for ${booking.gearName} (#$shortId)",
        type: 'missing_gps',
        targetRole: 'admin_staff',
        hubId: booking.hubId,
        relatedId: booking.id,
        dedupeKey: 'missing_gps_${booking.id}',
      );
    }
  }

  void _showHubInfo(Hub hub) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: kPureWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.location_on, color: kPineGreen),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      hub.name,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: kTrailCharcoal,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (hub.address.isNotEmpty)
                Text(hub.address, style: const TextStyle(color: kSlateMoss)),
              const SizedBox(height: 4),
              Text(
                'Status: ${hub.statusLabel} · Hours: ${hub.operatingHours}',
                style: const TextStyle(fontSize: 12.5, color: kSlateMoss),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: FilledButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('Close'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showRenterGroupInfo(List<Booking> rentals) {
    final primary = rentals.first;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: kPureWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.gps_fixed, color: kPineGreen),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      rentals.length == 1
                          ? primary.gearName
                          : '${primary.renterName} (${rentals.length} active items)',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: kTrailCharcoal,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Renter: ${primary.renterName}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                'Phone GPS: (${primary.renterLat!.toStringAsFixed(5)}, ${primary.renterLng!.toStringAsFixed(5)})',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: kPineGreen,
                ),
              ),
              const Divider(height: 20),
              for (final rental in rentals)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    rental.gearName,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '${rental.hubName} · Due ${DateFormat('MMM d, h:mm a').format(rental.endAt)}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: TextButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      showOrderReceiptModal(context, rental);
                    },
                    child: const Text('Receipt'),
                  ),
                ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: FilledButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('Close'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final showHubs = _filter != LiveFleetMapFilter.rentedOnly;
    final showRentals = _filter != LiveFleetMapFilter.hubsOnly;
    final locatable = <Booking>[];
    final unlocatable = <Booking>[];
    for (final rental in widget.activeRentals) {
      if (_hasFreshGps(rental)) {
        locatable.add(rental);
      } else {
        unlocatable.add(rental);
      }
    }
    if (unlocatable.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _notifyUnlocatableRenters(unlocatable);
      });
    }

    // Group active rentals by renterUid so multiple items share one exact GPS pin.
    final groupedByRenter = <String, List<Booking>>{};
    for (final rental in locatable) {
      final key = rental.renterUid.isNotEmpty ? rental.renterUid : rental.id;
      groupedByRenter.putIfAbsent(key, () => []).add(rental);
    }

    final center = widget.hubs.isNotEmpty
        ? LatLng(widget.hubs.first.latitude, widget.hubs.first.longitude)
        : const LatLng(7.0731, 125.6128);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kPureWhite,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kStoneBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.map_outlined, size: 18, color: kPineGreen),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Live Fleet Map',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: kTrailCharcoal,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: kLightGreen,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${widget.activeRentals.length} in use',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    color: kPineGreen,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (Env.isLocalMode)
            OfflineHubMap(
              hubs: showHubs ? widget.hubs : const [],
              selectedHubId: '',
              onSelect: _showHubInfo,
            )
          else
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                height: 210,
                child: FlutterMap(
                  options: MapOptions(
                    initialCenter: center,
                    initialZoom: 11,
                    minZoom: 8,
                    maxZoom: 18,
                  ),
                  children: [
                    TileLayer(
                      urlTemplate:
                          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'ph.trailgear.app',
                      maxNativeZoom: 19,
                    ),
                    MarkerLayer(
                      markers: [
                        if (showHubs)
                          ...widget.hubs.map(
                            (hub) => Marker(
                              point: LatLng(hub.latitude, hub.longitude),
                              width: 115,
                              height: 54,
                              child: GestureDetector(
                                onTap: () => _showHubInfo(hub),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.location_on,
                                      color: hub.isActive
                                          ? kPineGreen
                                          : kAlertRed,
                                      size: 30,
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: kPureWhite,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: kStoneBorder,
                                        ),
                                      ),
                                      child: Text(
                                        hub.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w600,
                                          color: kTrailCharcoal,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        if (showRentals)
                          ...groupedByRenter.values.map((group) {
                            final primary = group.first;
                            final point = LatLng(
                              primary.renterLat!,
                              primary.renterLng!,
                            );
                            final badgeLabel = group.length > 1
                                ? '${group.length} items · ${primary.renterName}'
                                : primary.gearName;
                            return Marker(
                              point: point,
                              width: 130,
                              height: 54,
                              child: GestureDetector(
                                onTap: () => _showRenterGroupInfo(group),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(5),
                                      decoration: BoxDecoration(
                                        color: kPineGreen,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: kPureWhite,
                                          width: 2,
                                        ),
                                      ),
                                      child: const Icon(
                                        Icons.gps_fixed,
                                        size: 14,
                                        color: kPureWhite,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: kLightGreen,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: kPineGreen),
                                      ),
                                      child: Text(
                                        badgeLabel,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 9,
                                          fontWeight: FontWeight.w700,
                                          color: kPineGreen,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }),
                      ],
                    ),
                    RichAttributionWidget(
                      popupBackgroundColor: kPureWhite,
                      attributions: const [
                        TextSourceAttribution('© OpenStreetMap'),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 10),
          Row(
            children: [
              _filterChip('Both', LiveFleetMapFilter.both),
              const SizedBox(width: 8),
              _filterChip('Hubs Only', LiveFleetMapFilter.hubsOnly),
              const SizedBox(width: 8),
              _filterChip('Rented', LiveFleetMapFilter.rentedOnly),
            ],
          ),
        ],
      ),
    );
  }

  Widget _filterChip(String label, LiveFleetMapFilter value) {
    final selected = _filter == value;
    return Expanded(
      child: SizedBox(
        height: 36,
        child: OutlinedButton(
          onPressed: () => setState(() => _filter = value),
          style: OutlinedButton.styleFrom(
            backgroundColor: selected ? kPineGreen : kPureWhite,
            foregroundColor: selected ? kPureWhite : kTrailCharcoal,
            side: BorderSide(color: selected ? kPineGreen : kStoneBorder),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }
}
