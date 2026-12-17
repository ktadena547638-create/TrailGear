// Dialog for exporting filtered booking and sales data as a real CSV file or clipboard text.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../models/booking.dart';
import '../theme/app_colors.dart';
import '../utils/csv_exporter.dart';
import '../utils/currency.dart';
import '../utils/date_format.dart';
import '../utils/sales_metrics.dart';

enum ExportScope {
  reportingPeriod,
  selectedDay,
  selectedMonth,
  selectedYear,
  allTime,
}

// Opens the sales export dialog for a reporting period, day, month, year, or all-time range.
Future<void> showExportSalesDialog(
  BuildContext context, {
  required List<Booking> allBookings,
  required DateTime selectedDay,
  required int selectedYear,
  required int selectedMonth,
  int? reportingPeriodDays,
  bool includeAllTime = true,
}) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => _ExportSalesDialog(
      allBookings: allBookings,
      selectedDay: selectedDay,
      selectedYear: selectedYear,
      selectedMonth: selectedMonth,
      reportingPeriodDays: reportingPeriodDays,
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
    required this.reportingPeriodDays,
    required this.includeAllTime,
  });

  final List<Booking> allBookings;
  final DateTime selectedDay;
  final int selectedYear;
  final int selectedMonth;
  final int? reportingPeriodDays;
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
    // Default to the active reporting period when opened from Admin, or selected month on Staff.
    if (widget.reportingPeriodDays != null) {
      _scope = ExportScope.reportingPeriod;
    } else if (widget.selectedYear <= 0 && widget.includeAllTime) {
      _scope = ExportScope.allTime;
    } else {
      _scope = ExportScope.selectedMonth;
    }
  }

  List<Booking> _filtered() {
    final dayKey = DateTime(
      widget.selectedDay.year,
      widget.selectedDay.month,
      widget.selectedDay.day,
    );
    return switch (_scope) {
      ExportScope.reportingPeriod => widget.allBookings.where((b) {
        final days = widget.reportingPeriodDays ?? 30;
        final cutoff = DateTime.now().subtract(Duration(days: days));
        final d = b.returnedAt ?? b.createdAt ?? b.startAt;
        return !d.isBefore(cutoff);
      }).toList(),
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

  Future<void> _exportCsv(
    BuildContext context, {
    required String csv,
    required int count,
    required bool share,
  }) async {
    if (_saving) return;
    if (count == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No records to export for the selected range.'),
          backgroundColor: kWarningAmber,
        ),
      );
      return;
    }

    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      final fileName = CsvExporter.buildTimestampedFileName();
      final result = share
          ? await CsvExporter.shareCsv(fileName: fileName, csvContent: csv)
          : await CsvExporter.saveToDownloads(
              fileName: fileName,
              csvContent: csv,
            );
      if (!context.mounted) return;
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            result.shared
                ? 'Opened share sheet for ${result.fileName} ($count records, saved to ${result.location}).'
                : 'Saved ${result.fileName} to ${result.location} ($count records).',
          ),
          backgroundColor: kSuccessGreen,
        ),
      );
    } catch (error) {
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('CSV export failed: $error'),
          backgroundColor: kAlertRed,
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _copyCsv(BuildContext context, String csv, int count) async {
    if (count == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No records to copy for the selected range.'),
          backgroundColor: kWarningAmber,
        ),
      );
      return;
    }
    try {
      await Clipboard.setData(ClipboardData(text: csv));
      if (!context.mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Copied $count records (CSV) to clipboard.'),
          backgroundColor: kPineGreen,
        ),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not copy CSV: $error'),
          backgroundColor: kAlertRed,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filtered();
    final hasRecords = filtered.isNotEmpty;
    final summary = SalesSummary.fromBookings(filtered);
    final csv = hasRecords ? buildBookingsCsv(filtered) : '';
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
                  if (widget.reportingPeriodDays != null)
                    DropdownMenuItem(
                      value: ExportScope.reportingPeriod,
                      child: Text(
                        'Reporting Period (Last ${widget.reportingPeriodDays} days)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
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
                  color: hasRecords ? kLightGreen : const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: kStoneBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hasRecords
                          ? '${summary.totalOrders} orders (${summary.completedOrders} completed) · Gross: ${formatPhp(summary.totalGrossSales)}'
                          : 'No booking records found for this period.',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: hasRecords ? kPineGreen : kTrailCharcoal,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      hasRecords
                          ? 'Base: ${formatPhp(summary.baseRentalSales)} · Add-Ons: ${formatPhp(summary.addOnSales)}'
                          : 'Select another date range or period to export a CSV file.',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: kSlateMoss,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              if (hasRecords) ...[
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
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        TextButton.icon(
          onPressed: _saving || !hasRecords
              ? null
              : () => _copyCsv(context, csv, filtered.length),
          icon: const Icon(Icons.copy_all_outlined, size: 17),
          label: const Text('Copy CSV'),
        ),
        OutlinedButton.icon(
          onPressed: _saving || !hasRecords
              ? null
              : () => _exportCsv(
                  context,
                  csv: csv,
                  count: filtered.length,
                  share: true,
                ),
          icon: const Icon(Icons.share_outlined, size: 18),
          label: const Text('Share CSV'),
        ),
        FilledButton.icon(
          onPressed: _saving || !hasRecords
              ? null
              : () => _exportCsv(
                  context,
                  csv: csv,
                  count: filtered.length,
                  share: false,
                ),
          icon: const Icon(Icons.save_alt_outlined, size: 18),
          label: Text(_saving ? 'Saving...' : 'Save CSV'),
        ),
      ],
    );
  }
}
