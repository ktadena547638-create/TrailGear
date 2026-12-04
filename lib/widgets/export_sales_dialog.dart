import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../models/booking.dart';
import '../theme/app_colors.dart';
import '../utils/currency.dart';
import '../utils/date_format.dart';
import '../utils/sales_metrics.dart';

enum ExportScope { selectedDay, selectedMonth, selectedYear, allTime }

Future<void> showExportSalesDialog(
  BuildContext context, {
  required List<Booking> allBookings,
  required DateTime selectedDay,
  required int selectedYear,
  required int selectedMonth,
  bool includeAllTime = true,
}) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => _ExportSalesDialog(
      allBookings: allBookings,
      selectedDay: selectedDay,
      selectedYear: selectedYear,
      selectedMonth: selectedMonth,
      includeAllTime: includeAllTime,
    ),
  );
}

class _ExportSalesDialog extends StatefulWidget {
  const _ExportSalesDialog({
    required this.allBookings,
    required this.selectedDay,
    required this.selectedYear,
    required this.selectedMonth,
    required this.includeAllTime,
  });

  final List<Booking> allBookings;
  final DateTime selectedDay;
  final int selectedYear;
  final int selectedMonth;
  final bool includeAllTime;

  @override
  State<_ExportSalesDialog> createState() => _ExportSalesDialogState();
}

class _ExportSalesDialogState extends State<_ExportSalesDialog> {
  late ExportScope _scope;
  bool _saving = false;

  int get _effectiveYear =>
      widget.selectedYear <= 0 ? DateTime.now().year : widget.selectedYear;

  @override
  void initState() {
    super.initState();
    _scope = widget.selectedYear <= 0 && widget.includeAllTime
        ? ExportScope.allTime
        : ExportScope.selectedMonth;
  }

  List<Booking> _filtered() {
    final dayKey = DateTime(
      widget.selectedDay.year,
      widget.selectedDay.month,
      widget.selectedDay.day,
    );
    return switch (_scope) {
      ExportScope.selectedDay =>
        widget.allBookings
            .where((b) => bookingActivityDate(b) == dayKey)
            .toList(),
      ExportScope.selectedMonth => widget.allBookings.where((b) {
        final d = bookingActivityDate(b);
        return d.year == _effectiveYear && d.month == widget.selectedMonth;
      }).toList(),
      ExportScope.selectedYear =>
        widget.allBookings
            .where((b) => bookingActivityDate(b).year == _effectiveYear)
            .toList(),
      ExportScope.allTime => widget.allBookings,
    };
  }

  String _fileTag() => switch (_scope) {
    ExportScope.selectedDay =>
      DateFormat('yyyy-MM-dd').format(widget.selectedDay),
    ExportScope.selectedMonth =>
      DateFormat('yyyy-MM').format(DateTime(_effectiveYear, widget.selectedMonth)),
    ExportScope.selectedYear => '$_effectiveYear',
    ExportScope.allTime => 'all-time',
  };

  Future<void> _saveCsvFile(BuildContext context, String csv, int count) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      if (kIsWeb) {
        await Clipboard.setData(ClipboardData(text: csv));
        if (context.mounted) {
          Navigator.pop(context);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Copied $count records (CSV) to clipboard.'),
              backgroundColor: kPineGreen,
            ),
          );
        }
        return;
      }

      final fileName = 'trailgear_sales_${_fileTag()}.csv';
      Directory targetDir = Directory.systemTemp;
      if (Platform.isAndroid) {
        final downloads = Directory('/storage/emulated/0/Download');
        if (await downloads.exists()) {
          targetDir = downloads;
        }
      }
      final file = File('${targetDir.path}${Platform.pathSeparator}$fileName');
      await file.writeAsString(csv, flush: true);
      if (context.mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Saved $count records to ${file.path}'),
            backgroundColor: kPineGreen,
          ),
        );
      }
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: csv));
      if (context.mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Could not write file; copied $count CSV records to clipboard instead.',
            ),
            backgroundColor: kPineGreen,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filtered();
    final summary = SalesSummary.fromBookings(filtered);
    final csv = buildBookingsCsv(filtered);
    final monthLabel = DateFormat(
      'MMMM yyyy',
    ).format(DateTime(_effectiveYear, widget.selectedMonth));

    return AlertDialog(
      title: const Text('Export Sales & Orders'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<ExportScope>(
                initialValue: _scope,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Export range'),
                items: [
                  DropdownMenuItem(
                    value: ExportScope.selectedDay,
                    child: Text(
                      'Selected Day (${formatReadableDate(widget.selectedDay)})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem(
                    value: ExportScope.selectedMonth,
                    child: Text(
                      'Selected Month ($monthLabel)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem(
                    value: ExportScope.selectedYear,
                    child: Text(
                      'Selected Year ($_effectiveYear)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (widget.includeAllTime)
                    const DropdownMenuItem(
                      value: ExportScope.allTime,
                      child: Text(
                        'All-Time Records',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _scope = value);
                },
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: kLightGreen,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: kStoneBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${summary.totalOrders} orders (${summary.completedOrders} completed) · Gross: ${formatPhp(summary.totalGrossSales)}',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: kPineGreen,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Base: ${formatPhp(summary.baseRentalSales)} · Add-Ons: ${formatPhp(summary.addOnSales)}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: kSlateMoss,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Container(
                height: 150,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: kChalkWhite,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: kStoneBorder),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    csv,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      color: kTrailCharcoal,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        OutlinedButton.icon(
          onPressed: _saving
              ? null
              : () => _saveCsvFile(context, csv, filtered.length),
          icon: const Icon(Icons.save_alt_outlined, size: 18),
          label: const Text('Save CSV'),
        ),
        FilledButton.icon(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: csv));
            if (context.mounted) {
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    'Copied ${filtered.length} sales & order records (CSV) to clipboard.',
                  ),
                  backgroundColor: kPineGreen,
                ),
              );
            }
          },
          icon: const Icon(Icons.copy_all_outlined, size: 18),
          label: const Text('Copy CSV'),
        ),
      ],
    );
  }
}
