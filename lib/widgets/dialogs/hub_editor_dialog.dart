// Form dialog for creating or editing a rental hub with address search and map pin picking.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../../config/env.dart';
import '../../models/hub.dart';
import '../../theme/app_colors.dart';
import '../offline_hub_map.dart';

class _AddressSuggestion {
  const _AddressSuggestion({
    required this.displayName,
    required this.lat,
    required this.lon,
  });

  final String displayName;
  final double lat;
  final double lon;
}

// Lets admins set hub name, address, map coordinates, operating hours, and status.
class HubEditorDialog extends StatefulWidget {
  const HubEditorDialog({this.hub, super.key});

  final Hub? hub;

  @override
  State<HubEditorDialog> createState() => _HubEditorDialogState();
}

class _HubEditorDialogState extends State<HubEditorDialog> {
  static const _davaoCenter = LatLng(7.0731, 125.6128);

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _address;
  late final TextEditingController _operatingHours;
  late final TextEditingController _latController;
  late final TextEditingController _lngController;
  late String _status;
  late LatLng _pin;
  late final MapController _mapController;
  Timer? _searchDebounce;
  bool _searching = false;
  String? _searchError;
  List<_AddressSuggestion> _suggestions = const [];

  @override
  void initState() {
    super.initState();
    final hub = widget.hub;
    _mapController = MapController();
    _name = TextEditingController(text: hub?.name ?? '');
    _address = TextEditingController(text: hub?.address ?? '');
    _operatingHours = TextEditingController(
      text: hub?.operatingHours ?? Hub.defaultOperatingHours,
    );
    _pin = hub != null
        ? LatLng(hub.latitude, hub.longitude)
        : _davaoCenter;
    _latController = TextEditingController(
      text: _pin.latitude.toStringAsFixed(6),
    );
    _lngController = TextEditingController(
      text: _pin.longitude.toStringAsFixed(6),
    );
    _status = hub?.status ?? 'active';
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _mapController.dispose();
    _name.dispose();
    _address.dispose();
    _operatingHours.dispose();
    _latController.dispose();
    _lngController.dispose();
    super.dispose();
  }

  void _setPin(LatLng point, {bool moveMap = false, double zoom = 15.0}) {
    setState(() {
      _pin = point;
      _latController.text = point.latitude.toStringAsFixed(6);
      _lngController.text = point.longitude.toStringAsFixed(6);
    });
    if (moveMap && !Env.isLocalMode) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        try {
          _mapController.move(point, zoom);
        } catch (_) {}
      });
    }
  }

  void _syncPinFromText() {
    final lat = double.tryParse(_latController.text.trim());
    final lng = double.tryParse(_lngController.text.trim());
    if (lat != null && lng != null) {
      setState(() => _pin = LatLng(lat, lng));
      if (!Env.isLocalMode) {
        try {
          _mapController.move(_pin, 14.0);
        } catch (_) {}
      }
    }
  }

  void _onAddressChanged(String value) {
    _searchDebounce?.cancel();
    final query = value.trim();
    if (query.length < 3) {
      if (_suggestions.isNotEmpty || _searchError != null) {
        setState(() {
          _suggestions = const [];
          _searchError = null;
        });
      }
      return;
    }
    _searchDebounce = Timer(
      const Duration(milliseconds: 550),
      () => _searchAddress(query),
    );
  }

  Future<void> _searchAddress([String? overrideQuery]) async {
    final query = (overrideQuery ?? _address.text).trim();
    if (query.isEmpty) return;
    _searchDebounce?.cancel();
    setState(() {
      _searching = true;
      _searchError = null;
    });
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
        'q': query,
        'format': 'json',
        'limit': '5',
      });
      final response = await http
          .get(uri, headers: const {'User-Agent': 'TrailGearApp/1.0'})
          .timeout(const Duration(seconds: 8));
      if (!mounted) return;
      if (response.statusCode != 200) {
        setState(() {
          _searching = false;
          _searchError = 'Address lookup failed (${response.statusCode}).';
        });
        return;
      }
      final decoded = jsonDecode(response.body) as List<dynamic>;
      final results = <_AddressSuggestion>[];
      for (final item in decoded) {
        if (item is! Map) continue;
        final display = item['display_name'] as String? ?? '';
        final lat = double.tryParse('${item['lat']}');
        final lon = double.tryParse('${item['lon']}');
        if (display.isNotEmpty && lat != null && lon != null) {
          results.add(
            _AddressSuggestion(displayName: display, lat: lat, lon: lon),
          );
        }
      }
      setState(() {
        _searching = false;
        _suggestions = results;
        _searchError = results.isEmpty ? 'No matching addresses found.' : null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _searchError = 'Could not reach address search service.';
      });
    }
  }

  void _selectSuggestion(_AddressSuggestion suggestion) {
    _searchDebounce?.cancel();
    setState(() {
      _address.text = suggestion.displayName;
      _suggestions = const [];
      _searchError = null;
    });
    _setPin(LatLng(suggestion.lat, suggestion.lon), moveMap: true, zoom: 15.5);
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final lat = double.parse(_latController.text.trim());
    final lng = double.parse(_lngController.text.trim());
    Navigator.of(context).pop(
      Hub(
        id: widget.hub?.id ?? '',
        name: _name.text.trim(),
        address: _address.text.trim(),
        operatingHours: _operatingHours.text.trim().isEmpty
            ? Hub.defaultOperatingHours
            : _operatingHours.text.trim(),
        latitude: lat,
        longitude: lng,
        status: _status,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.hub == null ? 'Add rental hub' : 'Edit rental hub'),
      content: SizedBox(
        width: 460,
        child: Form(
          key: _formKey,
          child: ListView(
            shrinkWrap: true,
            children: [
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Hub name'),
                validator: (v) =>
                    v == null || v.trim().isEmpty ? 'Hub name is required' : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _address,
                onChanged: _onAddressChanged,
                onFieldSubmitted: (_) => _searchAddress(),
                decoration: InputDecoration(
                  labelText: 'Address',
                  hintText: 'Search address or landmark...',
                  suffixIcon: _searching
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : IconButton(
                          tooltip: 'Search address',
                          onPressed: _searchAddress,
                          icon: const Icon(Icons.search),
                        ),
                ),
              ),
              if (_searchError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    _searchError!,
                    style: const TextStyle(color: kSlateMoss, fontSize: 12),
                  ),
                ),
              if (_suggestions.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(top: 6),
                  constraints: const BoxConstraints(maxHeight: 160),
                  decoration: BoxDecoration(
                    color: kChalkWhite,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: kStoneBorder),
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _suggestions.length,
                    separatorBuilder: (_, _) =>
                        const Divider(height: 1, color: kStoneBorder),
                    itemBuilder: (context, index) {
                      final item = _suggestions[index];
                      return ListTile(
                        dense: true,
                        leading: const Icon(
                          Icons.location_on_outlined,
                          size: 18,
                          color: kPineGreen,
                        ),
                        title: Text(
                          item.displayName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12.5),
                        ),
                        onTap: () => _selectSuggestion(item),
                      );
                    },
                  ),
                ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _operatingHours,
                decoration: const InputDecoration(
                  labelText: 'Operating hours',
                  hintText: Hub.defaultOperatingHours,
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _status,
                decoration: const InputDecoration(labelText: 'Hub status'),
                items: const [
                  DropdownMenuItem(value: 'active', child: Text('Active')),
                  DropdownMenuItem(
                    value: 'renovation',
                    child: Text('Under Renovation'),
                  ),
                  DropdownMenuItem(value: 'closed', child: Text('Closed')),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _status = value);
                },
              ),
              const SizedBox(height: 14),
              const Text(
                'Tap the map to place the hub pin',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: kPineGreen,
                ),
              ),
              const SizedBox(height: 6),
              _buildMapPicker(),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _latController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      decoration: const InputDecoration(labelText: 'Latitude'),
                      onChanged: (_) => _syncPinFromText(),
                      validator: (v) => double.tryParse(v?.trim() ?? '') == null
                          ? 'Invalid lat'
                          : null,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _lngController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      decoration: const InputDecoration(labelText: 'Longitude'),
                      onChanged: (_) => _syncPinFromText(),
                      validator: (v) => double.tryParse(v?.trim() ?? '') == null
                          ? 'Invalid lng'
                          : null,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _save,
          child: Text(widget.hub == null ? 'Create hub' : 'Save changes'),
        ),
      ],
    );
  }

  Widget _buildMapPicker() {
    final previewHub = Hub(
      id: widget.hub?.id ?? 'pin-preview',
      name: _name.text.trim().isEmpty ? 'Hub pin' : _name.text.trim(),
      latitude: _pin.latitude,
      longitude: _pin.longitude,
      status: _status,
    );

    if (Env.isLocalMode) {
      return OfflineHubMap(
        hubs: [previewHub],
        selectedHubId: previewHub.id,
        onSelect: (_) {},
        onTapCoordinate: (lat, lng) => _setPin(LatLng(lat, lng)),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        height: 190,
        child: FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter: _pin,
            initialZoom: 12.0,
            minZoom: 8,
            maxZoom: 18,
            onTap: (_, point) => _setPin(point),
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'ph.trailgear.app',
              maxNativeZoom: 19,
            ),
            MarkerLayer(
              markers: [
                Marker(
                  point: _pin,
                  width: 44,
                  height: 44,
                  child: const Icon(
                    Icons.location_on,
                    color: kSafetyOrange,
                    size: 38,
                  ),
                ),
              ],
            ),
            RichAttributionWidget(
              attributions: const [
                TextSourceAttribution('© OpenStreetMap contributors'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
