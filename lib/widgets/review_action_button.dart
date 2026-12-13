// Button and dialog allowing renters to leave or edit a star rating on returned gear.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/booking.dart';
import '../providers/gear_review_service_provider.dart';
import '../theme/app_colors.dart';
import '../utils/error_mapper.dart';

// Shows "Rate Gear" or the submitted star rating chip with an edit action.
class ReviewActionButton extends ConsumerStatefulWidget {
  const ReviewActionButton({required this.booking, super.key});

  final Booking booking;

  @override
  ConsumerState<ReviewActionButton> createState() => _ReviewActionButtonState();
}

class _ReviewActionButtonState extends ConsumerState<ReviewActionButton> {
  bool _busy = false;

  Future<void> _open() async {
    setState(() => _busy = true);
    try {
      final service = ref.read(gearReviewServiceProvider);
      final existing = await service.getBookingReview(widget.booking.id);
      if (!mounted) return;
      final result = await showDialog<(int, String)>(
        context: context,
        builder: (_) => _ReviewDialog(existing: existing),
      );
      if (result == null || !mounted) return;
      await service.saveReview(
        bookingId: widget.booking.id,
        rating: result.$1,
        text: result.$2,
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Review saved.')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Could not save review: ${ErrorMapper.message(error)}',
            ),
            backgroundColor: kAlertRed,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reviewStream = ref
        .watch(gearReviewServiceProvider)
        .watchBookingReview(widget.booking.id);
    return StreamBuilder<Map<String, dynamic>?>(
      stream: reviewStream,
      builder: (context, snapshot) {
        final existing = snapshot.data;
        if (existing != null) {
          final rating = ((existing['rating'] as num?)?.toDouble() ?? 5.0)
              .clamp(1.0, 5.0);
          return Align(
            alignment: Alignment.centerLeft,
            child: InkWell(
              onTap: _busy ? null : _open,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: kLightGreen,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: kPineGreen.withValues(alpha: 0.35)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.star_rounded,
                      size: 16,
                      color: kWarningAmber,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '★ ${rating.toStringAsFixed(1)} Reviewed',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: kPineGreen,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        return SizedBox(
          height: 44,
          child: OutlinedButton.icon(
            onPressed: _busy ? null : _open,
            style: OutlinedButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: _busy
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.star_outline, size: 18),
            label: const Text('Review rental'),
          ),
        );
      },
    );
  }
}

class _ReviewDialog extends StatefulWidget {
  const _ReviewDialog({required this.existing});

  final Map<String, dynamic>? existing;

  @override
  State<_ReviewDialog> createState() => _ReviewDialogState();
}

class _ReviewDialogState extends State<_ReviewDialog> {
  late int _rating;
  late final TextEditingController _text;
  final _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    _rating = (widget.existing?['rating'] as num?)?.toInt() ?? 5;
    _text = TextEditingController(
      text: widget.existing?['text'] as String? ?? '',
    );
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.existing == null ? 'Review rental' : 'Edit review'),
    content: Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(
              5,
              (index) => IconButton(
                onPressed: () => setState(() => _rating = index + 1),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                style: IconButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                visualDensity: VisualDensity.compact,
                iconSize: 28,
                icon: Icon(
                  index < _rating ? Icons.star : Icons.star_border,
                  color: kWarningAmber,
                ),
              ),
            ),
          ),
          TextFormField(
            controller: _text,
            minLines: 3,
            maxLines: 5,
            maxLength: 1000,
            decoration: const InputDecoration(
              labelText: 'Your review (optional)',
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (!_formKey.currentState!.validate()) return;
          Navigator.pop(context, (_rating, _text.text.trim()));
        },
        child: const Text('Save review'),
      ),
    ],
  );
}
