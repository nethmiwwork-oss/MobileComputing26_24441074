const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// 14:05
String formatTime(DateTime time) =>
    '${time.hour.toString().padLeft(2, '0')}:'
    '${time.minute.toString().padLeft(2, '0')}';

/// 3 Mar 2027
String formatDate(DateTime time) =>
    '${time.day} ${_months[time.month - 1]} ${time.year}';

/// 3 Mar 2027, 14:05
String formatDateTime(DateTime time) =>
    '${formatDate(time)}, ${formatTime(time)}';

/// "1 record", "3 records"
String count(int n, String noun) => '$n $noun${n == 1 ? '' : 's'}';
