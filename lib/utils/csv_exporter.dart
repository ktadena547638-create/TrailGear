// Saves and shares real timestamped CSV report files across Android scoped storage and desktop.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

// Result metadata returned after a CSV file is written and verified on disk.
class CsvExportResult {
  const CsvExportResult({
    required this.fileName,
    required this.location,
    required this.bytes,
    required this.shared,
  });

  final String fileName;
  final String location;
  final int bytes;
  final bool shared;
}

// Handles writing and sharing real .csv files with non-empty byte verification.
class CsvExporter {
  static const MethodChannel _channel = MethodChannel(
    'ph.trailgear.app/csv_export',
  );

  // Builds a timestamped filename like TrailGear_Report_20261217_095625.csv.
  static String buildTimestampedFileName({DateTime? now}) {
    final stamp = DateFormat('yyyyMMdd_HHmmss').format(now ?? DateTime.now());
    return 'TrailGear_Report_$stamp.csv';
  }

  // Saves the CSV content to the public Downloads folder and verifies size > 0 bytes.
  static Future<CsvExportResult> saveToDownloads({
    required String fileName,
    required String csvContent,
  }) => _export(
    method: 'saveCsvToDownloads',
    fileName: fileName,
    csvContent: csvContent,
    shared: false,
  );

  // Saves the CSV content and opens the native Android Share sheet.
  static Future<CsvExportResult> shareCsv({
    required String fileName,
    required String csvContent,
  }) => _export(
    method: 'shareCsv',
    fileName: fileName,
    csvContent: csvContent,
    shared: true,
  );

  static Future<CsvExportResult> _export({
    required String method,
    required String fileName,
    required String csvContent,
    required bool shared,
  }) async {
    if (csvContent.trim().isEmpty) {
      throw StateError('Cannot export an empty CSV report.');
    }
    if (kIsWeb) {
      throw UnsupportedError(
        'Direct file export is not supported on web; use Copy CSV instead.',
      );
    }

    if (Platform.isAndroid) {
      final raw = await _channel.invokeMapMethod<String, dynamic>(method, {
        'fileName': fileName,
        'content': csvContent,
      });
      if (raw == null) {
        throw StateError('No response from Android CSV exporter.');
      }
      final bytes = (raw['bytes'] as num?)?.toInt() ?? 0;
      if (bytes <= 0) {
        throw StateError('Exported CSV file is empty (0 bytes).');
      }
      return CsvExportResult(
        fileName: raw['fileName'] as String? ?? fileName,
        location: raw['location'] as String? ?? 'Downloads/$fileName',
        bytes: bytes,
        shared: shared,
      );
    }

    // Desktop fallback: write to the user's Downloads directory and verify on disk.
    final downloadsDir = _resolveDesktopDownloadsDir();
    if (!await downloadsDir.exists()) {
      await downloadsDir.create(recursive: true);
    }
    final file = File('${downloadsDir.path}${Platform.pathSeparator}$fileName');
    await file.writeAsString(csvContent, flush: true);
    if (!await file.exists()) {
      throw StateError('CSV file was not created at ${file.path}.');
    }
    final size = await file.length();
    if (size <= 0) {
      throw StateError('CSV file was created with 0 bytes.');
    }
    return CsvExportResult(
      fileName: fileName,
      location: file.path,
      bytes: size,
      shared: false,
    );
  }

  static Directory _resolveDesktopDownloadsDir() {
    final home = Platform.isWindows
        ? Platform.environment['USERPROFILE']
        : Platform.environment['HOME'];
    if (home != null && home.trim().isNotEmpty) {
      return Directory('$home${Platform.pathSeparator}Downloads');
    }
    return Directory.systemTemp;
  }
}
