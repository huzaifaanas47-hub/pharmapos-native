import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmapos_native/services/license.dart';
import 'package:pharmapos_native/services/trust.dart';

void main() {
  String? lock(String ends, DateTime now, {String plan = 'MONTHLY', String status = 'ACTIVE', DateTime? seen}) =>
      licenseLock(plan: plan, status: status, endsAt: ends, now: now, lastSeen: seen);

  test('works until the given time, then locks', () {
    expect(lock('2027-01-31 12:00:00', DateTime(2027, 1, 31, 11, 59)), isNull);
    expect(lock('2027-01-31 12:00:00', DateTime(2027, 1, 31, 12, 1)), isNotNull);
    expect(lock('2027-01-31', DateTime(2027, 1, 31, 23, 0)), isNull);
  });

  test('lifetime and unlimited accounts never lock', () {
    expect(lock('2020-01-01 00:00:00', DateTime(2027), plan: 'LIFETIME'), isNull);
    expect(lock('', DateTime(2027), plan: ''), isNull);
  });

  test('turning the clock back or a suspension locks', () {
    expect(lock('2027-01-31', DateTime(2026, 12, 1), seen: DateTime(2027, 2, 5)), isNotNull);
    expect(lock('2027-01-31', DateTime(2027, 1, 1), status: 'SUSPENDED'), isNotNull);
  });

  test('bundled root certificates load', () {
    final pem = File('assets/cacert.pem').readAsStringSync();
    expect(addRoots(SecurityContext(withTrustedRoots: false), pem), greaterThan(100));
  });
}
