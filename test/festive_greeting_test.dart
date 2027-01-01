import 'package:flutter_test/flutter_test.dart';
import 'package:hostelmessmanagment/festive_greeting.dart';

void main() {
  group('FestiveGreetingConfig.resolveActive', () {
    test('Built-in New Year 2027 is active on 2027-01-01 until 11:59:59 PM', () {
      final morning = DateTime(2027, 1, 1, 10, 45, 0);
      final beforeMidnight = DateTime(2027, 1, 1, 23, 59, 59);

      final s1 = FestiveGreetingConfig.resolveActive(null, morning, 'student');
      final a1 = FestiveGreetingConfig.resolveActive(null, beforeMidnight, 'admin');

      expect(s1, isNotNull);
      expect(s1!.id, equals('new_year_2027_0101'));
      expect(s1.title, contains('Happy New Year 2027'));
      expect(a1, isNotNull);
      expect(a1!.id, equals('new_year_2027_0101'));
    });

    test('Built-in New Year 2027 expires automatically at 12:00 AM (2027-01-02)', () {
      final midnight = DateTime(2027, 1, 2, 0, 0, 0);
      expect(FestiveGreetingConfig.resolveActive(null, midnight, 'student'), isNull);
      expect(FestiveGreetingConfig.resolveActive(null, midnight, 'admin'), isNull);
    });

    test('Super Admin remote broadcast respects target and expiresAtMs', () {
      final now = DateTime(2027, 2, 15, 11, 0, 0);
      final raw = {
        'id': 'fest_test_1',
        'active': true,
        'title': 'Festive Lunch Special',
        'message': 'Sweet dish served today!',
        'target': 'student',
        'animationType': 'confetti',
        'expiresAtMs': now.add(const Duration(hours: 2)).millisecondsSinceEpoch,
      };

      expect(FestiveGreetingConfig.resolveActive(raw, now, 'student')?.title, 'Festive Lunch Special');
      expect(FestiveGreetingConfig.resolveActive(raw, now, 'admin'), isNull);

      final expiredNow = now.add(const Duration(hours: 3));
      expect(FestiveGreetingConfig.resolveActive(raw, expiredNow, 'student'), isNull);
    });

    test('Super Admin Turn OFF suppresses built-in New Year 2027', () {
      final jan1 = DateTime(2027, 1, 1, 14, 0, 0);
      final raw = {
        'active': false,
        'suppressBuiltInNewYear2027': true,
      };
      expect(FestiveGreetingConfig.resolveActive(raw, jan1, 'student'), isNull);
      expect(FestiveGreetingConfig.resolveActive(raw, jan1, 'admin'), isNull);
    });
  });
}
