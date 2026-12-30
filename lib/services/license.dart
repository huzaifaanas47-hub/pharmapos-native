/// Decides from the dates saved on this device whether the app must stay locked. Works with no internet.
/// Returns null when the app may be used.
String? licenseLock({required String plan, required String status, required String endsAt, required DateTime now, DateTime? lastSeen}) {
  if (status.toUpperCase() == 'SUSPENDED') return 'This pharmacy account is suspended.';
  if (plan.toUpperCase() == 'LIFETIME' || endsAt.isEmpty) return null;
  var end = DateTime.tryParse(endsAt.trim().replaceFirst(' ', 'T'));
  if (end == null || end.year >= 2090) return null;
  if (endsAt.trim().length == 10) end = DateTime(end.year, end.month, end.day, 23, 59, 59);
  if (lastSeen != null && now.isBefore(lastSeen.subtract(const Duration(days: 1)))) {
    return 'The computer date has been moved back. Correct the date, then connect to the internet and check again.';
  }
  if (now.isAfter(end)) return 'Your subscription ended on ${endsAt.split(' ').first}.';
  return null;
}
