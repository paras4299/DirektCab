/// Text for prices and times. All times are shown in Indian time, whatever the phone is set to.
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _long = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _ist = Duration(hours: 5, minutes: 30);

DateTime ist(DateTime t) => t.toUtc().add(_ist);
String _two(int n) => n.toString().padLeft(2, '0');

String rupees(int n) {
  final s = n.abs().toString();
  if (s.length <= 3) return '${n < 0 ? '-' : ''}₹$s';
  final head = s.substring(0, s.length - 3).replaceAllMapped(RegExp(r'(\d)(?=(\d\d)+$)'), (m) => '${m[1]},');
  return '${n < 0 ? '-' : ''}₹$head,${s.substring(s.length - 3)}';
}

/// The day in India as 2026-12-31.
String dayKey([DateTime? t]) {
  final d = ist(t ?? DateTime.now());
  return '${d.year}-${_two(d.month)}-${_two(d.day)}';
}

String dayAfter(int n) => dayKey(DateTime.now().add(Duration(days: n)));

/// A day some days after another one.
String dayFrom(String key, int n) => DateTime.parse('${key}T00:00:00Z').add(Duration(days: n)).toIso8601String().substring(0, 10);

/// For a narrow column.
String shortDay(String key) => key == dayKey() ? 'Today' : _days[DateTime.parse('${key}T00:00:00Z').weekday - 1];

/// 'Today, 5:00 PM' inside a sentence.
String inside(String day) => day.replaceFirst('Today', 'today').replaceFirst('Tomorrow', 'tomorrow');

String dayName(String key) {
  if (key == dayKey()) return 'Today';
  if (key == dayAfter(1)) return 'Tomorrow';
  final d = DateTime.parse('${key}T00:00:00Z');
  return '${_days[d.weekday - 1]}, ${d.day} ${_months[d.month - 1]}';
}

String longDay(String key) {
  final d = DateTime.parse('${key}T00:00:00Z');
  return '${d.day} ${_long[d.month - 1]} ${d.year}';
}

String clock(DateTime t) {
  final d = ist(t);
  return '${d.hour % 12 == 0 ? 12 : d.hour % 12}:${_two(d.minute)} ${d.hour < 12 ? 'AM' : 'PM'}';
}

String dayTime(DateTime t) => '${dayName(dayKey(t))}, ${clock(t)}';
String monthName([DateTime? t]) {
  final d = ist(t ?? DateTime.now());
  return '${_long[d.month - 1]} ${d.year}';
}

/// The moment of a day and clock time in India.
DateTime istMoment(String day, int hour, int minute) => DateTime.parse('${day}T${_two(hour)}:${_two(minute)}:00Z').subtract(_ist);

String ago(DateTime t) {
  final m = DateTime.now().difference(t).inMinutes;
  if (m < 1) return 'just now';
  if (m < 60) return '$m min ago';
  if (m < 1440) return '${m ~/ 60} h ago';
  return dayName(dayKey(t));
}

String duration(int minutes) => minutes < 60 ? '$minutes min' : '${minutes ~/ 60} h${minutes % 60 == 0 ? '' : ' ${minutes % 60} min'}';
String plural(int n, String one, [String? many]) => '$n ${n == 1 ? one : many ?? '${one}s'}';
String initials(String name) {
  final w = name.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).take(2);
  return w.isEmpty ? '?' : w.map((x) => x[0].toUpperCase()).join();
}
String capital(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
