// Form dialog for creating or editing a gear listing, rates, stock, condition, and add-ons.
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../models/gear_item.dart';
import '../../models/gear_add_on.dart';
import '../../providers/hubs_provider.dart';
import '../../providers/user_profile_provider.dart';
import '../../services/gear_photo_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/currency.dart';
import '../local_image_provider.dart';

// Opens a full editor for admins or a condition/pause-only editor for vendors and staff.
class GearEditorDialog extends ConsumerStatefulWidget {
  const GearEditorDialog({this.gear, super.key});

  final GearItem? gear;

  @override
  ConsumerState<GearEditorDialog> createState() => _GearEditorDialogState();
}

class _GearEditorDialogState extends ConsumerState<GearEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _sizeNote;
  late final TextEditingController _hourlyRate;
  late final TextEditingController _dailyRate;
  late final TextEditingController _stock;
  late final TextEditingController _safetyHourlyRate;
  late final TextEditingController _safetyDailyRate;
  String _category = '';
  String _bikeRiderFit = 'Adults';
  bool _bikePracticeTires = false;
  String _gearSize = 'Medium';
  bool _safetyGearEnabled = false;
  String _safetyAddonId = 'safety-gear-pack';
  String _condition = 'good';
  String _photoUrl = '';
  String _conditionNotes = '';
  bool _paused = false;
  bool _rentable = true;
  bool _underRepair = false;
  bool _photoSelectionCancelled = false;
  bool _photoBusy = false;
  String? _photoError;
  String? _hubId;
  String? _vendorUid;
  String _vendorName = '';

  static const _categories = [
    'Mountain Bikes',
    'Road Bikes',
    'Bikes',
    'Hiking Packs',
    'Backpacks',
    'Camping Tents',
    'Sleeping Bags',
    'Apparel',
    'Footwear',
    'Roller Skates',
    'Skateboards',
    'Climbing Gear',
    'Water Sports',
    'Accessories',
    'Lighting & Navigation',
    'Cooking & Tools',
    'Other',
  ];
  static bool _isBikeCategory(String category) =>
      category.toLowerCase().contains('bike');

  static bool _supportsSafetyGear(String category) {
    final c = category.toLowerCase();
    return c.contains('bike') || c.contains('skate');
  }

  static String _deriveCatalogSection(String category) {
    final c = category.toLowerCase();
    if (c.contains('tent') || c.contains('sleeping') || c.contains('cook')) {
      return 'Camp';
    }
    if (c.contains('water')) return 'Water';
    if (c.contains('climb')) return 'Climb';
    if (c.contains('bike') || c.contains('skate') || c.contains('pack')) {
      return 'Trail';
    }
    return 'All';
  }

  static bool _isSizedCategory(String category) {
    final c = category.toLowerCase();
    if (_isBikeCategory(c)) return false;
    return c.contains('pack') ||
        c.contains('bag') ||
        c.contains('tent') ||
        c.contains('apparel') ||
        c.contains('cloth') ||
        c.contains('jacket') ||
        c.contains('footwear') ||
        c.contains('shoe') ||
        c.contains('skate');
  }

  void _seedSpecificationsFromExisting(String category, String rawSpec) {
    final spec = rawSpec.trim();
    if (_isBikeCategory(category)) {
      final lower = spec.toLowerCase();
      _bikeRiderFit = lower.contains('kid') ? 'Kids' : 'Adults';
      _bikePracticeTires =
          lower.contains('with practice tires') ||
          lower.contains('learning') ||
          (lower.contains('practice') && !lower.contains('without') && !lower.contains('no practice'));
    } else if (_isSizedCategory(category)) {
      final parts = spec.split('•').map((e) => e.trim()).toList();
      final first = parts.isNotEmpty ? parts.first.toLowerCase() : '';
      if (first.startsWith('small')) {
        _gearSize = 'Small';
      } else if (first.startsWith('large') || first.startsWith('big')) {
        _gearSize = 'Large';
      } else {
        _gearSize = 'Medium';
      }
      _sizeNote.text = parts.length > 1 ? parts.sublist(1).join(' • ') : '';
    } else {
      _sizeNote.text = '';
    }
  }

  String _buildSpecificationsString() {
    if (_isBikeCategory(_category)) {
      final tires = _bikePracticeTires
          ? 'Learning (With Practice Tires)'
          : 'Experienced (No Practice Tires)';
      return '$_bikeRiderFit • $tires';
    }
    if (_isSizedCategory(_category)) {
      final note = _sizeNote.text.trim();
      return note.isEmpty ? _gearSize : '$_gearSize • $note';
    }
    return '';
  }

  @override
  void initState() {
    super.initState();
    final gear = widget.gear;
    final profile = ref.read(userProfileProvider).asData?.value ?? const {};
    final currentUser = FirebaseAuth.instance.currentUser;
    _name = TextEditingController(text: gear?.name ?? '');
    _category = gear?.category ?? _categories.first;
    _description = TextEditingController(text: gear?.description ?? '');
    _sizeNote = TextEditingController();
    _seedSpecificationsFromExisting(_category, gear?.specifications ?? '');
    _hourlyRate = TextEditingController(
      text: gear == null ? '' : formatNumberInput(gear.hourlyRate),
    );
    _dailyRate = TextEditingController(
      text: gear == null ? '' : formatNumberInput(gear.dailyRate),
    );
    _stock = TextEditingController(
      text: formatNumberInput(gear?.stockCount ?? 1),
    );
    final existingSafety =
        gear?.addOns.isNotEmpty == true ? gear!.addOns.first : null;
    _safetyGearEnabled =
        existingSafety != null && _supportsSafetyGear(_category);
    if (existingSafety != null) {
      _safetyAddonId = existingSafety.id;
    }
    _safetyHourlyRate = TextEditingController(
      text: existingSafety != null
          ? formatNumberInput(existingSafety.hourlyRate)
          : '0',
    );
    _safetyDailyRate = TextEditingController(
      text: existingSafety != null
          ? formatNumberInput(existingSafety.dailyRate)
          : '0',
    );
    _photoUrl = gear?.photoUrl ?? '';
    _condition = gear?.condition ?? 'good';
    _conditionNotes = gear?.conditionNotes ?? '';
    _underRepair = gear?.underRepair ?? false;
    _paused = gear?.paused ?? false;
    _rentable = gear?.rentable ?? true;
    _hubId = gear?.hubId ?? profile['assignedHubId'] as String?;
    _vendorUid = gear?.vendorUid.isNotEmpty == true
        ? gear!.vendorUid
        : currentUser?.uid;
    _vendorName = gear?.vendorName.isNotEmpty == true
        ? gear!.vendorName
        : (profile['displayName'] as String? ??
            currentUser?.displayName ??
            '');
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _sizeNote.dispose();
    _hourlyRate.dispose();
    _dailyRate.dispose();
    _stock.dispose();
    _safetyHourlyRate.dispose();
    _safetyDailyRate.dispose();
    super.dispose();
  }

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'Required' : null;

  String? _number(String? value) {
    final number = value == null ? null : parseNumberInput(value);
    if (number == null) {
      return 'Enter a valid number';
    }
    if (number <= 0) return 'Must be greater than zero';
    return null;
  }

  String? _nonNegativeNumber(String? value) {
    final number = value == null ? null : parseNumberInput(value);
    if (number == null) return 'Enter a valid number';
    if (number < 0) return 'Cannot be negative';
    return null;
  }

  void _save(String hubName) {
    if (_photoBusy || _photoSelectionCancelled) {
      setState(() {
        _photoError = _photoBusy
            ? 'Wait for the photo to finish processing.'
            : 'Photo selection was canceled; this listing was not saved.';
      });
      return;
    }
    if (!_formKey.currentState!.validate() || _hubId == null) {
      if (_hubId == null) {
        setState(() => _photoError = 'Choose a rental hub before saving.');
      }
      return;
    }
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      setState(() => _photoError = 'Sign in again before saving this listing.');
      return;
    }
    final addOns = <GearAddOn>[];
    if (_supportsSafetyGear(_category) && _safetyGearEnabled) {
      final hourlyRate = parseNumberInput(_safetyHourlyRate.text) ?? 0;
      final dailyRate = parseNumberInput(_safetyDailyRate.text) ?? 0;
      addOns.add(
        GearAddOn(
          id: _safetyAddonId,
          name: 'Safety Gear Pack (Helmet & Pads)',
          hourlyRate: hourlyRate,
          dailyRate: dailyRate,
        ),
      );
    }
    final effectiveVendorUid =
        (_vendorUid != null && _vendorUid!.isNotEmpty) ? _vendorUid! : uid;
    final isUnavailableCondition =
        _condition == 'damaged' ||
        _condition == 'under_repair' ||
        _condition == 'retired' ||
        _underRepair;
    final effectiveRentable = !isUnavailableCondition && !_paused && _rentable;
    Navigator.of(context).pop(
      GearItem(
        id: widget.gear?.id ?? '',
        name: _name.text.trim(),
        category: _category,
        description: _description.text.trim(),
        size: _buildSpecificationsString(),
        hourlyRate: parseNumberInput(_hourlyRate.text)!,
        dailyRate: parseNumberInput(_dailyRate.text)!,
        stockCount: parseNumberInput(_stock.text)!.toInt(),
        hubId: _hubId!,
        hubName: hubName,
        vendorUid: effectiveVendorUid,
        vendorName: _vendorName,
        photoUrl: _photoUrl.isEmpty ? null : _photoUrl,
        catalogSection: _deriveCatalogSection(_category),
        condition: _condition,
        conditionNotes: _conditionNotes.trim(),
        underRepair: _underRepair || _condition == 'under_repair',
        paused: _paused,
        rentable: effectiveRentable,
        stockCapacity: parseNumberInput(_stock.text)!.toInt(),
        reviewCount: widget.gear?.reviewCount ?? 0,
        ratingTotal: widget.gear?.ratingTotal ?? 0,
        addOns: addOns,
      ),
    );
  }

  Future<void> _pickPhoto(ImageSource source) async {
    if (_photoBusy) return;
    setState(() {
      _photoBusy = true;
      _photoError = null;
    });
    try {
      final file = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 88,
      );
      if (file == null) {
        if (mounted) {
          setState(() {
            _photoSelectionCancelled = true;
            _photoError = 'Photo selection was canceled. Choose a photo or close without saving.';
          });
        }
        return;
      }
      final secureUrl = await GearPhotoService().uploadGearPhoto(file);
      if (mounted) {
        setState(() {
          _photoUrl = secureUrl;
          _photoSelectionCancelled = false;
        });
      }
    } on UnsupportedError {
      if (mounted) {
        setState(() {
          _photoError = source == ImageSource.camera
              ? 'Camera capture is not supported on this device. Choose a photo file instead.'
              : 'Photo selection is not supported on this device.';
        });
      }
    } on StateError catch (error) {
      if (mounted) {
        setState(() => _photoError = error.message);
      }
    } on FormatException catch (error) {
      if (mounted) {
        setState(() => _photoError = error.message);
      }
    } on PlatformException catch (error) {
      if (mounted) {
        final denied =
            error.code.toLowerCase().contains('permission') ||
            error.code.toLowerCase().contains('access');
        setState(() {
          _photoError = denied
              ? 'Photo access was denied. Allow camera or photo access in device settings, or choose another file.'
              : 'Photo picker failed: ${error.message ?? error.code}';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() => _photoError = 'Could not load photo: $error');
      }
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  Widget _buildCategorySpecifications() {
    if (_isBikeCategory(_category)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Rider Fit / Size',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 13,
              color: kTrailCharcoal,
            ),
          ),
          const SizedBox(height: 6),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'Adults', label: Text('Adults')),
              ButtonSegment(value: 'Kids', label: Text('Kids')),
            ],
            selected: {_bikeRiderFit},
            onSelectionChanged: (selection) =>
                setState(() => _bikeRiderFit = selection.first),
          ),
          const SizedBox(height: 10),
          const Text(
            'Skill Level & Practice Tires',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 13,
              color: kTrailCharcoal,
            ),
          ),
          const SizedBox(height: 8),
          _bikeModeTile(
            selected: !_bikePracticeTires,
            icon: Icons.directions_bike_rounded,
            title: 'Experienced',
            subtitle: 'No Practice Tires',
            onTap: () => setState(() => _bikePracticeTires = false),
          ),
          const SizedBox(height: 10),
          _bikeModeTile(
            selected: _bikePracticeTires,
            icon: Icons.shield_outlined,
            title: 'Still Learning',
            subtitle: 'With Practice Tires',
            onTap: () => setState(() => _bikePracticeTires = true),
          ),
          const SizedBox(height: 8),
        ],
      );
    }

    if (_isSizedCategory(_category)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Size',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 13,
              color: kTrailCharcoal,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: ['Small', 'Medium', 'Large'].map((sizeLabel) {
              return ChoiceChip(
                label: Text(sizeLabel),
                selected: _gearSize == sizeLabel,
                onSelected: (selected) {
                  if (selected) setState(() => _gearSize = sizeLabel);
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          _textField(
            _sizeNote,
            'Capacity / dimensions note (optional)',
            required: false,
          ),
        ],
      );
    }

    return const SizedBox.shrink();
  }

  Widget _bikeModeTile({
    required bool selected,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: selected ? kLightGreen : kChalkWhite,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? kPineGreen : kStoneBorder,
            width: selected ? 1.8 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 24,
              color: selected ? kPineGreen : kSlateMoss,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    softWrap: true,
                    maxLines: 2,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: selected ? kPineGreen : kTrailCharcoal,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    softWrap: true,
                    maxLines: 2,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: kSlateMoss,
                    ),
                  ),
                ],
              ),
            ),
            if (selected)
              const Icon(Icons.check_circle, size: 18, color: kPineGreen),
          ],
        ),
      ),
    );
  }

  Widget _section(String title, List<Widget> children) => Card(
    color: kPureWhite,
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: kPineGreen,
              fontSize: 15,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final hubs = ref.watch(hubsProvider);
    final profile = ref.watch(userProfileProvider).asData?.value ?? const {};
    final role = (profile['role'] as String? ?? 'renter').toLowerCase();
    final isAdmin = role == 'admin';
    final isConditionOnly = !isAdmin && widget.gear != null;

    return AlertDialog(
      title: Text(
        widget.gear == null
            ? 'Add gear'
            : isConditionOnly
            ? 'Update condition & availability'
            : 'Edit gear',
      ),
      content: SizedBox(
        width: 440,
        child: Form(
          key: _formKey,
          child: ListView(
            shrinkWrap: true,
            children: [
              if (isConditionOnly)
                _section('Listing summary (Admin-managed)', [
                  Text(
                    widget.gear!.name,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: kTrailCharcoal,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${widget.gear!.category} · ${widget.gear!.hubName} · ${widget.gear!.stockCount} ${widget.gear!.stockCount == 1 ? 'unit' : 'units'}',
                    style: const TextStyle(fontSize: 12.5, color: kSlateMoss),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${formatPhp(widget.gear!.hourlyRate)}/hr · ${formatPhp(widget.gear!.dailyRate)}/day',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: kPineGreen,
                    ),
                  ),
                ])
              else ...[
                _section('Listing details', [
                _textField(_name, 'Name'),
                DropdownButtonFormField<String>(
                  initialValue: _category,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items:
                      {
                        ..._categories,
                        if (!_categories.contains(_category)) _category,
                      }.map((value) {
                        return DropdownMenuItem(
                          value: value,
                          child: Text(value),
                        );
                      }).toList(),
                  validator: (value) =>
                      value == null ? 'Choose a category' : null,
                  onChanged: (value) {
                    if (value != null) setState(() => _category = value);
                  },
                ),
                const SizedBox(height: 10),
                _textField(_description, 'Description', required: false),
                _buildCategorySpecifications(),
              ]),
              _section('Rates and live stock', [
                _textField(_hourlyRate, 'Hourly rate (PHP)', numeric: true),
                _textField(_dailyRate, 'Daily rate (PHP)', numeric: true),
                _textField(_stock, 'Stock count', numeric: true, integer: true),
                Text(
                  'Live stock capacity: ${_stock.text.isEmpty ? '0' : _stock.text}. Booking availability is checked for the selected pickup window.',
                  style: const TextStyle(color: kSlateMoss, fontSize: 12),
                ),
              ]),
              if (_supportsSafetyGear(_category))
                _section('Safety gear add-on', [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _safetyGearEnabled,
                    onChanged: (value) =>
                        setState(() => _safetyGearEnabled = value),
                    title: const Text(
                      'Safety Gear Pack (Helmet & Pads)',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Optional protective gear renters can add at checkout',
                    ),
                  ),
                  if (_safetyGearEnabled) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _textField(
                            _safetyHourlyRate,
                            'Hourly add-on (PHP)',
                            numeric: true,
                            allowZero: true,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _textField(
                            _safetyDailyRate,
                            'Daily add-on (PHP)',
                            numeric: true,
                            allowZero: true,
                          ),
                        ),
                      ],
                    ),
                  ],
                ]),
              ],
              _section('Condition & availability', [
                const SizedBox(height: 4),
                DropdownButtonFormField<String>(
                  initialValue:
                      const {
                        'good',
                        'fair_worn',
                        'damaged',
                        'under_repair',
                        'retired',
                      }.contains(_condition)
                      ? (_underRepair && _condition == 'damaged'
                            ? 'under_repair'
                            : _condition)
                      : 'good',
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Condition'),
                  items: const [
                    DropdownMenuItem(value: 'good', child: Text('Good')),
                    DropdownMenuItem(
                      value: 'fair_worn',
                      child: Text('Fair / Worn'),
                    ),
                    DropdownMenuItem(
                      value: 'damaged',
                      child: Text('Damaged'),
                    ),
                    DropdownMenuItem(
                      value: 'under_repair',
                      child: Text('Under repair'),
                    ),
                    DropdownMenuItem(
                      value: 'retired',
                      child: Text('Retired'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setState(() {
                        _condition = value;
                        if (value == 'damaged' ||
                            value == 'under_repair' ||
                            value == 'retired') {
                          _rentable = false;
                          _underRepair = value == 'under_repair';
                        } else {
                          _underRepair = false;
                          if (!_paused) {
                            _rentable = true;
                          }
                        }
                      });
                    }
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  initialValue: _conditionNotes,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Condition notes',
                  ),
                  onChanged: (value) => _conditionNotes = value,
                ),
                if (_condition == 'damaged')
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _underRepair,
                    onChanged: (value) => setState(() {
                      _underRepair = value ?? false;
                      if (_underRepair) {
                        _rentable = false;
                      }
                    }),
                    title: const Text('Repair is in progress'),
                  ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value:
                      _rentable &&
                      !_paused &&
                      !_underRepair &&
                      _condition != 'damaged' &&
                      _condition != 'under_repair' &&
                      _condition != 'retired',
                  onChanged:
                      _condition == 'damaged' ||
                          _condition == 'under_repair' ||
                          _condition == 'retired' ||
                          _underRepair
                      ? null
                      : (value) {
                          final next = value ?? false;
                          setState(() {
                            _rentable = next;
                            _paused = !next;
                          });
                        },
                  title: const Text('Available for rental'),
                  subtitle: const Text('Uncheck to pause new bookings'),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _paused,
                  onChanged: (value) {
                    final next = value ?? false;
                    setState(() {
                      _paused = next;
                      if (next) {
                        _rentable = false;
                      } else if (_condition != 'damaged' &&
                          _condition != 'retired' &&
                          !_underRepair) {
                        _rentable = true;
                      }
                    });
                  },
                  title: const Text('Temporarily paused'),
                  subtitle: const Text('Blocks booking until resumed'),
                ),
              ]),
              if (!isConditionOnly) ...[
              _section('Listing photo', [
                const SizedBox(height: 4),
                if (_photoUrl.isNotEmpty)
                  Column(
                    children: [
                      Center(
                        child: Image(
                          image: localImageProvider(_photoUrl)!,
                          height: 130,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) =>
                              const Icon(Icons.broken_image),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _photoBusy
                            ? null
                            : () => setState(() => _photoUrl = ''),
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('Remove photo'),
                      ),
                    ],
                  ),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: OutlinedButton.icon(
                          onPressed: _photoBusy
                              ? null
                              : () => _pickPhoto(ImageSource.camera),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: const Icon(Icons.camera_alt, size: 18),
                          label: const Text(
                            'Camera',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: OutlinedButton.icon(
                          onPressed: _photoBusy
                              ? null
                              : () => _pickPhoto(ImageSource.gallery),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: const Icon(Icons.photo_library_outlined, size: 18),
                          label: const Text(
                            'Gallery',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (_photoBusy) const LinearProgressIndicator(),
                const Text(
                  'Photos are resized and compressed before being stored with the listing.',
                  style: TextStyle(color: kSlateMoss, fontSize: 12),
                ),
                if (_photoError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      _photoError!,
                      style: const TextStyle(color: kAlertRed),
                    ),
                  ),
              ]),
              _section('Pickup hub', [
                const SizedBox(height: 12),
                hubs.when(
                  loading: () => const LinearProgressIndicator(),
                  error: (error, _) => Text('Could not load hubs: $error'),
                  data: (items) {
                    if (items.isEmpty) {
                      return const Text(
                        'Create a hub in Firestore before adding gear.',
                        style: TextStyle(color: kAlertRed),
                      );
                    }
                    final selected = items.any((hub) => hub.id == _hubId)
                        ? _hubId
                        : items.first.id;
                    _hubId = selected;
                    return DropdownButtonFormField<String>(
                      initialValue: selected,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Rental hub',
                      ),
                      items: items
                          .map(
                            (hub) => DropdownMenuItem(
                              value: hub.id,
                              child: Text(hub.name),
                            ),
                          )
                          .toList(),
                      onChanged: (value) => setState(() => _hubId = value),
                    );
                  },
                ),
              ]),
              ],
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
          onPressed: () {
            if (isConditionOnly) {
              _hubId ??= widget.gear!.hubId;
              _save(widget.gear!.hubName);
              return;
            }
            final items = hubs.asData?.value ?? const [];
            final selectedHub = items.where((hub) => hub.id == _hubId);
            if (selectedHub.isEmpty) return;
            _save(selectedHub.first.name);
          },
          child: const Text('Save gear'),
        ),
      ],
    );
  }

  Widget _textField(
    TextEditingController controller,
    String label, {
    bool required = true,
    bool numeric = false,
    bool integer = false,
    bool allowZero = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextFormField(
        controller: controller,
        keyboardType: numeric
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        decoration: InputDecoration(labelText: label),
        inputFormatters: numeric
            ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9,.]'))]
            : null,
        onEditingComplete: numeric
            ? () {
                final number = parseNumberInput(controller.text);
                if (number != null) {
                  controller.text = formatNumberInput(number);
                }
                FocusScope.of(context).nextFocus();
              }
            : null,
        validator: (value) {
          if (!required && (value == null || value.trim().isEmpty)) return null;
          if (required && _required(value) != null) return _required(value);
          if (numeric && integer && controller == _stock) {
            final count = value == null ? null : parseNumberInput(value);
            if (count == null ||
                count < 0 ||
                count.truncateToDouble() != count) {
              return 'Enter a whole number (0 or more)';
            }
            return null;
          }
          if (numeric && allowZero && _nonNegativeNumber(value) != null) {
            return _nonNegativeNumber(value);
          }
          if (numeric && !allowZero && _number(value) != null) {
            return _number(value);
          }
          if (integer && int.tryParse(value!.trim()) == null) {
            return 'Enter a whole number';
          }
          return null;
        },
      ),
    );
  }
}
