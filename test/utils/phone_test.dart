import 'package:cookbox_api/utils/phone.dart';
import 'package:test/test.dart';

void main() {
  group('normalizePhone', () {
    test('normalizes valid Indonesian phone formats to +62...', () {
      expect(normalizePhone('8123456789'), equals('+628123456789'));
      expect(normalizePhone('08123456789'), equals('+628123456789'));
      expect(normalizePhone('628123456789'), equals('+628123456789'));
      expect(normalizePhone('+628123456789'), equals('+628123456789'));
    });

    test('strips spaces and dashes before normalizing', () {
      expect(normalizePhone(' 0812-3456-789 '), equals('+628123456789'));
      expect(normalizePhone('+62 812 3456 789'), equals('+628123456789'));
    });

    test('returns null for invalid inputs', () {
      expect(normalizePhone('abc'), isNull);
      expect(normalizePhone('+62'), isNull);
      expect(normalizePhone(''), isNull);
      expect(normalizePhone('08123456789012345678'), isNull);
    });
  });
}
