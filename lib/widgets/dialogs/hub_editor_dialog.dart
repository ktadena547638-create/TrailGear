import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../config/env.dart';
import '../../models/hub.dart';
import '../../theme/app_colors.dart';
import '../offline_hub_map.dart';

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

  @override
  void initState() {
    super.initState();
    final hub = widget.hub;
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
    _name.dispose();
    _address.dispose();
    _operatingHours.dispose();
    _latController.dispose();
    _lngController.dispose();
    super.dispose();
  }

  void _setPin(LatLng point) {
    setState(() {
      _pin = point;
      _latController.text = point.latitude.toStringAsFixed(6);
      _lngController.text = point.longitude.toStringAsFixed(6);
    });
  }

  void _syncPinFromText() {
    final lat = double.tryParse(_latController.text.trim());
    final lng = double.tryParse(_lngController.text.trim());
    if (lat != null && lng != null) {
      setState(() => _pin = LatLng(lat, lng));
    }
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
                decoration: const InputDecoration(labelText: 'Address'),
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
