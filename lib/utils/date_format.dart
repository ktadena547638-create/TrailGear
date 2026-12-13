// Formats timestamps into readable local dates, times, and rental windows.
// Formats a timestamp as "Mon D, YYYY, H:MM AM/PM" in local time.
String formatReadableDateTime(DateTime dt) {
  final local = dt.toLocal();
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final month = months[local.month - 1];
  final hour24 = local.hour;
  final period = hour24 >= 12 ? 'PM' : 'AM';
  final hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  return '$month ${local.day}, ${local.year}, $hour12:$minute $period';
}

// Formats a timestamp as a date-only label without time of day.
String formatReadableDate(DateTime dt) {
  final local = dt.toLocal();
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${months[local.month - 1]} ${local.day}, ${local.year}';
}

// Formats a start and end timestamp as a single readable range string.
String formatReadableDateRange(DateTime start, DateTime end) =>
    '${formatReadableDateTime(start)} – ${formatReadableDateTime(end)}';
