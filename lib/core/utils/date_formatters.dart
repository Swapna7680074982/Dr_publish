class AppDateFormat {
  AppDateFormat._();

  static const List<String> _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  /// Formats a [DateTime] as `21 Dec 2026`.
  static String formatDate(DateTime date) {
    final day = date.day.toString().padLeft(2, '0');
    final month = _months[date.month - 1];
    return '$day $month ${date.year}';
  }

  /// Formats a [DateTime] time portion as `12:43:29 PM`.
  static String formatTime(DateTime dateTime) {
    final hour24 = dateTime.hour;
    final period = hour24 >= 12 ? 'PM' : 'AM';
    final hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12;
    final minute = dateTime.minute.toString().padLeft(2, '0');
    final second = dateTime.second.toString().padLeft(2, '0');
    return '${hour12.toString().padLeft(2, '0')}:$minute:$second $period';
  }

  /// Formats a [DateTime] as `21 Dec 2026, 12:43:29 PM`.
  static String formatDateTime(DateTime dateTime) =>
      '${formatDate(dateTime)}, ${formatTime(dateTime)}';

  /// Parses an API date/time string (e.g. `2026-12-21 12:43:29`) and formats
  /// it in 12-hour AM/PM format. Returns the trimmed input if parsing fails.
  static String formatDateTimeString(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final normalized = trimmed.replaceFirst(' ', 'T');
    final parsed = DateTime.tryParse(normalized);
    if (parsed == null) return trimmed;
    final hasTime = normalized.contains('T');
    return hasTime ? formatDateTime(parsed) : formatDate(parsed);
  }
}
