import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../models/gear_item.dart';
import '../../models/gear_add_on.dart';
import '../../providers/hubs_provider.dart';
import '../../services/gear_photo_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/currency.dart';
import '../local_image_provider.dart';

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
  late final TextEditingController _specifications;
  late final TextEditingController _hourlyRate;
  late final TextEditingController _dailyRate;
  late final TextEditingController _stock;
  String _category = '';
  String _catalogSection = 'Trail';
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
  final List<_GearAddOnDraft> _addOnDrafts = [];

  static const _categories = [
    'Mountain Bikes',
    'Road Bikes',
    'Roller Skates',
    'Skateboards',
    'Hiking Packs',
    'Camping Tents',
    'Climbing Gear',
    'Water Sports',
    'Other',
  ];
  static const _sections = ['Trail', 'Camp', 'Water', 'Climb', 'Other'];

  @override
  void initState() {
    super.initState();
    final gear = widget.gear;
    _name = TextEditingController(text: gear?.name ?? '');
    _category = gear?.category ?? _categories.first;
    _description = TextEditingController(text: gear?.description ?? '');
    _specifications = TextEditingController(text: gear?.specifications ?? '');
    _hourlyRate = TextEditingController(
      text: gear == null ? '' : formatNumberInput(gear.hourlyRate),
    );
    _dailyRate = TextEditingController(
      text: gear == null ? '' : formatNumberInput(gear.dailyRate),
    );
    _stock = TextEditingController(
      text: formatNumberInput(gear?.stockCount ?? 1),
    );
    _photoUrl = gear?.photoUrl ?? '';
    _catalogSection = gear?.catalogSection ?? 'Trail';
    _condition = gear?.condition ?? 'good';
    _conditionNotes = gear?.conditionNotes ?? '';
    _underRepair = gear?.underRepair ?? false;
    _paused = gear?.paused ?? false;
    _rentable = gear?.rentable ?? true;
    _hubId = gear?.hubId;
    for (final addOn in gear?.addOns ?? const <GearAddOn>[]) {
      _addOnDrafts.add(_GearAddOnDraft.fromAddOn(addOn));
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _specifications.dispose();
    _hourlyRate.dispose();
    _dailyRate.dispose();
    _stock.dispose();
    for (final draft in _addOnDrafts) {
      draft.dispose();
    }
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

  void _addAddOn() {
    if (_addOnDrafts.length >= 10) return;
    setState(() {
      _addOnDrafts.add(
        _GearAddOnDraft(
          id: 'addon-${DateTime.now().microsecondsSinceEpoch}',
          name: TextEditingController(),
          hourlyRate: TextEditingController(text: '0'),
          dailyRate: TextEditingController(text: '0'),
        ),
      );
    });
  }

  void _removeAddOn(_GearAddOnDraft draft) {
    setState(() => _addOnDrafts.remove(draft));
    draft.dispose();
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
    for (final draft in _addOnDrafts) {
      final hourlyRate = parseNumberInput(draft.hourlyRate.text);
      final dailyRate = parseNumberInput(draft.dailyRate.text);
      if (hourlyRate == null || dailyRate == null) {
        setState(() => _photoError = 'Enter valid rates for every add-on.');
        return;
      }
      addOns.add(
        GearAddOn(
          id: draft.id,
          name: draft.name.text.trim(),
          hourlyRate: hourlyRate,
          dailyRate: dailyRate,
        ),
      );
    }
    Navigator.of(context).pop(
      GearItem(
        id: widget.gear?.id ?? '',
        name: _name.text.trim(),
        category: _category,
        description: _description.text.trim(),
        size: _specifications.text.trim(),
        hourlyRate: parseNumberInput(_hourlyRate.text)!,
        dailyRate: parseNumberInput(_dailyRate.text)!,
        stockCount: parseNumberInput(_stock.text)!.toInt(),
        hubId: _hubId!,
        hubName: hubName,
        vendorUid: widget.gear?.vendorUid.isNotEmpty == true
            ? widget.gear!.vendorUid
            : uid,
        photoUrl: _photoUrl.isEmpty ? null : _photoUrl,
        catalogSection: _catalogSection,
        condition: _condition,
        conditionNotes: _conditionNotes.trim(),
        underRepair: _underRepair,
        paused: _paused,
        rentable: _rentable,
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
      final dataUri = await const GearPhotoService().compressToDataUri(file);
      if (mounted) {
        setState(() {
          _photoUrl = dataUri;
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

  String _specificationHint() => switch (_category.toLowerCase()) {
    final value when value.contains('bike') =>
      'Examples: frame size (S/M/L), wheel size, or rider height range',
    final value when value.contains('skateboard') =>
      'Examples: deck width × length, truck width, or wheel size',
    final value when value.contains('skate') =>
      'Examples: shoe size, adjustable size range, or wheel setup',
    final value when value.contains('pack') =>
      'Examples: capacity in liters, torso fit, or carry features',
    final value when value.contains('tent') =>
      'Examples: number of people, packed size, or setup style',
    final value when value.contains('climb') =>
      'Examples: size, length, weight, or included components',
    final value when value.contains('water') =>
      'Examples: size, capacity, length, or included equipment',
    _ => 'Examples: dimensions, fit, capacity, weight, or included components',
  };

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
    return AlertDialog(
      title: Text(widget.gear == null ? 'Add gear' : 'Edit gear'),
      content: SizedBox(
        width: 440,
        child: Form(
          key: _formKey,
          child: ListView(
            shrinkWrap: true,
            children: [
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
                _textField(_specifications, 'Size / Specifications'),
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    _specificationHint(),
                    style: const TextStyle(color: kSlateMoss, fontSize: 12),
                  ),
                ),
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
              _section('Optional add-ons', [
                for (final draft in _addOnDrafts)
                  Card(
                    color: kChalkWhite,
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: _textField(draft.name, 'Add-on name'),
                              ),
                              IconButton(
                                tooltip: 'Remove add-on',
                                onPressed: () => _removeAddOn(draft),
                                icon: const Icon(Icons.delete_outline),
                              ),
                            ],
                          ),
                          _textField(
                            draft.hourlyRate,
                            'Hourly add-on rate (PHP)',
                            numeric: true,
                            allowZero: true,
                          ),
                          _textField(
                            draft.dailyRate,
                            'Daily add-on rate (PHP)',
                            numeric: true,
                            allowZero: true,
                          ),
                        ],
                      ),
                    ),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _addOnDrafts.length >= 10 ? null : _addAddOn,
                    icon: const Icon(Icons.add),
                    label: const Text('Add optional extra'),
                  ),
                ),
              ]),
              _section('Catalog and maintenance', [
                DropdownButtonFormField<String>(
                  initialValue: _sections.contains(_catalogSection)
                      ? _catalogSection
                      : 'Other',
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Catalog section',
                    helperText:
                        'Where this listing appears in the customer catalog',
                  ),
                  items: _sections
                      .map(
                        (value) =>
                            DropdownMenuItem(value: value, child: Text(value)),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) setState(() => _catalogSection = value);
                  },
                ),
                DropdownButtonFormField<String>(
                  initialValue:
                      const {
                        'good',
                        'fair_worn',
                        'damaged',
                        'retired',
                      }.contains(_condition)
                      ? _condition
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
                      child: Text('Damaged / Needs Repair'),
                    ),
                    DropdownMenuItem(
                      value: 'retired',
                      child: Text('Retired / Beyond Repair'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setState(() {
                        _condition = value;
                        if (value == 'damaged' || value == 'retired') {
                          _rentable = false;
                        }
                      });
                    }
                  },
                ),
                const SizedBox(height: 8),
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
                    onChanged: (value) =>
                        setState(() => _underRepair = value ?? false),
                    title: const Text('Repair is in progress'),
                  ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value:
                      _rentable &&
                      _condition != 'damaged' &&
                      _condition != 'retired',
                  onChanged: _condition == 'damaged' || _condition == 'retired'
                      ? null
                      : (value) => setState(() => _rentable = value ?? false),
                  title: const Text('Available for rental'),
                  subtitle: const Text('Turn off to pause new bookings'),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _paused,
                  onChanged: (value) =>
                      setState(() => _paused = value ?? false),
                  title: const Text('Temporarily paused'),
                  subtitle: const Text('Blocks booking until resumed'),
                ),
              ]),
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
                      child: OutlinedButton.icon(
                        onPressed: _photoBusy
                            ? null
                            : () => _pickPhoto(ImageSource.camera),
                        icon: const Icon(Icons.camera_alt),
                        label: const Text('Use camera'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _photoBusy
                            ? null
                            : () => _pickPhoto(ImageSource.gallery),
                        icon: const Icon(Icons.photo_library_outlined),
                        label: const Text('Choose photo'),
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

class _GearAddOnDraft {
  const _GearAddOnDraft({
    required this.id,
    required this.name,
    required this.hourlyRate,
    required this.dailyRate,
  });

  factory _GearAddOnDraft.fromAddOn(GearAddOn addOn) => _GearAddOnDraft(
    id: addOn.id,
    name: TextEditingController(text: addOn.name),
    hourlyRate: TextEditingController(
      text: formatNumberInput(addOn.hourlyRate),
    ),
    dailyRate: TextEditingController(text: formatNumberInput(addOn.dailyRate)),
  );

  final String id;
  final TextEditingController name;
  final TextEditingController hourlyRate;
  final TextEditingController dailyRate;

  void dispose() {
    name.dispose();
    hourlyRate.dispose();
    dailyRate.dispose();
  }
}
