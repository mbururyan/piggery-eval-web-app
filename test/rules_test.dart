// Search tokens, phone numbers, FCL weeks, month arithmetic, validators.
// Search tokens must also match tools/seed_import/add_search_tokens.mjs.

import 'package:flutter_test/flutter_test.dart';
import 'package:piggery_web/core/services/analytics.dart';
import 'package:piggery_web/core/utils/formatters.dart';
import 'package:piggery_web/core/utils/search_tokens.dart';
import 'package:piggery_web/core/utils/validators.dart';

void main() {
  group('search tokens', () {
    test('word beginnings of 2+ letters, sorted', () {
      expect(SearchTokens.forName('Joseph Kamau'),
          ['jo', 'jos', 'jose', 'josep', 'joseph', 'ka', 'kam', 'kama', 'kamau']);
    });

    test("apostrophes dropped, one-letter words ignored", () {
      final t = SearchTokens.forName("Ng'ang'a W Kariuki");
      expect(t, contains('nganga'));
      expect(t, contains('kariuki'));
      expect(t.any((x) => x.contains("'")), isFalse);
      expect(t, isNot(contains('w')));
    });

    test('beginnings stop at 15 characters', () {
      final t = SearchTokens.forName('a' * 20);
      expect(t.length, 14); // lengths 2..15
      expect(t.last.length, 15);
    });

    test('the server query uses the longest typed word', () {
      expect(SearchTokens.queryToken('Kamau Mwangi'), 'mwangi');
      expect(SearchTokens.queryToken('!!'), isNull);
    });
  });

  group('phone numbers', () {
    test('every form of a Kenyan mobile becomes 07…/01…', () {
      expect(Formatters.normalizePhone('+254 722 123 456'), '0722123456');
      expect(Formatters.normalizePhone('254722123456'), '0722123456');
      expect(Formatters.normalizePhone('722123456'), '0722123456'); // Excel ate the 0
      expect(Formatters.normalizePhone('0722-123-456'), '0722123456');
      expect(Formatters.normalizePhone('+254110123456'), '0110123456');
    });

    test('anything unrecognised is returned as typed, not mangled', () {
      expect(Formatters.normalizePhone(' 12345 '), '12345');
    });
  });

  group('FCL weeks (ISO numbering)', () {
    test('week 2 of 2026 starts Monday 5 January', () {
      expect(Formatters.isoWeek(DateTime(2026, 1, 5)), 2);
      expect(Formatters.isoWeek(DateTime(2026, 1, 4)), 1); // the Sunday before
    });

    test('a Sunday counts in the week that started on its Monday', () {
      expect(Formatters.isoWeek(DateTime(2026, 11, 23)), 48);
      expect(Formatters.isoWeek(DateTime(2026, 11, 29)), 48);
    });

    test('2026 has a week 53, and 1 Jan 2027 belongs to it', () {
      expect(Formatters.isoWeek(DateTime(2026, 12, 31)), 53);
      expect(Formatters.isoWeek(DateTime(2027, 1, 1)), 53);
      expect(Formatters.isoWeekYear(DateTime(2027, 1, 1)), 2026);
    });
  });

  test('addMonths keeps the day where it can (31 Mar − 1 month = 28 Feb)', () {
    expect(addMonths(DateTime(2026, 3, 31), -1), DateTime(2026, 2, 28));
    expect(addMonths(DateTime(2026, 1, 15), -2), DateTime(2025, 11, 15));
  });

  test('usernames: 4+ characters, lowercase letters, numbers and dots', () {
    expect(Validators.username('j.kamau'), isNull);
    expect(Validators.username('abc'), isNotNull);
    expect(Validators.username('JKamau'), isNotNull);
  });
}