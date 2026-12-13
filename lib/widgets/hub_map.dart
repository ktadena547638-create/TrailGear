// Interactive OpenStreetMap view of TrailGear hubs, falling back to an offline map in local mode.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../config/env.dart';
import '../models/hub.dart';
import '../theme/app_colors.dart';
import 'offline_hub_map.dart';

// Displays hub pins on a map and reports taps back to the parent filter.
class HubMap extends StatelessWidget {
  const HubMap({
    required this.hubs,
    required this.selectedHubId,
    required this.onSelect,
    super.key,
  });

  final List<Hub> hubs;
  final String selectedHubId;
  final ValueChanged<Hub> onSelect;

  @override
  Widget build(BuildContext context) {
    if (Env.isLocalMode) {
      return OfflineHubMap(
        hubs: hubs,
        selectedHubId: selectedHubId,
        onSelect: onSelect,
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        height: 180,
        child: FlutterMap(
          options: const MapOptions(
            initialCenter: LatLng(7.0731, 125.6128),
            initialZoom: 10.5,
            minZoom: 8,
            maxZoom: 18,
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'ph.trailgear.app',
              maxNativeZoom: 19,
            ),
            MarkerLayer(
              markers: hubs.map((hub) {
                final selected = hub.id == selectedHubId;
                return Marker(
                  point: LatLng(hub.latitude, hub.longitude),
                  width: 130,
                  height: 62,
                  child: GestureDetector(
                    onTap: () => onSelect(hub),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.location_on,
                          color: !hub.isActive
                              ? kAlertRed
                              : selected
                              ? kSafetyOrange
                              : kPineGreen,
                          size: selected ? 34 : 28,
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: kPureWhite,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            hub.isActive
                                ? hub.name
                                : '${hub.name} (${hub.statusLabel})',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 9,
                              color: hub.isActive ? kTrailCharcoal : kAlertRed,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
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
    );
  }
}
